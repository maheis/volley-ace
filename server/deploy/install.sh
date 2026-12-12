#!/usr/bin/env bash
set -Eeuo pipefail

if [[ ${EUID} -ne 0 ]]; then
  echo "Run this installer as root (for example: sudo $0)." >&2
  exit 1
fi
if ! command -v systemctl >/dev/null 2>&1; then
  echo "systemd is required to install the server service." >&2
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
SERVICE_NAME="volleyace-server"
if [[ -f "$SCRIPT_DIR/go.mod" || -f "$SCRIPT_DIR/$SERVICE_NAME" ]]; then
  SERVER_DIR="$SCRIPT_DIR"
else
  SERVER_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
fi
SERVICE_USER="$SERVICE_NAME"
SERVICE_GROUP="$SERVICE_NAME"
CONFIG_DIR="/etc/$SERVICE_NAME"
CONFIG_FILE="$CONFIG_DIR/config.json"
STATE_DIR="/var/lib/$SERVICE_NAME"
BACKUP_DIR="/var/backups/$SERVICE_NAME"
BACKUP_FILE="$BACKUP_DIR/latest.tar.gz"
INSTALL_BINARY="/usr/local/bin/$SERVICE_NAME"
UNIT_FILE="/etc/systemd/system/$SERVICE_NAME.service"
server_pin=""

check_running_ids() {
  local service_uid="$1" service_gid="$2" own_pid="$3"
  local process_id process_uid process_gid process_snapshot
  if ! process_snapshot="$(ps -e -o pid=,euid=,egid=)"; then
    echo "Cannot inspect running process IDs; refusing installation." >&2
    return 1
  fi
  while read -r process_id process_uid process_gid; do
    if [[ -z "$process_id" ]]; then continue; fi
    if [[ "$process_id" == "$own_pid" ]]; then continue; fi
    if [[ "$process_uid" == "$service_uid" || "$process_gid" == "$service_gid" ]]; then
      echo "Refusing installation: running process $process_id uses UID $process_uid or GID $process_gid." >&2
      echo "Service UID/GID must not be shared with other processes, including containers." >&2
      return 1
    fi
  done <<< "$process_snapshot"
}

valid_server_pin() {
  local pin="$1"
  [[ ${#pin} -ge 8 && "$pin" =~ ^[A-Za-z0-9]+$ && "$pin" =~ [A-Z] && "$pin" =~ [a-z] && "$pin" =~ [0-9] ]]
}

read_server_pin() {
  local first_pin confirmation
  while true; do
    first_pin=""
    confirmation=""
    if ! read -r -s -p "Server-PIN (mindestens 8 Zeichen, Buchstaben und Zahl): " first_pin; then
      printf '\n' >&2
      echo "Could not read the server PIN; installation cancelled." >&2
      return 1
    fi
    printf '\n'
    if ! valid_server_pin "$first_pin"; then
      echo "PIN must be at least 8 alphanumeric characters and contain uppercase, lowercase and a digit." >&2
      continue
    fi
    if ! read -r -s -p "Server-PIN wiederholen: " confirmation; then
      printf '\n' >&2
      echo "Could not read the PIN confirmation; installation cancelled." >&2
      return 1
    fi
    printf '\n'
    if [[ "$first_pin" != "$confirmation" ]]; then
      echo "PINs do not match; try again." >&2
      continue
    fi
    server_pin="$first_pin"
    return 0
  done
}

write_config_pin() {
  local input_file="$1" output_file="$2" line replaced=0
  local line_regex='^([[:space:]]*"server_pin"[[:space:]]*:[[:space:]]*")[^"]*("[[:space:]]*,?[[:space:]]*)$'
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ $line_regex ]]; then
      printf '%s%s%s\n' "${BASH_REMATCH[1]}" "$server_pin" "${BASH_REMATCH[2]}"
      replaced=1
    else
      printf '%s\n' "$line"
    fi
  done < "$input_file" > "$output_file"
  [[ "$replaced" -eq 1 ]]
}

service_user_entry="$(getent passwd "$SERVICE_USER" || true)"
service_group_entry="$(getent group "$SERVICE_GROUP" || true)"
if [[ -n "$service_user_entry" && -n "$service_group_entry" ]]; then
  IFS=: read -r _ _ service_uid service_primary_gid _ <<< "$service_user_entry"
  IFS=: read -r _ _ service_gid _ <<< "$service_group_entry"
  if [[ "$service_primary_gid" != "$service_gid" ]]; then
    echo "Existing service user has a different primary group; refusing to change it." >&2
    exit 1
  fi
  service_pid="$(systemctl show "$SERVICE_NAME.service" --property=MainPID --value 2>/dev/null || true)"
  check_running_ids "$service_uid" "$service_gid" "$service_pid"
elif [[ -z "$service_user_entry" && -z "$service_group_entry" ]]; then
  service_uid="${VOLLEYACE_UID:-1903}"
  service_gid="${VOLLEYACE_GID:-1903}"
  if [[ ! "$service_uid" =~ ^[1-9][0-9]{0,9}$ || ! "$service_gid" =~ ^[1-9][0-9]{0,9}$ ]] || (( service_uid > 4294967294 || service_gid > 4294967294 )); then
    echo "VOLLEYACE_UID and VOLLEYACE_GID must be valid, nonzero numeric IDs." >&2
    echo "Check host accounts, running and stopped containers, and mounted file ownership first." >&2
    exit 1
  fi
  if getent passwd "$service_uid" >/dev/null || getent group "$service_gid" >/dev/null; then
    echo "Requested UID or GID is already assigned. Set VOLLEYACE_UID and VOLLEYACE_GID to audited, unused IDs." >&2
    exit 1
  fi
  check_running_ids "$service_uid" "$service_gid" ""
else
  echo "Only one of the service user and group exists; refusing to reuse or modify it." >&2
  exit 1
fi

if [[ -f "$SERVER_DIR/deploy/$SERVICE_NAME.service" ]]; then
  UNIT_SOURCE="$SERVER_DIR/deploy/$SERVICE_NAME.service"
elif [[ -f "$SERVER_DIR/$SERVICE_NAME.service" ]]; then
  UNIT_SOURCE="$SERVER_DIR/$SERVICE_NAME.service"
else
  echo "No $SERVICE_NAME.service unit file found in $SERVER_DIR or its deploy directory." >&2
  exit 1
fi

build_dir=""
source_binary=""
backup_tmp=""
config_tmp=""
cleanup() {
  if [[ -n "$build_dir" ]]; then rm -rf -- "$build_dir"; fi
  if [[ -n "$backup_tmp" ]]; then rm -f -- "$backup_tmp"; fi
  if [[ -n "$config_tmp" ]]; then rm -f -- "$config_tmp"; fi
}
trap cleanup EXIT

if [[ -f "$SERVER_DIR/$SERVICE_NAME" && -x "$SERVER_DIR/$SERVICE_NAME" ]]; then
  source_binary="$SERVER_DIR/$SERVICE_NAME"
  echo "Using bundled server binary."
elif [[ -f "$SERVER_DIR/go.mod" ]]; then
  if ! command -v go >/dev/null 2>&1; then
    echo "Go is required to build the server from source." >&2
    exit 1
  fi
  build_dir="$(mktemp -d)"
  echo "Building $SERVICE_NAME from source..."
  (cd "$SERVER_DIR" && go build -trimpath -o "$build_dir/$SERVICE_NAME" ./cmd/volleyace-server)
  source_binary="$build_dir/$SERVICE_NAME"
else
  echo "No bundled server binary or Go source module found in $SERVER_DIR." >&2
  exit 1
fi

existing_install=0
if [[ -e "$CONFIG_FILE" || -d "$STATE_DIR" || -e "$INSTALL_BINARY" || -e "$UNIT_FILE" ]]; then
  existing_install=1
  read -r -p "Existing server installation found. Back it up and update? [y/N] " answer
  if [[ ! "$answer" =~ ^[Yy]$ ]]; then
    echo "Installation cancelled."
    exit 0
  fi
fi

if [[ -L "$CONFIG_DIR" || -L "$CONFIG_FILE" ]]; then
  echo "Refusing to read configuration through symlink." >&2
  exit 1
fi
if [[ ! -f "$CONFIG_FILE" ]] || ! grep -Eq '"server_pin"[[:space:]]*:[[:space:]]*"[^"]+"' "$CONFIG_FILE"; then
  read_server_pin
fi

if [[ "$existing_install" -eq 1 ]]; then
  install -d -o root -g root -m 0700 "$BACKUP_DIR"
  backup_tmp="$(mktemp "$BACKUP_DIR/.latest.XXXXXX")"
  backup_paths=()
  for path in \
    "etc/$SERVICE_NAME" \
    "var/lib/$SERVICE_NAME" \
    "usr/local/bin/$SERVICE_NAME" \
    "etc/systemd/system/$SERVICE_NAME.service"; do
    if [[ -e "/$path" ]]; then backup_paths+=("$path"); fi
  done
  if [[ ${#backup_paths[@]} -gt 0 ]]; then
    tar -C / -czf "$backup_tmp" "${backup_paths[@]}"
  else
    echo "No existing files were found to back up." >&2
    exit 1
  fi
  chmod 0600 "$backup_tmp"
  mv -f -- "$backup_tmp" "$BACKUP_FILE"
  backup_tmp=""
  echo "Previous installation saved at $BACKUP_FILE"
fi

for sensitive_path in "$CONFIG_DIR" "$CONFIG_FILE" "$STATE_DIR"; do
  if [[ -L "$sensitive_path" ]]; then
    echo "Refusing to install through symlink: $sensitive_path" >&2
    exit 1
  fi
done

if ! getent group "$SERVICE_GROUP" >/dev/null; then
  groupadd --system --gid "$service_gid" "$SERVICE_GROUP"
fi
if ! id "$SERVICE_USER" >/dev/null 2>&1; then
  useradd --system --uid "$service_uid" --gid "$SERVICE_GROUP" --home-dir "$STATE_DIR" \
    --no-create-home --shell /usr/sbin/nologin "$SERVICE_USER"
fi

install -o root -g root -m 0755 "$source_binary" "$INSTALL_BINARY"
install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$CONFIG_DIR" "$STATE_DIR"
if [[ ! -e "$CONFIG_FILE" ]]; then
  install -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0600 \
    "$SERVER_DIR/config.example.json" "$CONFIG_FILE"
else
  chown "$SERVICE_USER:$SERVICE_GROUP" "$CONFIG_FILE"
  chmod 0600 "$CONFIG_FILE"
fi
if [[ -n "$server_pin" ]]; then
  config_tmp="$(mktemp "$CONFIG_DIR/.config.XXXXXX")"
  if ! write_config_pin "$CONFIG_FILE" "$config_tmp"; then
    echo "Could not set server_pin in $CONFIG_FILE." >&2
    exit 1
  fi
  if ! grep -Eq '"server_pin"[[:space:]]*:[[:space:]]*"[^\"]+"' "$config_tmp"; then
    echo "Could not set server_pin in $CONFIG_FILE." >&2
    exit 1
  fi
  chown "$SERVICE_USER:$SERVICE_GROUP" "$config_tmp"
  chmod 0600 "$config_tmp"
  mv -f -- "$config_tmp" "$CONFIG_FILE"
  config_tmp=""
fi
install -o root -g root -m 0644 \
  "$UNIT_SOURCE" "$UNIT_FILE"

systemctl daemon-reload
systemctl enable "$SERVICE_NAME.service"
if grep -Eq '"server_pin"[[:space:]]*:[[:space:]]*"[^"]+"' "$CONFIG_FILE"; then
  systemctl restart "$SERVICE_NAME.service"
  echo "Service installed and started."
else
  echo "Service installed but not started. Set server_pin in $CONFIG_FILE, then run:"
  echo "  systemctl start $SERVICE_NAME.service"
fi
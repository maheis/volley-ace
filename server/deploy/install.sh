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
cleanup() {
  if [[ -n "$build_dir" ]]; then rm -rf -- "$build_dir"; fi
  if [[ -n "$backup_tmp" ]]; then rm -f -- "$backup_tmp"; fi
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
  groupadd --system "$SERVICE_GROUP"
fi
if ! id "$SERVICE_USER" >/dev/null 2>&1; then
  useradd --system --gid "$SERVICE_GROUP" --home-dir "$STATE_DIR" \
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
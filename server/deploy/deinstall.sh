#!/usr/bin/env bash
set -Eeuo pipefail

SERVICE_NAME="volleyace-server"
SERVICE_USER="$SERVICE_NAME"
SERVICE_GROUP="$SERVICE_NAME"
CONFIG_DIR="/etc/$SERVICE_NAME"
STATE_DIR="/var/lib/$SERVICE_NAME"
BACKUP_DIR="/var/backups/$SERVICE_NAME"
INSTALL_BINARY="/usr/local/bin/$SERVICE_NAME"
UNIT_FILE="/etc/systemd/system/$SERVICE_NAME.service"
REMOVE_DATA=0
REMOVE_ACCOUNT=0

usage() {
  cat <<EOF
Usage: $0 [--remove-data] [--remove-account]

Uninstalls the VolleyAce systemd service and binary. Configuration and state
are preserved by default and backed up before removal when present.

  --remove-data     Also remove /etc/$SERVICE_NAME and /var/lib/$SERVICE_NAME
  --remove-account  Also remove the service user and group; requires
                    --remove-data and no other process using their IDs
  -h, --help        Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --remove-data) REMOVE_DATA=1 ;;
    --remove-account) REMOVE_ACCOUNT=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [[ "$REMOVE_ACCOUNT" -eq 1 && "$REMOVE_DATA" -ne 1 ]]; then
  echo "Refusing to remove the service account without also removing its data." >&2
  echo "Use --remove-data --remove-account after making a backup." >&2
  exit 2
fi

if [[ ${EUID} -ne 0 ]]; then
  echo "Run this deinstaller as root (for example: sudo $0)." >&2
  exit 1
fi
if ! command -v systemctl >/dev/null 2>&1; then
  echo "systemd is required to uninstall the server service." >&2
  exit 1
fi

for path in "$CONFIG_DIR" "$STATE_DIR" "$BACKUP_DIR"; do
  if [[ -L "$path" ]]; then
    echo "Refusing to operate through symlink: $path" >&2
    exit 1
  fi
done

service_user_entry="$(getent passwd "$SERVICE_USER" || true)"
service_group_entry="$(getent group "$SERVICE_GROUP" || true)"
service_uid=""
service_gid=""

if [[ "$REMOVE_ACCOUNT" -eq 1 ]]; then
  if [[ -n "$service_user_entry" && -n "$service_group_entry" ]]; then
    IFS=: read -r _ _ service_uid service_primary_gid _ <<< "$service_user_entry"
    IFS=: read -r _ _ service_gid service_members <<< "$service_group_entry"
    if [[ "$service_primary_gid" != "$service_gid" ]]; then
      echo "Service user's primary group does not match; refusing account removal." >&2
      exit 1
    fi
    IFS=, read -r -a group_member_list <<< "$service_members"
    for member in "${group_member_list[@]}"; do
      if [[ -n "$member" && "$member" != "$SERVICE_USER" ]]; then
        echo "Service group has another member ($member); refusing account removal." >&2
        exit 1
      fi
    done
    other_primary_users="$(getent passwd | awk -F: -v gid="$service_gid" -v user="$SERVICE_USER" '$4 == gid && $1 != user { print $1 }')"
    if [[ -n "$other_primary_users" ]]; then
      echo "Service group is the primary group of another account; refusing removal." >&2
      exit 1
    fi
  elif [[ -n "$service_user_entry" || -n "$service_group_entry" ]]; then
    echo "Only one of the service user and group exists; refusing account removal." >&2
    exit 1
  fi
fi

check_running_account_ids() {
  local own_pid="$1" process_snapshot process_id process_uid process_gid
  process_snapshot="$(ps -e -o pid=,euid=,egid=)" || {
    echo "Cannot inspect running process IDs; refusing account removal." >&2
    return 1
  }
  while read -r process_id process_uid process_gid; do
    if [[ -z "$process_id" ]]; then continue; fi
    if [[ "$process_id" == "$own_pid" ]]; then continue; fi
    if [[ "$process_uid" == "$service_uid" || "$process_gid" == "$service_gid" ]]; then
      echo "Process $process_id uses service UID $service_uid or GID $service_gid." >&2
      echo "Stop and identify these processes before removing the service account." >&2
      return 1
    fi
  done <<< "$process_snapshot"
}

if [[ "$REMOVE_ACCOUNT" -eq 1 && -n "$service_user_entry" ]]; then
  service_pid="$(systemctl show "$SERVICE_NAME.service" --property=MainPID --value 2>/dev/null || true)"
  check_running_account_ids "$service_pid"
fi

read -r -p "Uninstall VolleyAce? A backup will be kept. [y/N] " answer
if [[ ! "$answer" =~ ^[Yy]$ ]]; then
  echo "Uninstallation cancelled."
  exit 0
fi

if systemctl cat "$SERVICE_NAME.service" >/dev/null 2>&1; then
  systemctl disable --now "$SERVICE_NAME.service"
fi

if [[ "$REMOVE_ACCOUNT" -eq 1 && -n "$service_user_entry" ]]; then
  check_running_account_ids ""
fi

backup_paths=()
for path in \
  "etc/$SERVICE_NAME" \
  "var/lib/$SERVICE_NAME" \
  "usr/local/bin/$SERVICE_NAME" \
  "etc/systemd/system/$SERVICE_NAME.service"; do
  if [[ -e "/$path" || -L "/$path" ]]; then backup_paths+=("$path"); fi
done

if [[ ${#backup_paths[@]} -gt 0 ]]; then
  install -d -o root -g root -m 0700 "$BACKUP_DIR"
  backup_file="$BACKUP_DIR/deinstall-$(date -u +%Y%m%dT%H%M%SZ)-$$.tar.gz"
  backup_tmp="$(mktemp "$BACKUP_DIR/.deinstall.XXXXXX")"
  trap 'rm -f -- "$backup_tmp"' EXIT
  tar --numeric-owner -C / -czf "$backup_tmp" "${backup_paths[@]}"
  chmod 0600 "$backup_tmp"
  mv -- "$backup_tmp" "$backup_file"
  trap - EXIT
  echo "Backup saved at $backup_file"
else
  echo "No installed files were found to back up."
fi

if [[ "$REMOVE_ACCOUNT" -eq 1 && -n "$service_user_entry" ]]; then
  userdel "$SERVICE_USER"
  if getent group "$SERVICE_GROUP" >/dev/null; then
    groupdel "$SERVICE_GROUP"
  fi
fi

rm -f -- "$UNIT_FILE" "$INSTALL_BINARY"
if [[ "$REMOVE_DATA" -eq 1 ]]; then
  rm -rf -- "$CONFIG_DIR" "$STATE_DIR"
fi

systemctl daemon-reload
echo "VolleyAce service and binary removed."
if [[ "$REMOVE_DATA" -ne 1 ]]; then
  echo "Configuration and state were preserved."
fi
if [[ "$REMOVE_ACCOUNT" -ne 1 ]]; then
  echo "Service account and group were preserved."
fi
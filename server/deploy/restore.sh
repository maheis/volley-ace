#!/usr/bin/env bash
set -Eeuo pipefail

if [[ ${EUID} -ne 0 ]]; then
  echo "Run this restore script as root (for example: sudo $0)." >&2
  exit 1
fi

SERVICE_NAME="volleyace-server"
BACKUP_FILE="/var/backups/$SERVICE_NAME/latest.tar.gz"
if [[ ! -f "$BACKUP_FILE" ]]; then
  echo "No server backup found at $BACKUP_FILE." >&2
  exit 1
fi

read -r -p "Restore the last server backup? Current server files will be overwritten. [y/N] " answer
if [[ ! "$answer" =~ ^[Yy]$ ]]; then
  echo "Restore cancelled."
  exit 0
fi

if systemctl is-active --quiet "$SERVICE_NAME.service"; then
  systemctl stop "$SERVICE_NAME.service"
fi

tar -C / -xzf "$BACKUP_FILE"
systemctl daemon-reload
systemctl start "$SERVICE_NAME.service"
echo "Last server backup restored."
#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source <(sed -n '/^check_running_ids() {$/,/^}$/p' "$script_dir/../deploy/install.sh")
source <(sed -n '/^valid_server_pin() {$/,/^}$/p' "$script_dir/../deploy/install.sh")
source <(sed -n '/^write_config_pin() {$/,/^}$/p' "$script_dir/../deploy/install.sh")

valid_server_pin 'ValidServer123'
if valid_server_pin 'short1A'; then
  echo "Expected short server PIN to be rejected" >&2
  exit 1
fi
if valid_server_pin 'validserver123'; then
  echo "Expected PIN without uppercase characters to be rejected" >&2
  exit 1
fi
if valid_server_pin 'ValidServerXYZ'; then
  echo "Expected PIN without a digit to be rejected" >&2
  exit 1
fi
if valid_server_pin 'ValidPin123!'; then
  echo "Expected non-alphanumeric PIN to be rejected" >&2
  exit 1
fi

temporary_dir="$(mktemp -d)"
trap 'rm -rf -- "$temporary_dir"' EXIT
printf '{\n  "listen_address": "127.0.0.1:8443",\n  "server_pin": ""\n}\n' > "$temporary_dir/config.json"
server_pin='ValidServer123'
write_config_pin "$temporary_dir/config.json" "$temporary_dir/config.updated.json"
if ! grep -Fq '"server_pin": "ValidServer123"' "$temporary_dir/config.updated.json"; then
  echo "Expected the PIN to be written to the config" >&2
  exit 1
fi

ps() { printf '%s\n' "$process_snapshot_fixture"; }

process_snapshot_fixture=$' 5828 999 999\n 1234 1000 1000'
if check_running_ids 999 989 0 2>/dev/null; then
  echo "Expected existing container UID collision to be rejected" >&2
  exit 1
fi
if check_running_ids 12345 999 0 2>/dev/null; then
  echo "Expected existing container GID collision to be rejected" >&2
  exit 1
fi
check_running_ids 12345 12346 0

process_snapshot_fixture=$' 4567 12345 12346'
check_running_ids 12345 12346 4567
if check_running_ids 12345 12346 0 2>/dev/null; then
  echo "Expected unrelated process using service account to be rejected" >&2
  exit 1
fi

ps() { return 1; }
if check_running_ids 12345 12346 0 2>/dev/null; then
  echo "Expected process inspection failure to stop installation" >&2
  exit 1
fi

echo "Installer account preflight tests passed."
#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source <(sed -n '/^check_running_account_ids() {$/,/^}$/p' "$script_dir/../deploy/deinstall.sh")

service_uid=999
service_gid=989
ps() { printf '%s\n' "$process_snapshot_fixture"; }

process_snapshot_fixture=$' 5828 999 999\n 1234 1000 1000'
if check_running_account_ids "" 2>/dev/null; then
  echo "Expected existing container UID collision to be rejected" >&2
  exit 1
fi

process_snapshot_fixture=$' 4567 1000 989'
if check_running_account_ids "" 2>/dev/null; then
  echo "Expected service GID collision to be rejected" >&2
  exit 1
fi

process_snapshot_fixture=$' 4567 999 989'
check_running_account_ids 4567
if check_running_account_ids "" 2>/dev/null; then
  echo "Expected unignored service UID to be rejected" >&2
  exit 1
fi

ps() { return 1; }
if check_running_account_ids "" 2>/dev/null; then
  echo "Expected process inspection failure to stop account removal" >&2
  exit 1
fi

echo "Uninstaller account preflight tests passed."
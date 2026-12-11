#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $EUID -ne 0 || $# -ne 1 ]]; then
  echo "Run via the VolleyAce updater with administrator permissions." >&2
  exit 1
fi

source_dir="$1"
target=/opt/volleyace
if [[ ! -f "$source_dir/volley_ace" || ! -d "$source_dir/lib" || ! -d "$source_dir/data" ]]; then
  echo "Incomplete Linux bundle." >&2
  exit 1
fi
if [[ -L /opt || -L "$target" ]]; then
  echo "Refusing to replace a symlink installation." >&2
  exit 1
fi
if [[ -n "$(find "$source_dir" ! -type f ! -type d -print -quit)" ]]; then
  echo "Unsupported file type in update bundle." >&2
  exit 1
fi

install -d -m 0755 /opt
staging="$(mktemp -d /opt/.volleyace-update.XXXXXX)"
backup=""
cleanup() {
  rm -rf -- "$staging"
  if [[ -n "$backup" && ! -e "$target" ]]; then
    mv -- "$backup" "$target"
  fi
}
trap cleanup EXIT
cp -R --no-preserve=ownership -- "$source_dir/." "$staging/"
chown -R root:root "$staging"
find "$staging" -type d -exec chmod 0755 {} +
find "$staging" -type f -exec chmod 0644 {} +
chmod 0755 "$staging/volley_ace"
if [[ -e "$target" ]]; then
  backup="$(mktemp -d /opt/volleyace.bak.XXXXXX)"
  rmdir -- "$backup"
  mv -- "$target" "$backup"
fi
mv -- "$staging" "$target"
echo "VolleyAce update installed in $target"
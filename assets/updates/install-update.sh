#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $EUID -eq 0 || $# -ne 1 ]]; then
  echo "Run via the VolleyAce updater as your normal user, without sudo." >&2
  exit 1
fi

source_dir="$1"
if [[ -z "${HOME:-}" || "$HOME" != /* ]]; then
  echo "An absolute HOME directory is required." >&2
  exit 1
fi
install_parent="$HOME/.local/share"
target="$install_parent/volleyace"
if [[ ! -f "$source_dir/volley_ace" || ! -d "$source_dir/lib" || ! -d "$source_dir/data" ]]; then
  echo "Incomplete Linux bundle." >&2
  exit 1
fi
if [[ -L "$target" ]]; then
  echo "Refusing to replace a symlink installation." >&2
  exit 1
fi
if [[ -n "$(find "$source_dir" ! -type f ! -type d -print -quit)" ]]; then
  echo "Unsupported file type in update bundle." >&2
  exit 1
fi

install -d -m 0755 "$install_parent"
staging="$(mktemp -d "$install_parent/.volleyace-update.XXXXXX")"
backup=""
cleanup() {
  rm -rf -- "$staging"
  if [[ -n "$backup" && ! -e "$target" ]]; then
    mv -- "$backup" "$target"
  fi
}
trap cleanup EXIT
cp -R --no-preserve=ownership -- "$source_dir/." "$staging/"
find "$staging" -type d -exec chmod 0755 {} +
find "$staging" -type f -exec chmod 0644 {} +
chmod 0755 "$staging/volley_ace"
if [[ -e "$target" ]]; then
  backup="$(mktemp -d "$install_parent/volleyace.bak.XXXXXX")"
  rmdir -- "$backup"
  mv -- "$target" "$backup"
fi
mv -- "$staging" "$target"
echo "VolleyAce update installed in $target"
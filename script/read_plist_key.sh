#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLIST_PATH="${HIMARKDOWN_INFO_PLIST:-$ROOT_DIR/Packaging/Info.plist}"

print_usage() {
  cat <<'USAGE'
Usage: ./script/read_plist_key.sh <plist-key>

Reads a top-level key from Packaging/Info.plist.
Set HIMARKDOWN_INFO_PLIST to read from a staged app bundle plist instead.
USAGE
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  print_usage
  exit 0
elif [[ $# -ne 1 ]]; then
  print_usage >&2
  exit 64
fi

KEY="$1"

if [[ ! -f "$PLIST_PATH" ]]; then
  echo "Info.plist not found: $PLIST_PATH" >&2
  exit 66
fi

/usr/libexec/PlistBuddy -c "Print :$KEY" "$PLIST_PATH"

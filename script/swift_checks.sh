#!/usr/bin/env bash
# Keep development tools outside the app's SwiftPM graph and build phases.
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-check}" in
  check|format) mode="${1:-check}" ;;
  *) echo "Usage: $0 [check|format]" >&2; exit 2 ;;
esac

cache=build/swift-tools
mkdir -p "$cache"
work="$(mktemp -d "$cache/run.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT

# Verify cached archives on every invocation. Extract only the executable.
prepare() {
  local name="$1" url="$2" digest="$3" archive="$cache/$1-$3.zip"
  local input="$archive"
  if [[ ! -f "$archive" ]]; then
    input="$work/download.zip"
    curl --fail --silent --show-error --location --proto '=https' --retry 2 \
      "$url" -o "$input"
  fi
  if ! echo "$digest  $input" | shasum -a 256 --check --status; then
    echo "Invalid $name archive: $input" >&2
    exit 1
  fi
  if [[ "$input" != "$archive" ]]; then mv "$input" "$archive"; fi
  unzip -p "$archive" "$name" > "$work/$name"
  chmod +x "$work/$name"
}

prepare swiftformat https://github.com/nicklockwood/SwiftFormat/releases/download/0.64.8/swiftformat.zip \
  0e72c4bbd35c795723fcb1d9baf672eecac1a9569fed1bd8afc2f79f0c0ce67b
prepare swiftlint https://github.com/realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip \
  c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0

# Both tools receive the same snapshot of tracked paths, including staged
# additions. Skip unstaged deletions and never follow links out of the repo.
git ls-files -z '*.swift' > "$work/tracked"
while IFS= read -r -d '' file; do
  [[ -f "$file" && ! -L "$file" ]] || continue
  parent="$file"
  while [[ "$parent" == */* ]]; do
    parent="${parent%/*}"
    if [[ -L "$parent" ]]; then
      echo "Refusing to process $file through symlink $parent" >&2
      exit 1
    fi
  done
  printf './%s\0' "$file"
done < "$work/tracked" > "$work/files"
[[ -s "$work/files" ]] || { echo "No tracked Swift files found." >&2; exit 1; }

set -- --config .swiftformat --cache ignore --max-concurrent-files 3
if [[ "$mode" == check ]]; then set -- "$@" --lint; fi
status=0
xargs -0 "$work/swiftformat" "$@" < "$work/files" || status=1
xargs -0 "$work/swiftlint" lint --config .swiftlint.yml --force-exclude \
  --strict --quiet --no-cache --disable-sourcekit < "$work/files" || status=1
exit "$status"

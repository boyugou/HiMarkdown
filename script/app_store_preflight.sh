#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

usage() {
  cat <<'USAGE'
Usage: ./script/app_store_preflight.sh [--skip-tests]

Runs the local Mac App Store readiness gate:
  1. Swift test suite, including packaging metadata assertions
  2. Staged .app bundle metadata and launch-smoke verification
  3. Release .app bundle resource/layout verification without signing
  4. Version key readability from Packaging/Info.plist

Options:
  --skip-tests   Skip swift test and only verify packaging scripts/metadata
  -h, --help     Show this help
USAGE
}

SKIP_TESTS=0
for arg in "$@"; do
  case "$arg" in
    --skip-tests)
      SKIP_TESTS=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      usage >&2
      exit 64
      ;;
  esac
done

run_step() {
  local title="$1"
  shift
  echo "==> $title"
  "$@"
}

if [[ "$SKIP_TESTS" -eq 0 ]]; then
  run_step "Swift tests" swift test
fi

run_step "Staged bundle metadata and launch smoke" ./script/build_and_run.sh --verify
run_step "Release bundle metadata" ./script/package_app.sh --check-bundle

SHORT_VERSION="$(./script/read_plist_key.sh CFBundleShortVersionString | tr -d '[:space:]')"
BUNDLE_VERSION="$(./script/read_plist_key.sh CFBundleVersion | tr -d '[:space:]')"

if [[ ! "$SHORT_VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
  echo "Invalid CFBundleShortVersionString: $SHORT_VERSION" >&2
  exit 65
fi

if [[ ! "$BUNDLE_VERSION" =~ ^[0-9]+$ ]]; then
  echo "Invalid CFBundleVersion: $BUNDLE_VERSION" >&2
  exit 65
fi

echo "==> Version"
echo "CFBundleShortVersionString=$SHORT_VERSION"
echo "CFBundleVersion=$BUNDLE_VERSION"
echo "App Store preflight passed."

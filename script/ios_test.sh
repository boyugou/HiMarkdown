#!/bin/bash
# Builds and tests the iOS/iPadOS app on a simulator.
#
#   ./script/ios_test.sh                 # unit + UI tests, iPhone simulator
#   ./script/ios_test.sh --ipad          # same on an iPad simulator
#   ./script/ios_test.sh --unit-only     # skip the slower XCUITest flows
#   ./script/ios_test.sh --destination 'platform=iOS Simulator,id=...'
#
# Regenerates the Xcode project from project.yml first (the .xcodeproj is
# not committed; the manifest is the source of truth).
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="iPhone 17 Pro"
DESTINATION=""
ONLY_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ipad) DEVICE="iPad Pro 11-inch (M5)"; shift ;;
    --unit-only) ONLY_ARGS+=(-only-testing:HiMarkdown-iOSTests); shift ;;
    --destination)
      [[ $# -ge 2 && -n "$2" ]] || { echo "--destination requires an xcodebuild destination" >&2; exit 2; }
      DESTINATION="$2"
      shift 2
      ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
if [[ -z "$DESTINATION" ]]; then
  DESTINATION="platform=iOS Simulator,name=${DEVICE}"
fi

command -v xcodegen >/dev/null || { echo "xcodegen is required (brew install xcodegen)" >&2; exit 1; }
xcodegen generate
xcodebuild -project HiMarkdown.xcodeproj -scheme HiMarkdown-iOS \
  -destination "$DESTINATION" \
  "${ONLY_ARGS[@]+"${ONLY_ARGS[@]}"}" test

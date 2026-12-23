#!/bin/bash
# Builds and tests the iPhone and iPad app on a simulator.
#
#   ./script/ios_test.sh                       # unit and interface tests, iPhone
#   ./script/ios_test.sh --unit-only           # without the slower interface tests
#   ./script/ios_test.sh --ipad                # on an iPad
#   ./script/ios_test.sh --test ShareInboxTests --test MarkdownListItemTypingTests/testReturn
#   ./script/ios_test.sh --skip-build          # test what the last run has built
#   ./script/ios_test.sh --destination 'platform=iOS Simulator,id=...'
#
# Regenerates the Xcode project from project.yml first (the .xcodeproj is not committed; the
# manifest is the source of truth). Prints failures and totals. The complete output is in
# build/test-logs. A simulator that this script starts is shut down at the end. Tests that write
# nothing for ten minutes are stopped.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${CI:-}${HEAVY_LOCK_HELD:-}" ]]; then exec ./script/heavy.sh ./script/ios_test.sh "$@"; fi

device="iPhone"
destination=""
build=1
only=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ipad) device="iPad"; shift ;;
    --unit-only) only+=(-only-testing:HiMarkdown-iOSTests); shift ;;
    --skip-build) build=0; shift ;;
    --test)
      [[ $# -ge 2 && -n "$2" ]] || { echo "--test requires a class, or a class and a test" >&2; exit 2; }
      target="HiMarkdown-iOSTests"
      [[ "$2" == *UITests* ]] && target="HiMarkdown-iOSUITests"
      only+=("-only-testing:$target/$2")
      shift 2
      ;;
    --destination)
      [[ $# -ge 2 && -n "$2" ]] || { echo "--destination requires an xcodebuild destination" >&2; exit 2; }
      destination="$2"
      shift 2
      ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

simulator=""
if [[ -z "$destination" ]]; then
  # The first device of this kind with the newest system. A running one belongs to somebody else.
  simulator="$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    system = re.search(r"\.iOS-([\d-]+)$", runtime)
    if system:
        version = [int(part) for part in system[1].split("-")]
        found += [(version, device["udid"]) for device in devices
                  if device["state"] == "Shutdown"
                  and device["deviceTypeIdentifier"].split(".")[-1].startswith(sys.argv[1] + "-")
                  and " " .join(device["name"].split()[:1]) == sys.argv[1]]
found.sort(key=lambda item: item[0])
print([udid for version, udid in found if version == found[-1][0]][0] if found else "")
' "$device")"
  [[ -n "$simulator" ]] || { echo "No $device simulator is free. Create one with xcrun simctl create." >&2; exit 1; }
  destination="platform=iOS Simulator,id=$simulator"
fi

logs="$PWD/build/test-logs"
products="$PWD/build/ios"
mkdir -p "$logs"
if ((build)); then
  command -v xcodegen >/dev/null || { echo "xcodegen is required (brew install xcodegen)" >&2; exit 1; }
  xcodegen generate --quiet
  if ! xcodebuild -project HiMarkdown.xcodeproj -scheme HiMarkdown-iOS -destination "$destination" \
    -derivedDataPath "$products" -jobs "${BUILD_JOBS:-4}" COMPILER_INDEX_STORE_ENABLE=NO \
    build-for-testing > "$logs/ios-build.log" 2>&1; then
    grep -E "error:" "$logs/ios-build.log" | sort -u | head -30 || tail -30 "$logs/ios-build.log"
    exit 1
  fi
fi

status=0
xcodebuild -project HiMarkdown.xcodeproj -scheme HiMarkdown-iOS -destination "$destination" \
  -derivedDataPath "$products" ${only[@]+"${only[@]}"} test-without-building \
  > "$logs/ios-test.log" 2>&1 &
run=$!
trap 'kill "$run" 2>/dev/null || true' EXIT
# When a simulator does not start the tests, xcodebuild waits without an end, and everything else on
# this Mac waits with it. The interface tests write a line at least every minute.
quiet_minutes="${QUIET_MINUTES:-10}"
while kill -0 "$run" 2>/dev/null; do
  sleep 5
  [[ -z "$(find "$logs/ios-test.log" -mmin "+$quiet_minutes")" ]] && continue
  echo "The tests have written nothing for $quiet_minutes minutes and were stopped." >&2
  kill "$run" 2>/dev/null || true
  sleep 5
  kill -9 "$run" 2>/dev/null || true
done
wait "$run" || status=$?
trap - EXIT
if [[ -n "$simulator" ]]; then xcrun simctl shutdown "$simulator" 2>/dev/null || true; fi
grep -E " error: |Restarting after|crashed" "$logs/ios-test.log" | grep -v ProcessSuspension | sed "s#$PWD/##" | sort -u | head -60 || true
grep -E "Executed [0-9]+ test" "$logs/ios-test.log" | tail -1 | sed 's/^[[:space:]]*//' || true
if ! grep -qE "Executed [1-9][0-9]* test" "$logs/ios-test.log"; then
  echo "No test has run:"
  tail -5 "$logs/ios-test.log"
  exit 1
fi
exit "$status"

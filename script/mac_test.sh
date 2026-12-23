#!/bin/bash
# Builds the Mac app's tests and runs them in groups side by side, in about half the time of
# `swift test`.
#
#   ./script/mac_test.sh                          # everything
#   ./script/mac_test.sh MarkdownParserTests      # these classes
#   ./script/mac_test.sh MarkdownParserTests/testNestedLists
#
# Prints failures and one line for each group. The complete output is in build/test-logs.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${CI:-}${HEAVY_LOCK_HELD:-}" ]]; then exec ./script/heavy.sh ./script/mac_test.sh "$@"; fi

logs="$PWD/build/test-logs"
mkdir -p "$logs"
if ! swift build --build-tests -j "${BUILD_JOBS:-4}" > "$logs/build.log" 2>&1; then
  grep -E "error:" "$logs/build.log" | sort -u | head -30 || tail -30 "$logs/build.log"
  exit 1
fi
products="$(swift build --show-bin-path)"
rm -f "$logs"/group-*.log "$logs"/group-*.txt

if [[ $# -gt 0 ]]; then
  names=()
  for name in "$@"; do names+=("HiMarkdownTests.$name"); done
  (IFS=,; echo "${names[*]}") > "$logs/group-0.txt"
else
  python3 - "$logs" <<'PY'
import collections
import re
import sys
from pathlib import Path

logs = Path(sys.argv[1])
# Tests that use what the whole computer or the whole process shares run one after another.
SHARED = re.compile(
    r"NSPasteboard|UserDefaults|overridePreference|EditorPreferences|NSApp\b|NSWorkspace|AppDelegate|NSWindow\("
    r"|makeKeyAndOrderFront|orderFront|makeFirstResponder|makeMarkdownTextViewFocusedEditor|homeDirectory"
    r"|applicationSupport|NotificationCenter\.default|DistributedNotification",
    re.IGNORECASE,
)
CLASS = re.compile(r"^(?:@MainActor\s+)?(?:final )?class (\w+)\s*:\s*\w*TestCase", re.MULTILINE)
times_file = logs / "times.txt"
times = collections.Counter()
if times_file.exists():
    times.update({name: float(seconds) for name, seconds in map(str.split, times_file.read_text().splitlines())})

shared, others = [], []
for file in sorted(Path("Tests/HiMarkdownTests").rglob("*.swift")):
    text = file.read_text(encoding="utf-8")
    (shared if SHARED.search(text) else others).extend(CLASS.findall(text))
groups: list[list[str]] = [[], []]
load = [0.0, 0.0]
for name in sorted(others, key=lambda name: -times[name]):
    shortest = load.index(min(load))
    groups[shortest].append(name)
    load[shortest] += times[name] + 0.01
for number, group in enumerate([shared, *groups]):
    (logs / f"group-{number}.txt").write_text(",".join(f"HiMarkdownTests.{name}" for name in group))
PY
  for bundle in MarkdownCoreTests PlatformKitTests; do echo "$bundle" > "$logs/group-$bundle.txt"; done
fi

status=0
jobs=()
for list in "$logs"/group-*.txt; do
  group="$(basename "$list" .txt)"
  case "$group" in
    group-[0-9]) command=(xcrun xctest -XCTest "$(cat "$list")" "$products/HiMarkdownTests.xctest") ;;
    *) command=(xcrun xctest "$products/$(cat "$list").xctest") ;;
  esac
  "${command[@]}" > "$logs/$group.log" 2>&1 &
  jobs+=("$!:$group")
done
if [[ $# -eq 0 ]]; then
  swift test --skip-build --disable-xctest > "$logs/group-swift-testing.log" 2>&1 &
  jobs+=("$!:group-swift-testing")
fi
for job in "${jobs[@]}"; do
  if ! wait "${job%%:*}"; then
    status=1
    echo "FAILED ${job#*:}, last test: $(grep "' started" "$logs/${job#*:}.log" | tail -1)"
  fi
done

for log in "$logs"/group-*.log; do
  echo "$(basename "$log" .log): $(grep -E "Executed [0-9]+ test|Test run with [1-9]" "$log" | tail -1 | sed 's/^[[:space:]]*//')"
done
grep -hE "error: -\[|recorded an issue|Fatal error|crashed" "$logs"/group-*.log | sed "s#$PWD/##" | sort -u | head -60 || true
if [[ $# -gt 0 ]] && ! grep -q "Executed [1-9]" "$logs/group-0.log"; then
  echo "No test has this name."
  status=1
fi
if [[ $# -eq 0 && $status -eq 0 ]]; then
  sed -nE "s/^Test Case '-\[[A-Za-z]+\.([A-Za-z0-9_]+) .*\((.*) seconds\).*/\1 \2/p" "$logs"/group-[0-9].log \
    | awk '{ total[$1] += $2 } END { for (name in total) print name, total[name] }' > "$logs/times.txt"
fi
exit "$status"

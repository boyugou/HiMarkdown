#!/bin/bash
# Compares the speed of this checkout with another commit on this computer, with the 1 MB document
# of the benchmarks.
#
#   ./script/compare_speed.sh               # with the point where this branch left next, or main
#   ./script/compare_speed.sh <commit>
#
# Builds both in release mode and runs each of them twice, by turns. The table has the lower
# result of the two runs. Instructions hardly depend on what else the computer does. A virtual
# machine, as on GitHub, cannot count them, so there the processor time has to do.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${CI:-}${HEAVY_LOCK_HELD:-}" ]]; then exec ./script/heavy.sh ./script/compare_speed.sh "$@"; fi

commit="$(git rev-parse --verify "${1:-$(git merge-base "$(git rev-parse --verify --quiet origin/next || echo origin/main)" HEAD)}^{commit}")"
other="$PWD/build/speed-base"
logs="$PWD/build/test-logs"
mkdir -p "$logs"
git worktree remove --force "$other" 2>/dev/null || true
git worktree add --quiet --detach "$other" "$commit"
trap 'git worktree remove --force "$other"' EXIT

tests="MarkdownPerformanceBenchmarks/test(Parser|Renderer|Load|Open|LiveInputRender|LiveInputRenderEnd|ReturnKey"
tests+="|Delete|SelectionRender|TypingSweep)OneMegabyteBenchmark"
options=(-c release -Xswiftc -enable-testing)
for folder in "$other" "$PWD"; do
  if ! swift build --package-path "$folder" --build-tests "${options[@]}" -j "${BUILD_JOBS:-4}" \
    > "$logs/speed-build.log" 2>&1; then
    grep "error:" "$logs/speed-build.log" | sort -u | head -20
    exit 1
  fi
done
for round in 1 2; do
  for side in before after; do
    folder="$PWD"
    if [[ $side == before ]]; then folder="$other"; fi
    log="$logs/speed-$side-$round.log"
    if ! HIMARKDOWN_RUN_BENCHMARKS=1 swift test --package-path "$folder" "${options[@]}" --skip-build \
      --disable-swift-testing --filter "$tests" > "$log" 2>&1; then
      grep -E "error:|failed" "$log" | head -20 || tail -20 "$log"
      exit 1
    fi
  done
done

python3 - "$logs" <<'PY'
import re
import sys
from pathlib import Path

MEASURED = re.compile(r"test(\w+)OneMegabyteBenchmark\]' measured \[(.+?), (.+?)\] average: ([\d.]+)")
METRICS = {"CPU Instructions Retired": "instructions", "CPU Time": "processor time"}
best: dict[tuple[str, str], dict[str, float]] = {}
for side in ("before", "after"):
    for number in (1, 2):
        text = Path(sys.argv[1], f"speed-{side}-{number}.log").read_text(encoding="utf-8")
        for test, metric, unit, value in MEASURED.findall(text):
            if metric in METRICS:
                sides = best.setdefault((test, f"{METRICS[metric]}, {unit}"), {})
                sides[side] = min(float(value), sides.get(side, float("inf")))
        for line in text.splitlines():
            if re.search(r"caret jumps:|keystrokes:|cpu:|instr:", line):
                print(f"{side:7}{number}  {line.strip()}")
if not best:
    sys.exit("No measurements in " + sys.argv[1])
print(f"\n{'':44}{'before':>14}{'after':>14}{'change':>10}")
counted = any(metric.startswith("instructions") for _, metric in best)
for (test, metric), sides in sorted(best.items()):
    if counted and not metric.startswith("instructions"):
        continue
    before, after = sides.get("before", 0), sides.get("after", 0)
    if before and after:
        print(f"{test + ' ' + metric:44}{before:14.4g}{after:14.4g}{(after / before - 1) * 100:+9.1f}%")
PY

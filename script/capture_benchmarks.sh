#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESULTS_DIR="${HIMARKDOWN_BENCHMARK_RESULTS_DIR:-$ROOT_DIR/BenchmarkResults}"
TIMESTAMP="$(date -u +"%Y%m%dT%H%M%SZ")"
RESULT_FILE="$RESULTS_DIR/benchmark-$TIMESTAMP.log"
DRY_RUN=0
BENCHMARK_ARGS=()
SIZE_FILTER="all"
OPERATION_FILTER="all"

usage() {
  echo "Usage: ./script/capture_benchmarks.sh [--size NAME] [--operation NAME] [--dry-run]"
  echo
  echo "Runs long-document benchmarks and stores timestamped output under BenchmarkResults/."
  echo
  echo "Options:"
  echo "  --size        Capture only one benchmark size from run_benchmarks.sh --list-plan."
  echo "  --operation   Capture only one operation from run_benchmarks.sh --list-plan."
  echo "  --dry-run     Write the capture header and benchmark command without running tests."
  echo "  --help        Show this help text."
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --size)
      [[ $# -ge 2 ]] || { echo "--size requires a value" >&2; exit 64; }
      SIZE_FILTER="$2"
      BENCHMARK_ARGS+=("--size" "$2")
      shift 2
      ;;
    --operation)
      [[ $# -ge 2 ]] || { echo "--operation requires a value" >&2; exit 64; }
      OPERATION_FILTER="$2"
      BENCHMARK_ARGS+=("--operation" "$2")
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if ! "$ROOT_DIR/script/run_benchmarks.sh" ${BENCHMARK_ARGS[@]+"${BENCHMARK_ARGS[@]}"} --dry-run >/dev/null; then
  exit 64
fi

mkdir -p "$RESULTS_DIR"

if git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  GIT_COMMIT="$(git -C "$ROOT_DIR" rev-parse --short HEAD)"
  if git -C "$ROOT_DIR" diff --quiet && git -C "$ROOT_DIR" diff --cached --quiet; then
    GIT_WORKTREE="clean"
  else
    GIT_WORKTREE="dirty"
  fi
else
  GIT_COMMIT="unknown"
  GIT_WORKTREE="unknown"
fi

{
  echo "Hi Markdown benchmark capture"
  echo "timestamp_utc=$TIMESTAMP"
  echo "git_commit=$GIT_COMMIT"
  echo "git_worktree=$GIT_WORKTREE"
  echo "swift=$(/usr/bin/swift --version | head -n 1)"
  echo "os_version=$(sw_vers -productName) $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
  echo "machine=$(uname -m)"
  echo "benchmark_size=$SIZE_FILTER"
  echo "benchmark_operation=$OPERATION_FILTER"
  echo
} | tee "$RESULT_FILE"

if [[ "$DRY_RUN" == "1" ]]; then
  echo "dry_run=1" | tee -a "$RESULT_FILE"
  "$ROOT_DIR/script/run_benchmarks.sh" ${BENCHMARK_ARGS[@]+"${BENCHMARK_ARGS[@]}"} --dry-run | tee -a "$RESULT_FILE"
  echo
  echo "Benchmark dry run saved to $RESULT_FILE"
  exit 0
fi

"$ROOT_DIR/script/run_benchmarks.sh" ${BENCHMARK_ARGS[@]+"${BENCHMARK_ARGS[@]}"} 2>&1 | tee -a "$RESULT_FILE"

echo
echo "Benchmark output saved to $RESULT_FILE"

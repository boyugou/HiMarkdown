#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAN_FILE="$ROOT_DIR/Sources/HiMarkdown/Editor/MarkdownPerformanceBenchmarkPlan.swift"

list_plan_items() {
  local section="$1"
  /usr/bin/sed -n "/static let $section = \\[/,/^    \\]/p" "$PLAN_FILE" |
    /usr/bin/sed -n 's/.*name: "\([^"]*\)".*/\1/p'
}

SIZE_FILTER=""
OPERATION_FILTER=""
DRY_RUN=0
CONFIGURATION=release

usage() {
  echo "Usage: ./script/run_benchmarks.sh [--list-plan]"
  echo "       ./script/run_benchmarks.sh [--size NAME] [--operation NAME] [--debug] [--dry-run]"
  echo
  echo "Runs the opt-in long-document XCTest benchmark suite in a release build."
  echo "Set up is handled by the script through HIMARKDOWN_RUN_BENCHMARKS=1."
  echo
  echo "Options:"
  echo "  --list-plan   Print benchmark document sizes and operations without running tests."
  echo "  --size        Run only one benchmark size from --list-plan, e.g. \"5 MB\"."
  echo "  --operation   Run only one operation from --list-plan, e.g. \"Input Render\"."
  echo "  --debug       Build in debug instead of release (numbers are not comparable)."
  echo "  --dry-run     Print the swift test command without running it."
  echo "  --help        Show this help text."
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 0
elif [[ "${1:-}" == "--list-plan" ]]; then
  echo "Hi Markdown benchmark plan"
  echo
  echo "Document sizes:"
  # Not a loop with `echo`: the end of the process it reads from can interrupt its output.
  list_plan_items "documentSizes" | /usr/bin/sed 's/^/  - /'
  echo
  echo "Operations:"
  list_plan_items "operations" | /usr/bin/sed 's/^/  - /'
  exit 0
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --size)
      [[ $# -ge 2 ]] || { echo "--size requires a value" >&2; exit 64; }
      SIZE_FILTER="$2"
      shift 2
      ;;
    --operation)
      [[ $# -ge 2 ]] || { echo "--operation requires a value" >&2; exit 64; }
      OPERATION_FILTER="$2"
      shift 2
      ;;
    --debug)
      CONFIGURATION=debug
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

contains_plan_item() {
  local section="$1"
  local expected="$2"
  while IFS= read -r item; do
    [[ "$item" == "$expected" ]] && return 0
  done < <(list_plan_items "$section")
  return 1
}

size_test_fragment() {
  case "$1" in
    "1 MB") echo "OneMegabyte" ;;
    "5 MB") echo "FiveMegabyte" ;;
    "10 MB") echo "TenMegabyte" ;;
    *) return 1 ;;
  esac
}

operation_test_fragment() {
  case "$1" in
    "Parse") echo "Parser" ;;
    "Render") echo "Renderer" ;;
    "Redundant Render") echo "RedundantRenderer" ;;
    "Load") echo "Load" ;;
    "Save") echo "Save" ;;
    "Search") echo "Search" ;;
    "Scroll") echo "Scroll" ;;
    "Input") echo "Input" ;;
    "Input Render") echo "InputRender" ;;
    "Live Input Render") echo "LiveInputRender" ;;
    "Edit Invalidation") echo "EditInvalidation" ;;
    "Render Application") echo "RenderApplication" ;;
    "Delete") echo "Delete" ;;
    "Statistics") echo "Statistics" ;;
    "Selection Render") echo "SelectionRender" ;;
    "Return Key") echo "ReturnKey" ;;
    "Open") echo "Open" ;;
    "Live Input Render End") echo "LiveInputRenderEnd" ;;
    "Typing Sweep") echo "TypingSweep" ;;
    *) return 1 ;;
  esac
}

if [[ -n "$SIZE_FILTER" ]] && ! contains_plan_item "documentSizes" "$SIZE_FILTER"; then
  echo "Unknown benchmark size: $SIZE_FILTER" >&2
  exit 64
fi

if [[ -n "$OPERATION_FILTER" ]] && ! contains_plan_item "operations" "$OPERATION_FILTER"; then
  echo "Unknown benchmark operation: $OPERATION_FILTER" >&2
  exit 64
fi

FILTER="MarkdownPerformanceBenchmarks"
if [[ -n "$SIZE_FILTER" && -n "$OPERATION_FILTER" ]]; then
  FILTER="MarkdownPerformanceBenchmarks/test$(operation_test_fragment "$OPERATION_FILTER")$(size_test_fragment "$SIZE_FILTER")Benchmark"
elif [[ -n "$SIZE_FILTER" ]]; then
  FILTER="MarkdownPerformanceBenchmarks/.*$(size_test_fragment "$SIZE_FILTER")Benchmark"
elif [[ -n "$OPERATION_FILTER" ]]; then
  FILTER="MarkdownPerformanceBenchmarks/test$(operation_test_fragment "$OPERATION_FILTER").*Benchmark"
fi

COMMAND=(/usr/bin/swift test --package-path "$ROOT_DIR" -c "$CONFIGURATION")
if [[ "$CONFIGURATION" == "release" ]]; then
  # The tests import internal symbols, which a release build only keeps with testing enabled.
  COMMAND+=(-Xswiftc -enable-testing)
fi
COMMAND+=(--filter "$FILTER")

if [[ "$DRY_RUN" == "1" ]]; then
  printf 'HIMARKDOWN_RUN_BENCHMARKS=1'
  printf ' %q' "${COMMAND[@]}"
  printf '\n'
  exit 0
fi

HIMARKDOWN_RUN_BENCHMARKS=1 "${COMMAND[@]}"

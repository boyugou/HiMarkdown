#!/bin/bash
# End-to-end verification of the macOS WKWebView-backed exports (PDF / PNG /
# self-contained HTML).
#
# These paths drive WKWebView (paginated print, full-page snapshot, math and
# Mermaid pre-render), which needs a windowed AppKit run loop the headless
# SwiftPM test runner lacks (it traps), so they can't be covered by `swift test`.
# This script drives the real staged app instead: it launches with
# HIMARKDOWN_EXPORT_SOURCE / _OUT / _FORMAT set, which renders the source and
# exits (see AppDelegate), then asserts the artifact is well-formed.
#
# Usage: ./script/verify_macos_export.sh [pdf|png|html|epub|all] [source.md]
set -euo pipefail

cd "$(dirname "$0")/.."
FORMAT="${1:-all}"
SOURCE="${2:-$PWD/Samples/showcase.md}"
APP="dist/Hi Markdown.app/Contents/MacOS/HiMarkdown"

echo "Building + staging the app bundle..."
./script/build_and_run.sh --check-bundle >/dev/null

run_export () {
    # $1 = format, $2 = output path
    rm -f "$2"
    # The hook force-exits the moment the artifact is written (to skip GUI
    # teardown), so the app dies by signal and the shell would print a cosmetic
    # job-control trap line. Run launch + wait in a subshell with stderr
    # discarded to swallow it; the file at $2 is the source of truth.
    (
        HIMARKDOWN_EXPORT_FORMAT="$1" HIMARKDOWN_EXPORT_SOURCE="$SOURCE" HIMARKDOWN_EXPORT_OUT="$2" \
            "$APP" >/dev/null 2>&1 &
        child=$!
        for _ in $(seq 1 60); do
            kill -0 "$child" 2>/dev/null || break
            sleep 1
        done
        kill -9 "$child" 2>/dev/null || true
        wait "$child" 2>/dev/null || true
    ) 2>/dev/null
}

verify_pdf () {
    local out; out="$(mktemp -t himarkdown_pdf).pdf"
    run_export pdf "$out"
    local pages size
    pages=$(/usr/bin/swift - "$out" <<'SWIFT'
import Quartz
import Foundation
guard let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else { print(-1); exit(0) }
print(doc.pageCount)
SWIFT
)
    size=$(stat -f%z "$out" 2>/dev/null || echo 0)
    rm -f "$out"
    echo "  PDF:  pageCount=$pages, size=$size bytes"
    [ "$pages" -gt 1 ] && [ "$size" -gt 1000 ] && [ "$size" -lt 50000000 ]
}

verify_png () {
    local out; out="$(mktemp -t himarkdown_png).png"
    run_export png "$out"
    local size header
    size=$(stat -f%z "$out" 2>/dev/null || echo 0)
    # PNG magic: 89 50 4E 47
    header=$(xxd -p -l 4 "$out" 2>/dev/null || echo "")
    rm -f "$out"
    echo "  PNG:  size=$size bytes, header=$header"
    [ "$header" = "89504e47" ] && [ "$size" -gt 1000 ] && [ "$size" -lt 80000000 ]
}

verify_html () {
    local out; out="$(mktemp -t himarkdown_html).html"
    run_export html "$out"
    local size ok=1
    size=$(stat -f%z "$out" 2>/dev/null || echo 0)
    # Rendered constructs must be present; raw markup must not leak.
    for need in "<table" "<pre" "<svg" "alert-note"; do
        grep -q "$need" "$out" 2>/dev/null || { echo "  HTML: missing $need"; ok=0; }
    done
    for leak in '\[!NOTE\]' '\\frac'; do
        grep -q "$leak" "$out" 2>/dev/null && { echo "  HTML: leaked $leak"; ok=0; }
    done
    rm -f "$out"
    echo "  HTML: size=$size bytes"
    [ "$ok" -eq 1 ] && [ "$size" -gt 1000 ]
}

verify_epub () {
    local out; out="$(mktemp -t himarkdown_epub).epub"
    run_export epub "$out"
    local size header ok=1 mimetype
    size=$(stat -f%z "$out" 2>/dev/null || echo 0)
    # ZIP local-file-header magic: 50 4B 03 04.
    header=$(xxd -p -l 4 "$out" 2>/dev/null || echo "")
    [ "$header" = "504b0304" ] || { echo "  EPUB: bad ZIP header $header"; ok=0; }
    # mimetype entry must be exactly the EPUB media type.
    mimetype=$(/usr/bin/unzip -p "$out" mimetype 2>/dev/null || echo "")
    [ "$mimetype" = "application/epub+zip" ] || { echo "  EPUB: mimetype='$mimetype'"; ok=0; }
    # Required structural entries must all be present.
    for entry in "META-INF/container.xml" "OEBPS/content.opf" "OEBPS/nav.xhtml" "OEBPS/content.xhtml"; do
        /usr/bin/unzip -l "$out" "$entry" 2>/dev/null | grep -q "$entry" || { echo "  EPUB: missing $entry"; ok=0; }
    done
    # Math must be pre-rendered to inline SVG in the content document (an EPUB
    # reader runs no MathJax script); raw math markup must not leak (mirrors the
    # HTML check, since the showcase source is math-heavy with no local images).
    # Piping a ~100KB+ string through `echo ... | grep` is unreliable here: grep -q
    # exits the instant it finds a match, and the writer can lose the rest of a
    # large single-line argument to the resulting SIGPIPE before grep's read
    # catches up, occasionally reporting a false "no match" under load. A
    # herestring hands grep the data via one fd instead of a live pipe.
    local content; content=$(/usr/bin/unzip -p "$out" "OEBPS/content.xhtml" 2>/dev/null || echo "")
    grep -q "<svg" <<< "$content" || { echo "  EPUB: content.xhtml missing rendered <svg math"; ok=0; }
    grep -q '\\frac' <<< "$content" && { echo "  EPUB: content.xhtml leaked raw \\frac math"; ok=0; }
    # Mermaid diagrams must be bundled as PNG image files and referenced from the
    # content document; the raw ```mermaid source block must not leak (the
    # showcase source carries two diagrams). An EPUB reader runs no Mermaid script,
    # so an unrendered diagram would show as literal DSL text.
    local diagram_entry diagram_png_header
    diagram_entry=$(/usr/bin/unzip -Z1 "$out" 2>/dev/null | grep "OEBPS/images/diagram-" | head -1)
    if [ -z "$diagram_entry" ]; then
        echo "  EPUB: no bundled Mermaid diagram image (OEBPS/images/diagram-*)"; ok=0
    else
        grep -q "$(basename "$diagram_entry")" <<< "$content" || { echo "  EPUB: content.xhtml does not reference $diagram_entry"; ok=0; }
        # The bundled diagram must be a real, non-trivial PNG (magic 89 50 4E 47).
        diagram_png_header=$(/usr/bin/unzip -p "$out" "$diagram_entry" 2>/dev/null | xxd -p -l 4 || echo "")
        [ "$diagram_png_header" = "89504e47" ] || { echo "  EPUB: $diagram_entry is not a PNG (header=$diagram_png_header)"; ok=0; }
        local diagram_bytes; diagram_bytes=$(/usr/bin/unzip -p "$out" "$diagram_entry" 2>/dev/null | wc -c | tr -d ' ')
        [ "$diagram_bytes" -gt 1000 ] || { echo "  EPUB: $diagram_entry is too small ($diagram_bytes bytes)"; ok=0; }
        echo "  EPUB: diagram=$diagram_entry, size=$diagram_bytes bytes, header=$diagram_png_header"
    fi
    grep -q 'class="mermaid"' <<< "$content" && { echo "  EPUB: content.xhtml leaked raw mermaid source block"; ok=0; }
    rm -f "$out"
    echo "  EPUB: size=$size bytes, mimetype=$mimetype"
    [ "$ok" -eq 1 ] && [ "$size" -gt 1000 ]
}

status=0
echo "Verifying export of $(basename "$SOURCE") in the live app run loop..."
case "$FORMAT" in
    pdf)  verify_pdf  || status=1 ;;
    png)  verify_png  || status=1 ;;
    html) verify_html || status=1 ;;
    epub) verify_epub || status=1 ;;
    all)
        verify_pdf  || status=1
        verify_png  || status=1
        verify_html || status=1
        verify_epub || status=1
        ;;
    *) echo "Unknown format: $FORMAT (expected pdf|png|html|epub|all)" >&2; exit 2 ;;
esac

if [ "$status" -eq 0 ]; then
    echo "PASS: export artifacts are well-formed."
else
    echo "FAIL: one or more export checks failed." >&2
    exit 1
fi

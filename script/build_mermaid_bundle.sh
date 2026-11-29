#!/bin/bash
#
# Rebuilds Sources/HiMarkdown/Resources/mermaid.bundle.js.
#
# Mermaid needs a DOM, so unlike the MathJax bundle (which runs in
# JavaScriptCore) it is loaded into an offscreen WKWebView at runtime by
# MermaidDiagramRenderer. This bundle is an IIFE that assigns the Mermaid module
# to `window.mermaid`; the renderer inlines it into a loadHTMLString harness so
# diagrams render fully offline (no network, no CDN), which the App Store
# sandbox requires.
#
# Node and npm are build-time-only tools. The app ships only the produced .js.
#
# Usage: script/build_mermaid_bundle.sh

set -euo pipefail

MERMAID_VERSION="10.9.1"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/Sources/HiMarkdown/Resources/mermaid.bundle.js"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cd "$WORK"
npm init -y >/dev/null 2>&1
npm install "mermaid@$MERMAID_VERSION" esbuild >/dev/null 2>&1

cat > entry.js <<'JS'
import mermaid from 'mermaid';
window.mermaid = mermaid;
JS

./node_modules/.bin/esbuild entry.js \
  --bundle --format=iife --minify \
  --outfile="$OUT"

echo "Wrote $OUT ($(du -h "$OUT" | cut -f1))"

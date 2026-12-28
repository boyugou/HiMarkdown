#!/bin/bash
#
# Rebuilds Sources/HiMarkdown/Resources/mermaid.bundle.js.
#
# Mermaid needs a DOM, so unlike the MathJax bundle (which runs in
# JavaScriptCore) it is loaded into a web view that nobody sees. The bundle
# assigns Mermaid to `window.mermaid`, and `DiagramPage` puts it into its page,
# so diagrams are drawn without a network.
#
# With a new version, look at every diagram type in a light and a dark theme
# (`DiagramLook+Mermaid.swift` sets colors by names that change between
# versions), and copy Mermaid's LICENSE and THIRD_PARTY_NOTICES into
# THIRD_PARTY_NOTICES.md and Sources/HiMarkdown/Resources/Acknowledgements.txt.
#
# Node and npm are build-time-only tools. The app ships only the produced .js.
#
# Usage: script/build_mermaid_bundle.sh

set -euo pipefail

MERMAID_VERSION="13.0.0"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/Sources/HiMarkdown/Resources/mermaid.bundle.js"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cd "$WORK"
npm init -y >/dev/null 2>&1
npm install --ignore-scripts "mermaid@$MERMAID_VERSION" esbuild >/dev/null 2>&1

cat > entry.js <<'JS'
import mermaid from 'mermaid';
window.mermaid = mermaid;
JS

./node_modules/.bin/esbuild entry.js \
  --bundle --format=iife --minify \
  --outfile="$OUT"

echo "Wrote $OUT ($(du -h "$OUT" | cut -f1))"

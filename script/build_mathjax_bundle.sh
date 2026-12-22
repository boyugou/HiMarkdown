#!/bin/bash
#
# Rebuilds Sources/MarkdownRender/Resources/mathjax-svg.bundle.js.
#
# The bundle is a DOM-free MathJax build: mathjax-full's liteAdaptor renders
# LaTeX to self-contained SVG (with `fontCache: 'none'`, so every glyph is an
# inline <path>, which is what MathJaxSVGDrawing reads and what an exported
# document can carry without shared <defs>). The
# bundle exposes `tex2svg(latex, display, usesDefinitions)`, which returns an SVG
# string, and `resetDefinitions()`. It is loaded into a JavaScriptCore context at
# runtime by MathJaxSVGRenderer; no browser, DOM, or network is involved.
#
# Node and npm are build-time-only tools. The app ships only the produced .js.
#
# Usage: script/build_mathjax_bundle.sh
set -euo pipefail

MATHJAX_VERSION="3.2.2"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/Sources/MarkdownRender/Resources/mathjax-svg.bundle.js"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cd "$WORK"
npm init -y >/dev/null 2>&1
npm install "mathjax-full@$MATHJAX_VERSION" esbuild >/dev/null 2>&1

cat > entry.js <<'JS'
const { mathjax } = require('mathjax-full/js/mathjax.js');
const { TeX } = require('mathjax-full/js/input/tex.js');
const { SVG } = require('mathjax-full/js/output/svg.js');
const { liteAdaptor } = require('mathjax-full/js/adaptors/liteAdaptor.js');
const { RegisterHTMLHandler } = require('mathjax-full/js/handlers/html.js');
const { AllPackages } = require('mathjax-full/js/input/tex/AllPackages.js');

const adaptor = liteAdaptor();
RegisterHTMLHandler(adaptor);

// Commands defined by a formula stay in the TeX input that read it, so each
// document's definitions get an input of their own.
function makeDocument() {
  const input = new TeX({ packages: AllPackages });
  const output = new SVG({ fontCache: 'none' });
  return { input, html: mathjax.document('', { InputJax: input, OutputJax: output }) };
}
const plain = makeDocument();
let defined = makeDocument();

// Returns the rendered SVG string, or an 'ERR:' prefixed message on failure.
// The Swift side treats any non-<svg> result as a render failure. Labels are
// forgotten each time, because the same formula is laid out again while it is
// edited and MathJax rejects a label it has seen.
function convert(target, latex, display) {
  try {
    target.input.reset();
    return adaptor.outerHTML(target.html.convert(String(latex), { display: !!display }));
  } catch (e) {
    return 'ERR:' + e.toString();
  }
}

// With `usesDefinitions`, the formula can use the commands defined by those laid
// out this way since `resetDefinitions`, and defines its own for the next ones.
globalThis.tex2svg = function (latex, display, usesDefinitions) {
  return convert(usesDefinitions ? defined : plain, latex, display);
};

globalThis.resetDefinitions = function () {
  defined = makeDocument();
};
JS

./node_modules/.bin/esbuild entry.js \
  --bundle --format=iife --platform=neutral \
  --outfile="$OUT"

echo "Wrote $OUT ($(du -h "$OUT" | cut -f1), MathJax $MATHJAX_VERSION, Apache-2.0)"

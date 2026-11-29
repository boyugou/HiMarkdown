# Third-Party Notices

Hi Markdown bundles the following third-party software as compiled JavaScript
resources. Each is used exactly as distributed by its upstream project; neither
is modified beyond the build step described in `script/build_mathjax_bundle.sh`
and `script/build_mermaid_bundle.sh`.

## MathJax (mathjax-full)

- **Version:** 3.2.2
- **License:** Apache License, Version 2.0
- **Upstream:** https://github.com/mathjax/MathJax-src
- **Used as:** `Sources/MarkdownRender/Resources/mathjax-svg.bundle.js` — a
  DOM-free build (`liteAdaptor`) that renders LaTeX to inline SVG inside a
  JavaScriptCore context, with no browser, DOM, or network involved.

A copy of the Apache License, Version 2.0 is included in this repository's own
`LICENSE` file, which governs mathjax-full identically.

## Mermaid

- **Version:** 10.9.1
- **License:** MIT License
- **Upstream:** https://github.com/mermaid-js/mermaid
- **Used as:** `Sources/HiMarkdown/Resources/mermaid.bundle.js` — an IIFE bundle
  assigned to `window.mermaid`, loaded into an offscreen WebView to render
  fenced ` ```mermaid ` blocks to inline SVG.

```
MIT License

Copyright (c) Mermaid contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

For the authoritative, current license text of either project, see its
upstream repository linked above.

## CommonMark specification examples (test fixture)

- **Version:** 0.31.2
- **License:** Creative Commons Attribution-ShareAlike 4.0 International
- **Upstream:** https://spec.commonmark.org/ (John MacFarlane and contributors)
- **Used as:** `Tests/HiMarkdownTests/Fixtures/commonmark-spec-0.31.2.json` — the
  specification's examples as published (`spec.json`), unmodified. It is test
  data only: it is not part of any shipped product, and the conformance test
  reads it to compare the HTML exporter against the specification.

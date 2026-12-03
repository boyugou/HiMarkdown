# Math

Hi Markdown renders mathematics written in TeX/LaTeX syntax through a bundled MathJax build that runs in JavaScriptCore with no network access, giving the editor full-LaTeX layout for inline and display expressions while the `.md` source stays byte-for-byte intact. This document specifies the math delimiters, triggers, editing model, supported TeX features, chemistry and physics extensions, equation numbering, line-breaking rules, and the copy/export representations. Each feature carries a **Status:** of `Supported`, `Partial`, or `Planned`, decided against the current build's capabilities.

## Rendering engine

### MathJax-in-JavaScriptCore

**Status:** Supported

Math is rendered by a DOM-free MathJax SVG bundle executed in JavaScriptCore, so the editor displays rendered output rather than raw TeX, with no network dependency. Simple inline constructs (plain symbols, super/subscripts) and the matrix-family and `cases` environments are laid out natively; everything the native path does not draw — `\sqrt`, alignment environments, nested environments, and arbitrary LaTeX — is routed through MathJax. HTML export renders all math through MathJax as well.

## Delimiters and triggers

### Inline math (`$…$`)

**Status:** Supported

A math expression wrapped in single dollar signs renders within the surrounding text line, baselined to it.

```
The frequency is $f = \frac{2 \pi}{T}$ in this system.
```

The Inline Math command (⌃⌘M) wraps the selection in `$…$` and toggles off when invoked on already-wrapped text.

Delimiters require non-whitespace on their inner side (`$ x$` and `$x $` stay
literal, protecting currency like `the $5 and $10`). A span may straddle a
soft line break within one paragraph, but a delimiter hugging the break
itself (`a $\nx$ b`) stays literal: the cross-line recovery joins lines with
a space, which the inner-side whitespace rule rejects.

### Inline math enable/disable toggle

**Status:** Supported

A Preferences → Markdown setting ("Inline math ($...$)", key `hiMarkdownEnableInlineMath`) enables or disables inline `$…$` parsing, so that prose containing literal dollar amounts is not misread as math. It flows through `MarkdownSyntaxOptions.inlineMath`, gating both inline-math parsing and export.

### Block math (`$$…$$`)

**Status:** Supported

A LaTeX expression enclosed by `$$` markers renders as centered display math. The `$$` delimiters may sit on their own lines with the body in between, or appear inline. Bodies written across multiple source lines render correctly; their interior source lines are collapsed beneath the rendered result.

```
$$
\begin{align*}
y = y(x,t) &= A e^{i\theta} \\
&= A (\cos \theta + i \sin \theta)
\end{align*}
$$
```

Typing `$$` and pressing Return creates a new math block and enters its edit mode. Return inside non-empty TeX source inserts a literal newline. Return on an empty line before a closing `$$` exits after the block; if the block has no closing delimiter yet, the editor inserts `$$` using the document's current line ending and exits after it. The block is rendered when the caret leaves it. The Math Block command (⌘⌥M) inserts a `$$ … $$` scaffold or wraps the selected lines.

On Mac, typing a standalone closing `$$` in an open equation moves the caret to the next line. Escape also moves the caret to the next line from a closed equation. Both actions reuse the next line when it exists and preserve the document's line endings when adding one. Clicking the rendered equation returns keyboard focus to its source.

### Alternate LaTeX delimiters (`\(…\)`, `\[…\]`)

**Status:** Supported (opt-in)

`\(…\)` is recognized as inline math and `\[…\]` as display math, in addition to
`$`/`$$`, gated behind the Settings → Markdown toggle "LaTeX math delimiters"
(off by default). This improves compatibility with content pasted from chat
assistants and learning platforms. It is opt-in because `\[…\]` also collides
with the common pattern of backslash-escaping a literal bracket (`\[draft\]`):
when the toggle is off, `\(`/`\[` keep their CommonMark escape meaning. The
opener must be followed by non-whitespace and the closer must match on the same
line, so a stray `\(` does not start an unbounded math run.

```
Inline: \(a^2 + b^2 = c^2\)

\[
\int_0^1 x^2 \, dx = \frac{1}{3}
\]
```

### Fenced `math` code block

**Status:** Supported

A fenced code block whose info string is `math` (the fenced-math convention) is exported as a display-math block rather than as source code.

`````
```math
E = mc^2
```
`````

The `math` info string is always treated as display math (there is no separate preference for it).

## TeX feature set

### TeX commands and custom macros

**Status:** Supported

Hi Markdown supports the TeX commands provided by the MathJax TeX input processor. Users may define custom commands inside a math block with `\def` or `\newcommand`.

```
$$
\def\bold#1{\mathbf{#1}}
\bold{this\ is\ now\ bold}
$$
```

### LaTeX environments

**Status:** Supported

Standard LaTeX math environments are supported inside block math, including `align`, `align*`, `array`, `gather`, `cases`, and the matrix family (`matrix`, `pmatrix`, `bmatrix`, `Bmatrix`, `vmatrix`, `Vmatrix`). Nested environments are supported via MathJax.

### Additional TeX packages

**Status:** Supported

The bundled MathJax build is compiled with the full package set (`AllPackages`),
so the common extension packages render without per-package configuration:
`cases`, `centernot`, `colortbl`, `empheq`, `gensymb`, `mathtools`, `textcomp`,
`upgreek`, `braket`, `enclose`, `bbox`, `cancel`, `color`, `unicode`, `verb`, and
the special characters `\AA` / `\aa` (Ångström), among others. A few rarely used
packages outside `AllPackages` (e.g. `xypic`, `bboldx`) are not bundled.

### Physics package

**Status:** Supported

The MathJax physics package is part of the bundled `AllPackages` build, so its
macros render without a preference: bra-ket notation (`\bra`, `\ket`, `\braket`),
derivatives (`\dv`, `\pdv`), operators, and matrix helpers. Because it loads
unconditionally there is no per-document opt-out of its command redefinitions
(`\div`, `\Re`, etc.).

## Chemistry

### Chemistry expressions (mhchem)

**Status:** Supported

The mhchem MathJax extension (part of the bundled `AllPackages` build) renders
chemistry expressions via `\ce{…}`, including the `\pu` unit macro and arrow
annotations such as `\ce{A ->[\Delta] B}`. Nested math inside `\ce` is supported.

```
$\ce{CH4 + 2 $\left( \ce{O2 + 79/21 N2} \right)$}$
```

## Equation numbering and cross references

### Cross references (`\label` / `\ref` / `\tag`)

**Status:** Supported

`\tag{…}` sets an explicit equation label that renders in place of the automatic
number. `\label{key}` on a display equation binds that equation's number;
`\ref{key}` then renders the bare number and `\eqref{key}` renders it
parenthesized, resolving across the whole document. Cross-document resolution
does not depend on the per-expression MathJax rendering (each math expression is
still rendered as an independent, per-LaTeX-string MathJax pass; see
`MathJaxSVGRenderer`): labels and numbers are computed in a separate
document-wide pass over the parsed math blocks (`MarkdownEquationLabels`), so a
`\ref` in one expression sees a `\label` defined in another. An unresolved
reference renders as its literal source.

```
$$
x+1\over\sqrt{1-x^2}\label{ref1}\tag{1}
$$

This is a reference: $\ref{ref1}$
```

### Automatic equation numbering

**Status:** Supported

Every display-math block (`$$…$$`) is numbered sequentially in document order and
shown as a right-aligned `(n)` beside the rendered equation. The count is
computed in one ordered pass over the parsed math blocks
(`MarkdownEquationLabels`), independent of the per-expression MathJax rendering,
so the numbers follow document order rather than render order. A block that
supplies its own number — a manual `\tag{…}`, or an auto-numbering environment
such as `align` / `equation` / `gather` (each adds its own tags) — shows no
overlay number, as does a block that opts out with `\nonumber` or a starred
environment (`align*`, `equation*`, …). Layout-only environments (`pmatrix`,
`cases`, `aligned`, `array`, …) do not self-number, so a display block built from
one still receives the overlay number.

## Display-line breaking

### `\displaylines{}` and `\\` line breaks

**Status:** Supported

`\\` breaks lines within the math environments (`align`, `array`, `cases`,
`gather`, the matrix family), and `\displaylines{…}` lays out multiple
centered lines of display math outside any environment. These render through the
bundled MathJax; there is no preference toggle.

```
\displaylines{x+y\\y+z}
```

## Editing aids

### Force refresh / Math Tools

**Status:** Planned

A Math Tools action that forces re-rendering of a math expression when a rendering issue occurs.

### Error messages beneath rendered math

**Status:** Planned

When an expression fails to render, the error message is displayed beneath the rendered math rather than replacing it.

### Inline-math caret and input behavior

**Status:** Supported

Smart-punctuation substitution and emphasis auto-pairing are suppressed while
the caret is inside math, so a typed `'`/`"`/`--`/`*` stays literal rather than
becoming a curly quote, en dash, or an unwanted `**`. A left/right arrow press
steps cleanly past a concealed inline-math glyph in one move — landing before or
after the whole `$…$` span rather than stalling just inside it — the same way the
caret steps over other concealed inline markup.

### Bold and italic in math

**Status:** Supported

Inside math, the bold (⌘B), italic (⌘I), underline (⌘U), and strikethrough
commands wrap the selection in `\mathbf{…}`, `\mathit{…}`, `\underline{…}`, and
`\cancel{…}` (from the bundled `cancel` package) rather than the Markdown
`**`/`*`/`<u>`/`~~` markup, which is not valid LaTeX. Re-running the command on an
already-wrapped selection removes the wrapper. Outside math the commands keep
their Markdown behavior.

## Copy and export representations

### Copy as MathML

**Status:** Planned

A math-block context-menu action that copies the expression as MathML, pasteable into word processors via "Keep Text Only".

### Copy as Word equation

**Status:** Planned

A math-block context-menu action that copies the equation in a format pasteable into Microsoft Word as a native equation.

### Copy as Image

**Status:** Planned

A context-menu action that copies a math expression as a raster image.

### Save Resource As

**Status:** Planned

A "Save Resource As…" context-menu action that saves a rendered math expression to a separate file as SVG, PNG, or JPEG.

### HTML export

**Status:** Supported

Exported HTML renders all math — inline, block, and `math` fenced blocks — with light/dark CSS. The self-contained HTML writer pre-renders math to inline SVG through the bundled offline `MathJaxSVGRenderer` and removes the MathJax CDN loader when every expression was inlined. If an expression fails to pre-render, its original MathJax markup remains and the CDN loader stays in `<head>` as an online fallback for that exported file.

**PDF and PNG export render math offline when pre-rendering succeeds.** Both rasterize the export HTML through an off-screen WebKit view. Before loading the HTML into WebKit, the exporter pre-renders every math span and block to an inline `<svg>` through the offline `MathJaxSVGRenderer` (the JavaScriptCore path the editor already uses) and substitutes those SVGs into the HTML — so normal math-bearing PDF/PNG snapshots capture rendered math without depending on the CDN MathJax script. The CDN script in `<head>` remains as a fallback for any expression that fails to pre-render, and the exporter additionally waits a short bounded time on `window.__mathReady` so any remaining CDN math has a chance to typeset before the snapshot.

## Limitations

- MathJax supports only a subset of LaTeX commands; expressions relying on unsupported commands will not render.
- Export targets differ: self-contained HTML/PDF/PNG pre-render math to inline SVG where possible and keep the CDN loader only as a fallback; RTF/Word capture the editor's rendered attributed string, with math as embedded images.

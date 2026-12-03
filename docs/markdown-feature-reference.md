# Markdown Feature Reference

This document lists the Markdown constructs Hi Markdown understands. It doubles
as a manual-QA showcase: open it in the editor and every section should render
as described while the underlying `.md` source stays byte-for-byte intact
(Hi Markdown never rewrites your source — it only changes how it is displayed).

Anything not listed here is rendered as plain text rather than being silently
altered.

## Block elements

### Headings

ATX (`# … ######`) and setext (`===` / `---` underlines) headings, levels 1–6.

### Paragraphs and line breaks

Blank-line-separated paragraphs. A trailing backslash or two trailing spaces is
a hard line break. Shift-Return and Format > Insert > Hard Line Break insert
the two-space Markdown form while preserving the document's current line ending.

### Blockquotes and alerts

`> quoted text`. A blockquote whose first line is `> [!NOTE]`, `> [!TIP]`,
`> [!IMPORTANT]`, `> [!WARNING]`, or `> [!CAUTION]` renders as a colored alert
callout.

### Lists

Unordered (`-`, `*`, `+`), ordered (`1.`, `1)`), and task lists (`- [ ]`,
`- [x]`). Lists nest to any depth; bullets are styled by depth and items indent
progressively. Return continues the list at the current depth; Return on an
empty item outdents one level and exits at the top.

On HTML export, lists follow CommonMark loose/tight semantics per list element:
a list whose items are separated by blank lines, or any of whose items carries
an indented continuation paragraph, wraps each item's text in `<p>`; a list
with no internal blanks stays tight (bare `<li>`). An outer list can be loose
while a nested sublist stays tight, and vice versa.

### Definition lists

Pandoc-style definition lists use a term line followed by one or more `: `
description lines. The term is styled as a label and descriptions are indented
under it. A description can span multiple lines: an indented continuation line
soft-breaks into the same description, and a blank-separated indented paragraph
becomes a second paragraph inside that same `<dd>` on HTML export. Return on a
non-empty description continues with another `: ` description line; Return on
an empty description removes the marker and exits the list.

### Code blocks

Fenced (```` ``` ````) with language-aware syntax highlighting for Swift,
Python, JavaScript/TypeScript, Go, C/C++, Java, Kotlin, C#, PHP, Rust, SQL,
Ruby, YAML, TOML, JSON, Bash, Markdown, HTML, and CSS; common aliases (`py3`,
`node`/`mjs`/`cjs`, `json5`/`jsonc`, `ksh`/`console`, `htm`/`xhtml`, `kt`/`kts`,
`cs`/`c#`, `rb`/`gemfile`/`rake`, …) resolve to their canonical highlighter
case-insensitively. Indented (four-space) code blocks are also recognized. Code
content is never reinterpreted as Markdown. The Appearance settings can draw presentation-only line numbers in
code block gutters and can wrap long code lines; neither option changes the
Markdown source. The same presentation-only code block controls are also
available from the View > Code Blocks menu for quick per-writing-session
adjustments.

### Tables

Markdown pipe tables with a separator row. Column alignment follows the separator
colons (`:---` left, `:---:` center, `---:` right). A delimiter row at the very
start (with no header row above it) renders the data rows without a header band.
A table with an explicit header keeps that row editable when its cells are empty. Edit with
Tab/Shift+Tab cell navigation, Cmd+Return for a new row, the Table menu, or a
right-click context menu: insert / delete row and column, set the cursor
column's alignment (left, center, right, or clear), Format Table to align
source-pipe widths (alignment markers preserved, idempotent on already-aligned
tables), and Sort Column Ascending / Descending (numeric when every cell in the
column parses as a number; otherwise case-insensitive lexicographic).

### Thematic breaks

`---`, `***`, or `___` on their own line render as a horizontal rule.

On Mac, Backspace or Forward Delete from the edge of neighboring text selects
a rendered rule, table, or table of contents. Press Delete again to remove the
selected block. This also works with Option-Delete.

### Math blocks

`$$ … $$` (delimiters on their own lines or inline). Bodies composed of
symbols, super/subscripts, stacked `\frac`, and matrix-family environments
(`matrix`, `pmatrix`, `bmatrix`, `Bmatrix`, `vmatrix`, `Vmatrix`, `cases`) are
laid out natively as grids with scaled delimiters. Everything else the native
path does not draw — `\sqrt`, alignment environments (`align`, `array`,
`gather`), nested environments, and arbitrary LaTeX — is rendered by a bundled
MathJax build (run in JavaScriptCore, no network), so the editor shows full
LaTeX rather than source. Bodies written across multiple source lines render
too; their interior lines are collapsed beneath the rendered image. Inline `$…$`
math renders symbols and super/subscripts with Unicode (crisp and
baseline-aligned), and routes stacked or radical constructs (`\frac`, `\sqrt`,
`\binom`, inline environments) through the same MathJax renderer, baselined to
the surrounding text. Optional LaTeX-style delimiters `\(…\)` (inline) and
`\[…\]` (display) are also recognized when enabled under Settings → Markdown
(off by default because `\[…\]` collides with the common pattern of escaping a
literal bracket). Chemistry expressions via `\ce{…}` (mhchem) and physics
macros (`\bra`, `\ket`, `\dv`, …) render too — they're part of the bundled
`AllPackages` build. HTML export renders all math through MathJax; PDF and PNG
export pre-render every math expression to inline SVG via the bundled offline
renderer (no CDN dependency or async-timing race). A fenced code block tagged
`math` (the fenced-math convention) is exported as a display-math block
rather than source code.

While editing a multi-line `$$` block, Return inside non-empty TeX source
inserts a literal newline. Return on an empty line before an existing closing
`$$` exits after the block; Return on an empty line in an unclosed block inserts
the closing `$$` delimiter and exits. The edit preserves the document's current
line-ending style. On Mac, typing the closing `$$` on its own line also exits
to the following line. Escape exits a closed equation, and clicking a rendered
equation focuses its source for editing.

HTML entity references in prose — named (`&copy;`), decimal (`&#8212;`), and
hex (`&#x2014;`) — are preserved on HTML export so the browser renders the
character; inside code spans and code blocks they stay literal.

### Front matter and metadata

YAML (`---`) and TOML (`+++`) front matter, HTML comments, reference link/image
definitions, and the `[toc]` directive all render as de-emphasized metadata.

### Raw HTML blocks

A line opening with an allow-listed block-level tag — `<details>`, `<div>`,
`<table>`, `<section>`, `<figure>`, list/table elements, and similar structural,
semantic, and media tags — starts a raw HTML block that runs to the next blank
line. Such blocks are shown as source in the editor and emitted verbatim on HTML
export, so constructs like collapsible `<details>` render in the browser.
Executable or interactive elements (`<script>`, `<style>`, `<iframe>`, `<form>`,
…) are not allow-listed and stay escaped as ordinary text.

## Inline elements

| Syntax | Renders as |
| ------ | ---------- |
| `**bold**`, `__bold__` | strong |
| `*italic*`, `_italic_` | emphasis |
| `***both***` | strong emphasis |
| `~~strike~~` | strikethrough |
| `` `code` `` | inline code |
| `==highlight==` | highlighted text |
| `$x^2$`, `$\alpha \leq \sum$` | inline math (Unicode symbols + super/subscripts) |
| `$\frac{a}{b}$`, `$\sqrt{x}$` | inline math (rich constructs via MathJax, baselined) |
| `H~2~O`, `x^2^` | subscript / superscript |
| `<u>text</u>` | underline |
| `<kbd>`, `<mark>`, `<sub>`, `<sup>`, `<ins>`, `<samp>` | paired inline HTML tags (allow-listed); styled in the editor and passed through verbatim on HTML export |
| `<ruby>漢<rt>かん</rt></ruby>` | ruby annotation; the reading (furigana) renders centered above the base text, and HTML export emits the same element |
| `[text](url "title")` | link (title as tooltip) |
| `![alt](src "title")` | image preview |
| `[text][id]` + `[id]: url "title"` | reference link/image |
| `<https://example.com>`, bare `https://…`, `www.…` | autolink (`www.` links to `http://…`) |
| `<a@b.com>`, bare `a@b.com` | email autolink (`mailto:`) |
| `[^1]` + `[^1]: note` | footnote (definition on hover; Format > Insert > Footnote inserts the next numeric reference and appends its definition) |
| `[[Page]]`, `[[Page\|Label]]` | wikilink (⌘-click opens `Page.md` beside the document; inside an open workspace folder a missing target is created) |
| `#tag`, `#parent/child` | hashtag |
| `:smile:` | emoji |
| `\*` and other `\`-escapes | literal punctuation |

### Editor commands

Selection-aware wrap commands cover the inline constructs above and toggle off
when invoked on already-wrapped text: bold, italic, strikethrough, Highlight
(`==…==`, ⇧⌘H), inline code, Inline Math (`$…$`, ⌃⌘M), link (`[…](…)`, ⌘K),
Wikilink (`[[…]]`), and Toggle Comment (`<!-- … -->`, ⌘⌥/) for hiding draft
passages without deleting them. Block-level insertions wrap selected lines
or insert empty scaffolds at the caret: Code Block, Math Block (`$$ … $$`,
⌘⌥M), Blockquote, Thematic Break, Footnote (with auto-incrementing numeric
label), and Image. Sort Lines Ascending / Descending reorders the lines a
selection touches with a case-insensitive localised compare. Previous /
Next Heading (⌃⌘↑ / ⌃⌘↓) jump the caret between heading boundaries.

### Smart paste

Pasting from a web page converts the pasteboard's HTML payload into Markdown
instead of dropping to flat plain text: headings, emphasis families, inline and
fenced code (with language class), links and images with titles, ordered and
unordered nested lists, blockquotes, thematic breaks, pipe tables with
alignment, definition lists, sup/sub shorthand, allow-listed inline HTML tags
(`<kbd>`, `<u>`, `<ins>`, `<samp>`), and figure / details block separation.
Inline punctuation and leading block markers in text content are
backslash-escaped so the result re-parses as a paragraph rather than turning a
pasted "1." into a list item or a leading `#` into a heading. The plain-text
flavor is used when the pasteboard carries no HTML.

Inline spans are matched as non-overlapping top-level runs, then a second pass
recovers the common nested cases in the editor too: emphasis inside strong (and
the reverse) merges both font traits, and a link inside emphasis/strong keeps
its link color and underline. Only rare overlaps (an image or hashtag inside
emphasis) stay flat. HTML export resolves nesting where the inner and outer
markers differ — `**a _b_ c**`,
`[**bold**](url)`, `**with `code`**`, `==mark **b**==` — and also handles
same-asterisk nesting via a delimiter-run pairer: `*a **b** c*`,
`**a **b** c**`, `*outer *inner* end*`, `**text *more* text**` all produce
nested output. Asymmetric mixed-marker cases where the closing run covers
both delimiters (`**x *y***`, `*x **y***`) also nest correctly. Underscore
intraword and same-underscore nesting follow the existing regex
(CommonMark's intraword restriction on `_`).

## Export

The document can be exported natively to HTML, PDF, RTF, Word (`.docx`), and
PNG, and printed (File menu) — all preserving the rendered structure above.
Print and PDF render from the same export HTML pinned to a light appearance. A
fenced code block tagged `mermaid` renders inline in the editor via an
off-screen WebView, showing its source while the caret is inside it or before
the first render completes. Headings carry `id` slug anchors
(deduplicated), and a `[toc]` directive expands to a nested navigation list
linking to them. Exported HTML carries an inline stylesheet with light/dark
support: alert callouts gain a tinted background and a colored type label
("Note", "Tip", …), and definition lists style their terms and descriptions.
Self-contained HTML export pre-renders math and Mermaid diagrams to inline SVG
through the bundled offline renderers and drops the CDN loaders when nothing is
left for them to handle. If a math expression or diagram cannot be pre-rendered,
the corresponding CDN loader remains as an online fallback for that exported
file. PDF and PNG use the same pre-rendered HTML before snapshotting.

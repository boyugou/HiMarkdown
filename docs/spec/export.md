# Export and Import

This document specifies how Hi Markdown converts documents to other formats
(export) and brings external rich-text formats into the editor (import). Export
is reached from the menu bar via `File` → `Export`, and configured in the
`Export` section of preferences. Each feature below carries a **Status:** line —
`Supported`, `Partial`, or `Planned` — describing the current target state.
Hi Markdown exports HTML, PDF, RTF, Word (.docx), and PNG natively (no external
tools). Every other
format is produced by an external document-conversion engine (the Pandoc CLI),
which is an optional third-party dependency: the app must work without it, must
not bundle it, and the build must remain App-Store-safe. Formats requiring it
are unavailable until the user installs the engine and points the app at it.

On Mac, Export and Print act on the open document from anywhere in its
window, including the Outline filter. Both capture the current text, an
in-progress table cell edit, and the document's image location before
opening the dialog.

## Format summary

The native exporters (HTML, PDF, RTF, Word, PNG) render from Hi Markdown's own pipeline.
All others require the external conversion engine and are gated behind its
presence.

| Format | Engine | Status |
| ------ | ------ | ------ |
| HTML | Native | Supported |
| PDF (via WebKit) | Native | Supported |
| RTF | Native | Supported |
| Word (.docx) | Native (Office Open XML) | Supported |
| HTML (without styles) | Native | Supported |
| Image (PNG) | Native | Supported |
| OpenOffice (.odt) | External engine | Planned |
| EPUB | Native (generation) | Partial |
| PDF (LaTeX) | External engine + LaTeX | Planned |
| LaTeX | External engine | Planned |
| MediaWiki | External engine | Planned |
| reStructuredText | External engine | Planned |
| Textile | External engine | Planned |
| OPML | External engine | Planned |
| Presentation (RevealJS) | External engine | Planned |
| Markdown (other spec) | External engine | Planned |
| Arbitrary engine format / Pandoc AST | External engine | Planned |
| Custom command | Shell command | Planned |

Import:

| Format | Engine | Status |
| ------ | ------ | ------ |
| RTF | External engine | Planned |
| TextBundle | External engine | Planned |
| TextPack | External engine | Planned |

## External engine dependency

**Status: Planned**

For any format beyond native HTML, PDF, RTF, Word, and PNG, Hi Markdown relies
on an external document-conversion engine (the Pandoc CLI). The app must remain
fully functional without it; the engine is never bundled, keeping the build
App-Store-safe. The user installs the engine separately and restarts the app to
enable the dependent formats. The app must attempt to auto-detect the engine on
`PATH`; when auto-detection fails, the user must be able to set the engine path
manually in `Export` → `General`. When the engine is missing or undetected, the
app must surface guidance to install it, restart, and set the path. On an engine
export error, the export error dialog must show the executed command and the
error message so the user can reproduce it in a terminal. Engine exports that
invoke a LaTeX PDF engine or external binaries such as `node` additionally
require those tools to be installed and on `PATH` (or their full paths
specified).

Because the engine is an external binary the app launches as a subprocess, the
engine-dependent formats can function only in a non-sandboxed (Developer ID)
distribution. The sandboxed Mac App Store build cannot execute an arbitrary
external binary, so it ships with the native exporters only; the engine-backed
formats are therefore exclusive to a direct-download build. This is why every
high-demand format (HTML, PDF, RTF, Word, PNG — and EPUB generation) is native:
they must work in the App Store build, where Pandoc is unavailable.

## Export entry points and workflow

### Export menu

**Status: Partial**

Export is accessible from `File` → `Export`. The native targets (HTML, PDF, RTF, Word, PNG)
are Supported. The full menu of additional targets is Planned and appears only
when the external engine is available.

### Export with previous settings

**Status: Planned**

`File` → `Export` → `Export with Previous` re-runs the most recent export using
its settings. `Export and Overwrite with Previous` updates a previously exported
file with newer content without showing save dialogs. Previous settings apply
only to exports executed in the current window and document.

### Default export folder

**Status: Planned**

`Export` → `General` → `Default Folder for Exported File` sets where exports are
written, with options `auto`, `same folder as the current file`, and
`custom location`. The user can override the destination per export through the
save dialog.

### After-export action

**Status: Planned**

By default, a successful export shows a notification and a failure shows an error
dialog. Two additional actions must be offered: `Open exported file location`
(reveal the file in the file manager) and `Open exported file` (open it
automatically). A per-command after-export setting overrides the general
setting.

### Configurable export menu items

**Status: Planned**

The `Export` tab of preferences lets the user customize export menu items. The
built-in items (PDF, HTML, HTML without Styles, Image) are not modifiable. Other
items can be reordered (up/down buttons), renamed (`Edit`), removed (delete `-`
button), and added (add `+` button: choose a template, set a name, configure
details). Custom export items support assignable keyboard shortcuts.

### Per-document configuration via YAML front matter

**Status: Planned**

Export configurations may be defined in YAML front matter. For native formats
(PDF/HTML), the preference `Read and overwrite export settings from YAML front
matter` must be explicitly enabled before YAML settings override global export
settings (a security gate). Front matter can also unset or override a configured
value (for example `author: ''`).

## HTML export (native)

**Status: Supported**

HTML export renders the document's structure to an HTML file via
Hi Markdown's own pipeline, configured under `Export` → `HTML`. The markup and
stylesheet are emitted inline (no external CSS). Math and diagrams are
pre-rendered offline to inline `<svg>` — math through the in-app
JavaScriptCore MathJax bundle, `mermaid` fenced blocks through the offscreen
WebKit renderer — and once every expression and diagram has inlined, the
otherwise-dead CDN loader scripts are dropped, so the exported file is fully
self-contained and renders without network access. An expression or diagram
that fails to pre-render keeps its CDN-script fallback for online rendering.
Headings carry deduplicated
`id` slug anchors, and a `[toc]` directive expands to a nested
navigation list linking to them. The
exported stylesheet is inline with light/dark support: alert callouts
gain a tinted background and a colored type label, and definition lists style
their terms and descriptions. The check boxes of tasks are drawn by the stylesheet,
because browsers show a box that cannot be clicked in a faint gray. Lists follow CommonMark loose/tight semantics per
list element. HTML entity references are preserved; allow-listed raw HTML blocks
and inline tags pass through verbatim.

### HTML outline

**Status: Planned**

An optional outline in exported HTML, enabled under `Export` → `HTML`. The
outline style (collapsible or flat) follows the current View settings; CSS
themes may affect its behavior.

### HTML custom head/body content

**Status: Planned**

The user can inject custom content into `<head>` and `<body>` of exported HTML
via preferences. Content that cannot be placed in `<head>` is prepended to
`<body>` instead. Per-document overrides use the YAML keys `append-head` and
`append-body` (replace global content) and `append-head-extra` and
`append-body-extra` (add extra content); these require the YAML export
preference enabled.

### Document language

**Status: Supported**

Exported HTML and EPUB files declare the language of the document, so a reader
can choose suitable fonts, hyphenation, and voices. A `lang` or `language` value
in the front matter sets it. Otherwise it is recognized from the prose, leaving
out code, formulas, and addresses. When the text is too short or too mixed to
tell, HTML omits the attribute and EPUB records the language as undetermined.

### HTML meta variable substitution

**Status: Planned**

In exported HTML, variables such as `${title}` and `${author}` are replaced with
the corresponding YAML front-matter values inside `<title>` and `<meta>` tags.
JavaScript appended to `<body>` can read these meta tags and modify the exported
content.

```html
<meta charset="UTF-8">
<meta name="author" content="${author}">
<meta name="description" content="${description}">
```

### Custom export CSS

**Status: Supported**

Settings → Themes → "Custom Export CSS" holds user-authored CSS that is appended
after the default stylesheet of every HTML-based export — HTML, PDF, PNG, and
Print — so its rules override or extend the defaults. This is the full-freedom
theming path for exported/printed output (that pipeline is WebKit); it does not
affect the native live editor, which themes through the color-token palette
(see the Files/Workspace spec). The CSS can be written by hand or generated by
any tool. Exported fenced code blocks are syntax-highlighted: tokens are
wrapped in `<span class="hl-keyword">`, `hl-string`, `hl-number`, `hl-comment`,
`hl-type`, and `hl-attribute`, styled by the export stylesheet (light/dark) and
overridable via Custom Export CSS — so exported code highlighting is themeable
like the editor's.

### HTML export theme

**Status: Partial**

Custom export CSS (above) lets the user fully restyle exported HTML. A
higher-level picker that applies a *named* separate theme to HTML export
(distinct from the editor theme) is **Planned**.

### Readable anchor links

**Status: Planned**

Exported HTML produces readable anchor links, and non-existent anchor links are
preserved in the output rather than dropped.

### HTML (without styles) export

**Status: Supported**

`Export` → `HTML (without styles)` writes the semantic HTML body inside a bare
document with no theme stylesheet, so the receiving site or CMS applies its own
CSS. Math and diagrams still inline as self-contained `<svg>` (they carry their
own styling), so the output renders standalone despite carrying no theme styles.
Custom head/body content injection from preferences remains **Planned**.

## PDF export (native)

**Status: Supported**

PDF is rendered from the HTML output via WebKit, with `File` → `Export` →
`Export as PDF…` on the Mac and `Share` on iPhone and iPad. Because pagination
happens here, the stylesheet's `@media print` rules apply: content uses the full
width of the text area (not the centered on-screen column), colors are forced
paper-light (so a dark-mode session doesn't print a dark background), and code
blocks, blockquotes, images, math, and diagrams avoid splitting across page
boundaries. WebKit ignores the rule that keeps a heading with the text below it, so
the exporter reserves the room for that text itself. The line above the footnotes
stays with the first note in the same way. The same rules apply to Print.
PNG export renders a single screen-media image and is unaffected.

Both apps make the file in the same three steps (`PDFComposer`):

1. WebKit prints the page with every link, heading, and link target, and the first
   and last row of every table, in a color of its own and everything else invisible.
   Colors do not change the layout, so the boxes read back from that print
   (`PDFPaintedBoxes`) are the exact places in the real one, with one box for each
   line of a link that wraps.
2. A table that does not end on the page it begins on is divided between its rows
   into tables that each begin with the header row, and the places are measured
   again. Tables with merged cells or more than one header row are left to WebKit.
3. WebKit prints the page without the colors, and `PDFFinisher` copies those pages
   into the final file and adds links, bookmarks, page numbers, and metadata.

The text of the file can be selected and searched. One limit comes from the system's
PDF writer: it stores some Chinese characters, such as 方 and 一, with the code points
of the radicals that look the same, so a search for a word with one of them finds
nothing.

If the measurement fails, the document is exported without links and bookmarks.

### PDF page setup

**Status: Supported**

Four choices describe the pages (`PDFPageSetup`). The Mac shows them in the save panel
of `Export as PDF…`, and iPhone and iPad under `PDF` in the settings. Each app
remembers the last choice.

| Choice | Values | Default |
| --- | --- | --- |
| Paper size | A4, US Letter, A5, US Legal | US Letter in the regions that use it (among them the United States, Canada, and Mexico), A4 elsewhere |
| Margins | Narrow (0.5 in), Normal (0.75 in), Wide (1.25 in), the same on all four sides | Normal |
| Page numbers | On, off | On; a document of one page has no number |
| Start each Heading 1 on a new page | On, off | Off |

The margins replace an `@page` margin in Custom CSS. Print uses the paper of the
system's print panel instead of these choices. Custom paper dimensions are not
available.

### PDF links and bookmarks

**Status: Supported**

Web and mail links and links to a place in the document (`[text](#heading)`,
footnotes) work in the file, on every line that a link covers. Links to other local
files are left out, because the file does not know where it will be opened. Every
heading outside quotes and tables is a bookmark with its level, so that Preview and
other readers show a table of contents.

### PDF export theme

**Status: Planned**

An alternative theme may be chosen for PDF export. For minor customizations, the
user should add rules within `@media print { /* styles */ }` in Custom CSS
rather than creating a new theme.

### PDF dark theme and page background

**Status: Planned**

PDF export may use a dark theme and paint the page background by default.

### PDF page breaks

**Status: Supported**

`Start each Heading 1 on a new page` begins a page at every level 1 heading outside
quotes and lists, except where that would leave an empty page. A page break at any
other place is written as

```html
<div style="page-break-after:always"></div>
```

`page-break-before`, `break-before`, and `break-after` work too. A request for a page
break is the only part of a `style` attribute that survives sanitization, in all
HTML-based exports and in Print.

### PDF page numbers

**Status: Supported**

From two pages on, the number of the page stands centered in the bottom margin.

### PDF header and footer

**Status: Planned**

Custom headers and footers support the variables `${title}`, `${author}`,
`${pageNo}`, and `${pageCount}`. Per-document headers/footers are set in YAML
front matter (requires the YAML export preference). Sufficient margin must be
ensured when adding headers/footers, and custom margin settings apply to
header/footer positioning.

```yaml
---
header:
footer: Written in Hi Markdown
---
```

### PDF metadata

**Status: Supported**

The title, author, subject, and keywords of the file come from the YAML front matter.
Without a `title`, the title is the name of the document. When `keywords` is absent,
`tags` is used instead. A list may be written as `[a, b]` or with one `- item` per
line. The creator is always Hi Markdown.

```yaml
---
title: Export Example
author: Hi Markdown
subject: Tutorial
keywords: [Documents, Tutorial, Export]
---
```

### PDF custom content / cover page

**Status: Planned**

Because PDF renders from HTML output, HTML content (including scripts) can be
added via `Export` → `PDF` → `Append Extra Content`, inserted into the rendered
`<body>`. This supports patterns such as a generated cover page.

```html
<meta name="title" content="${title}">
<div id='_export_cover' style="height:100vh;">
  <div id='_export_title' style="margin-top: 25%;text-align: center;font-size: 3rem;">
  </div>
</div>
<script>
var $cover = document.querySelector("#_export_cover");
var title = document.querySelector("meta[name='title']").getAttribute("content");
if(!title || title == "${title}") {
  $cover.remove();
} else {
  document.body.insertBefore($cover, document.body.childNodes[0])
  $cover.querySelector("#_export_title").textContent = title;
}
</script>
```

### PDF local font embedding

**Status: Planned**

PDF export embeds local fonts instead of fetching remote fonts.

### PDF export quality and fit-to-page

**Status: Planned**

Enhanced PDF export quality, and zoom of oversized `mermaid` diagrams, math, and
tables to fit the page.

### PDF (LaTeX) export

**Status: Planned**

A `PDF (LaTeX)` export option is added via `Export` preferences → `Add` → select
template. It uses the external engine plus an installed LaTeX PDF engine
(selectable: `pdflatex`, `lualatex`, `xelatex`, `latexmk`, `tectonic`,
`wkhtmltopdf`, `weasyprint`, `prince`, `context`, `pdfroff`), which must be on
`PATH` or have its full path specified. A template may be specified in
preferences. Metadata and extra LaTeX options are added via YAML front matter,
and an `Extra Arguments` field appends additional command-line arguments.

```yaml
---
header-includes: |
    \usepackage{fancyhdr}
    \pagestyle{fancy}
    \fancyhead[CO,CE]{This is fancy}
    \fancyfoot[CO,CE]{So is this}
    \fancyfoot[LE,RO]{\thepage}
---
```

## Print (native)

**Status: Supported**

`File` → `Print…` prints the rendered document, not the live editor surface. The
document is rendered to the same export HTML the PDF exporter uses and printed
through WebKit's print operation, so the printout is the clean, paginated
preview form (no concealed markup or attachment glyphs). Colors are pinned to
the light appearance, giving dark-on-light output on paper regardless of the
app's current theme. The paper comes from the system's print panel. The
[PDF page setup](#pdf-page-setup) does not apply, and a printout has no page numbers,
because WebKit gives the pages to the printer itself. Page breaks in the document do
apply.

## Image export (native, PNG)

**Status: Supported**

`Export` → `Image (.png)…` writes a single PNG of the whole rendered document,
intended for sharing. The document's export HTML is laid out in an off-screen
WebView at a fixed width (800pt) pinned to the light appearance, then captured
full-height — so the image is the clean preview form with dark-on-light content
regardless of the app's theme, and the capture is independent of editor zoom.

### Configurable image width, font size, and quality levels

**Status: Planned**

Adjustable width and font size (or font following the theme size), and quality
levels: `Auto` (chosen by total image size), `Medium`, `High`, and `Best`
(device-dependent; uses original pixel dimensions on high-DPI/Retina screens).

### Image export theme

**Status: Planned**

A separate theme may be selected for exported images, defaulting to the current
theme.

## Word (.docx) export

**Status: Supported**

`Export` → `Word (.docx)…` produces a `.docx` (Office Open XML) natively — no
external engine required. A generator walks Hi Markdown's parsed block model and
emits the WordprocessingML package directly (zipped in-process), so structure
maps to real Word constructs rather than flattened text: heading styles,
bulleted/ordered/nested lists (`w:numPr`), task checkboxes, tables (`w:tbl` with
borders and per-column alignment), blockquotes, shaded monospace code, and
hyperlinks (routed through the same URL sanitizer as HTML export). Local images
are embedded inline; block and inline math and Mermaid degrade to labeled code
carrying the LaTeX/diagram source, and footnote definitions collect into a
trailing section. Colors are flattened to their light-mode values so the file
opens dark-on-light in Word/Pages regardless of the app's appearance.

## OpenOffice (.odt) export (external engine)

**Status: Planned**

`Export` → `OpenOffice` produces a `.odt` via the external engine, configured in
its preferences.

## RTF export (native) and import

**Status: Supported** (export)

`Export` → `RTF` writes Rich Text Format natively, configured under
`Export` → `RTF`. Like the Word exporter, it walks the parsed block model:
headings, real `\trowd` tables (borders, bold header, per-column alignment),
bulleted/ordered lists, task checkboxes, blockquotes, monospace code, and
hyperlink fields. Non-ASCII text (CJK, emoji) is emitted as `\uN?` escapes, so
the output is portable 7-bit RTF that re-reads losslessly.

### RTF import

**Status: Planned**

RTF files can be imported into the editor via the external conversion engine.

## EPUB export (native)

**Status: Partial**

A native EPUB generator produces a valid EPUB 3 package in-process, with no
external engine: it reuses the semantic HTML body, normalizes it to well-formed
XHTML, and assembles the `mimetype` (stored first), `META-INF/container.xml`,
`OEBPS/content.opf` (Dublin Core metadata, manifest, spine), `OEBPS/nav.xhtml`,
and content document, with the table of contents built from the document's
heading blocks. The generator lives in the shared `MarkdownExport` package
(Foundation-only) and is user-reachable on both platforms: macOS via the
`Export as EPUB…` command (save dialog), and iOS via the editor's `Export` →
`Share as EPUB`, both localized. The document's local images (PNG, JPEG, GIF,
WebP — the EPUB 3 core raster types, resolved against the document folder and a
front-matter `root-url`) are bundled into the package under `OEBPS/images/`,
listed in the manifest, and their references rewritten to package paths;
remote, `data:`, unresolvable, and non-core-raster references are left
untouched.

Math is pre-rendered to inline SVG via the shared
`MarkdownExportMathPreRenderer` (the offline JavaScriptCore MathJax path) before
the body is packaged, so equations render in a reader, which runs no CDN script;
a failed render falls back to the source markup. Mermaid diagrams are bundled as
PNG images when the caller supplies a rendered bitmap (`epubData`'s
`mermaidImageProvider`): each `<pre class="mermaid">` becomes an `<img>` pointing
at a packaged `OEBPS/images/diagram-N.png`, and a diagram with no available image
stays as its source block. iOS supplies its (size-independent) cached bitmap, so
diagrams the editor has rendered export correctly; the macOS path still passes
no provider because its bitmap cache is keyed by point size (so an export-time
lookup misses) — wiring macOS to the async SVG renderer it uses for HTML/PDF is
the remaining **Planned** piece. The richer options below remain **Planned**.

A cover image is defined via `cover-image: ${path}` in the leading YAML/TOML
front matter — a relative path resolves against the current Markdown file's
folder (and a `root-url`-rooted path below the root), an absolute path is used
as-is. The image (a core raster type) is bundled at `OEBPS/images/cover.<ext>`,
flagged `properties="cover-image"` in the manifest, and given a legacy
`<meta name="cover">` so older readers also show it as the book cover.

`Export` → `Epub` (Planned UI) will additionally let the user set custom CSS and
a `Chapter Level in Outline` option specifying which heading levels appear in
the table of contents (default 3, i.e. levels 1–3). Richer EPUB metadata from
front matter remains **Planned**.

```yaml
---
title: My Book
subtitle: An investigation of metadata
creator: Hi Markdown
identifier: doi:10.234234.234/33
publisher: Hi Markdown Press
rights: © 2007 Hi Markdown, CC BY-NC
ibooks:
  version: 1.3.4
---
```

## LaTeX export (external engine)

**Status: Planned**

`Export` → LaTeX produces a LaTeX file via the external engine. Metadata and
extra options are added via YAML front matter as with PDF (LaTeX). Extra header
content is added via `header-includes`, `latex_header`, or `latex_header_extra`.
Highlighted (marked) text is converted on LaTeX export.

```yaml
---
latex_header: |
    \usepackage[utf8]{inputenc}
    \usepackage[italian]{babel}
    \author{The Author}
    \date{2016}
    \title{The Title}
    \editor{The Editor}
classoption:
- twocolumn
- landscape
---
```

## Wiki and lightweight-markup export (external engine)

**Status: Planned**

`Export` → `Media Wiki` produces MediaWiki markup; other wiki formats are
reachable via the engine. `Export` → `reStructuredText` produces RST, `Export` →
`Textile` produces Textile, and `Export` → `OPML` produces OPML — all via the
external engine.

## Presentation (RevealJS) export (external engine)

**Status: Planned**

RevealJS presentations are produced via engine-based exports. Custom HTML
templates and slide export are also reachable through engine-based export
commands.

## Markdown (other spec) and arbitrary engine formats (external engine)

**Status: Planned**

A `Markdown (Other Spec)` template adds new Markdown export targets with options
for line wrap, line width, indent, and Unicode handling. Custom engine exports
can target any format the engine supports: the target format may be left blank
(inferred from filename) or specified explicitly; preferred file extensions may
be set (whitespace-separated, e.g. `.latex .tex`, or left empty). Raw-type
workarounds map syntax unsupported by a target (for example `[toc]` becomes
`__TOC__` for MediaWiki or `\tableofcontents` for LaTeX). Additional command-line
arguments may be appended. Selecting `native` as the target retrieves the engine
AST file; the document is converted to the engine AST before export for parsing
consistency.

## Custom command export

**Status: Planned**

Export options can be driven by a shell command. The command field supports
`${variable}` substitution from YAML front matter and executes in the folder
containing the current file (e.g.
`git add "${currentPath}" && git commit -m "save" && git push`). The user
controls whether a save-file dialog, a folder-selection dialog, or no output-path
dialog is shown; when `Select file path to save` is chosen, allowed target file
extensions may be specified. A `Show Command Output after Export` option displays
output in a dialog after export; errors always display regardless of the setting.
Commands relying on external binaries (such as `node`) require them on `PATH` or
their full path specified.

## Engine extra arguments

**Status: Planned**

An `Extra Arguments` field accepts any engine command-line argument, with
`${value}` variables replaced from YAML front matter.

## Export variables

**Status: Planned**

`${variable}` substitution is supported in custom headers, footers, and export
commands, and configured values may be unset or overridden via YAML front matter
(for example `author: ''`).

| Variable | Value |
| -------- | ----- |
| `${outputPath}` | Full path of the exported file |
| `${outputFileName}` | Filename without extension |
| `${outputFileFullName}` | Filename with extension |
| `${outputFolder}` | Parent folder path of the exported file |
| `${outputFolderName}` | Parent folder name of the exported file |
| `${currentPath}` | Path of the currently edited file |
| `${currentFileName}` | Filename without extension of the current file |
| `${currentFileFullName}` | Filename with extension of the current file |
| `${currentFolder}` | Parent folder path of the current file |
| `${today}` | Current date (e.g. 2020-01-19) |
| `${pageNo}` | Current page number (PDF only) |
| `${pageCount}` / `${totalPages}` | Total page count (PDF only) |
| `${title}` | Article title from YAML front matter |
| `${author}` | Article author (PDF export or YAML override) |
| `${a.b}` | Access nested YAML front-matter values |

## TextBundle and TextPack (external engine)

**Status: Planned**

TextBundle and TextPack document formats are supported for import and export
(macOS and Windows), with a format-conversion action available.

## Whitespace and line-break handling in export

**Status: Planned**

`Markdown` → `Whitespace / Line Break` → `Export / Print` provides a
`Preserve whitespace and single line break` option controlling whitespace and
single-line-break handling in exported PDF, and applies to header whitespace
during export.

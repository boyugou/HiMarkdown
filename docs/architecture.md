# Hi Markdown Architecture

Hi Markdown is a native macOS Markdown editor. The core architecture optimizes for four product constraints:

1. Plain `.md` files remain the source of truth.
2. The editing surface feels like a native rich text editor.
3. Long documents stay responsive.
4. The codebase is clear enough to open source and maintain.

## App Shape

The app uses a SwiftUI shell with focused AppKit bridges where SwiftUI does not expose the required desktop behavior.

- SwiftUI owns windows, commands, settings, and high-level layout.
- AppKit owns the text editing surface.
- TextKit 2 is the preferred text system for layout and editing internals.
- Markdown source remains plain text and must not be converted into a proprietary document model.

## Editor Boundary

`MarkdownEditorView` is an `NSViewRepresentable` wrapper around an AppKit text view container. This is the main bridge between SwiftUI and TextKit.

The boundary is intentionally narrow:

- SwiftUI passes a `String` binding into the editor.
- AppKit reports text changes back through `NSTextViewDelegate`.
- Rendering is applied as text attributes over the same source string.
- The renderer must preserve the exact source text unless a deliberate editing command changes it.

Rendering works by attributing the raw Markdown source in place: fonts, colors, paragraph styles, and inline attachments are applied over the literal characters rather than a transformed copy. This keeps the TextKit 2 bridge, selection preservation, undo compatibility, and rendering pipeline all anchored to one substrate — the source text — with no risk of silently diverging from it.

`RenderScheduler` coalesces repeated text and selection events before applying a render pass, so delegate events do not synchronously force an immediate render for every notification. External document loads still render immediately so opened files appear styled without waiting for the scheduler. Once a document has a previous render snapshot, selection-only changes and safe local source edits use the partial render/application path described below instead of replacing the whole text storage.

## Parse Model

`MarkdownParser` turns source text into a lightweight `ParsedMarkdown` value:

- `MarkdownBlock` records block kind, full source range, optional markup range, and content range.
- `MarkdownSpan` records inline kind, full source range, opening markup range, content range, and closing markup range.
- Every range is an `NSRange` in the original source string, matching TextKit and `NSTextStorage` APIs.

The parser is deliberately conservative. It recognizes the syntax the editor core needs. Block-level: headings, quotes, unordered/ordered/task list items, definition lists, fenced and indented code blocks, math blocks, thematic breaks, front matter, HTML comments and HTML blocks, reference definitions, tables (header, separator, and data rows), footnote definitions, alert callouts, and a table-of-contents marker. Inline: strong/emphasis/strong-emphasis, strikethrough, highlight, code spans, inline math, subscript and superscript, inline HTML (underline and an allow-listed tag set such as `kbd`/`mark`), ruby annotations, hard line breaks, escapes, autolinks and bare URLs, inline and reference links, inline and reference images, footnote references, wikilinks, hashtags, and emoji shortcodes. Unsupported Markdown remains ordinary paragraph text instead of being rewritten or normalized.

Fenced code blocks are block-level exclusion zones. Inline Markdown spans are not parsed inside them, so code such as `**not strong**` or `[not a link](...)` remains code instead of being styled as prose Markdown. This matters for trust: the editor must not reinterpret code content as document structure.

Metadata-like Markdown is source-preserving and visually de-emphasized instead of being converted into a private document model. YAML/TOML front matter, HTML comments, and reference definitions keep their exact source text in `NSTextStorage`, but render as quiet metadata so they do not dominate the writing surface. Front matter, HTML comments, fenced code blocks, indented code blocks, and reference definitions are inline parsing exclusion zones. Their contents can contain Markdown-like characters without being treated as rendered prose.

Images are source-preserving. Missing, remote, or unresolved images render as styled inline Markdown, while the renderer can resolve local image destinations against the document directory and prepare fitted `NSTextAttachment` values for inactive image spans. Decoded local images are cached by standardized file URL and invalidated when file size or modification date changes, so selection-driven rerenders do not repeatedly hit disk. The cache is bounded by pixel cost and evicts least-recently-used images to keep large image-heavy documents from growing memory without limit. The live editor still keeps the Markdown source string authoritative; fully inline live image display must preserve that mapping instead of replacing source characters with object replacement characters.

This range model is what makes WYSIWYG behavior possible: markup is hidden, softened, or revealed based on selection state (see Markup Visibility below) without losing the ability to map visible text back to the source file.

## Incremental Parsing Path

`SourceLineIndex` records UTF-16 content and full ranges for every source line. It also expands an edit range to the full line range touched by that edit.

`MarkdownReparseWindowPlanner` is the first conservative dirty-range planner on top of the line index. It maps a TextKit edit range to the source window that must be rechecked before the editor can safely narrow parse/render work. Ordinary paragraph edits stay line-scoped. Edits inside known multi-line structures expand to the owning block or table. Edits on delimiter-like lines that can change document structure, such as fence delimiters, front matter markers, HTML comment starts, math block markers, and table separator rows, intentionally fall back to a full-document reparse.

The parser can splice incremental results when `MarkdownTextViewContainer` has a prior parse and the dirty range is proven local; otherwise it falls back to a full `ParsedMarkdown` parse. The line index and reparse planner are the performance boundaries for this path:

- Map TextKit edit ranges to complete source lines.
- Reparse only affected line blocks when the dirty-range planner can prove that the edit is local and the incremental splice is worthwhile.
- Expand reparsing around block constructs that cross lines, such as fenced code blocks, front matter, and HTML comments.
- Recompute inline spans only inside affected prose ranges.
- Apply attributes only to changed ranges instead of replacing the whole `NSTextStorage` when selection/source changes are local.
- Keep render scheduling separate from parsing so UI event coalescing can remain useful after incremental parsing lands.

A full restyle also applies attributes without replacing characters when the
text storage already contains the rendered source. `MarkdownTextStorage` holds
the attributed source buffer and installs a full render's attribute runs in one
copy inside an explicit storage editing transaction. It uses native immediate
attribute fixing, keeping an edit's fixing work
in its edited region rather than deferring it to later attribute queries.
Source equality is checked literally in UTF-16 so canonically equivalent
strings remain distinct file contents. Presentation changes do not generate
character-edit notifications, invalidate the parse version, or remap pending
edit ranges. When a full apply installs different source text, it replaces both
characters and attributes. The same storage remains attached when the text view
switches from TextKit 2 to the TextKit 1 layout used by its glyph overlays.
Disjoint render windows use separate storage editing sessions. A shared session
would union their edited ranges and make native attribute fixing process the
unchanged text between distant caret positions.

Multi-range structured edits retain native text undo and register a reciprocal
selection snapshot. Selection restoration runs after the undo manager finishes
the complete group, so native text restoration cannot overwrite it or encounter
selection ranges belonging to an intermediate source buffer.

`MarkdownTextViewContainer` already uses this boundary when applying rendered
attributes back to TextKit. If a render pass follows a normal source edit, the
render environment is otherwise unchanged, and the editor can prove that the
old and new active ranges are local to the pending reparse window, it applies
only that source window's attributes to `NSTextStorage`. Global visual modes
such as Focus Mode still force a full text-storage application because their
attributes can change across the whole document. Unsafe edits and global visual
modes still fall back to full parsing/application, while safe local edits
skip that coupling between TextKit layout invalidation and whole-document
attributed-string replacement.

Large-document responsiveness comes from bounded recomputation, with conservative full-parse/full-apply fallbacks when local correctness cannot be proven.

## WYSIWYG Strategy

The editor's WYSIWYG model rests on bidirectional mapping between Markdown source ranges and visible rendered ranges:

1. Parse Markdown into lightweight spans and blocks with stable source ranges.
2. Render those spans into TextKit attributes and attachments.
3. Hide or soften markup based on editing context, selection, and cursor position.
4. Keep source positions recoverable for every visible character.
5. Apply editing commands back to the source text predictably.

The invariant is simple: the file on disk is normal Markdown, and the editor presentation is a reversible view over that Markdown.

## Source-to-Presentation Mapping

Hi Markdown treats the Markdown source string as the storage model. The visible editor surface is not a second document and must not become the authority for saved content. The presentation is derived from the source on every render pass, and an editing command must produce a Markdown source edit before the file can change.

The current implementation uses a one-buffer model:

- `NSTextStorage.string` remains byte-for-byte equivalent to the loaded or edited Markdown text.
- `MarkdownParser` records stable source ranges for blocks and spans in that same string.
- `MarkdownAttributeRenderer` applies fonts, colors, paragraph styles, backgrounds, and concealment attributes over those source ranges.
- Concealed markup is still present in the text storage. It is hidden by presentation attributes, not removed from the document.
- Formatting commands call `MarkdownInlineEditor` or `MarkdownBlockEditor`, which return explicit replacement ranges and replacement strings against the source.

This model is intentionally conservative. It keeps undo, copy, selection, save, diff, and external editor compatibility anchored to the Markdown source while the WYSIWYG surface matures.

The future projection model can become richer, but it must preserve the same authority boundary:

- The source string is the storage model.
- The visible projection may hide, replace, or attach presentation-only views for markup.
- Every visible projection range must be traceable back to stable source ranges.
- Cursor movement and selection can operate in visible coordinates only if the bridge back to source coordinates is deterministic.
- Every editing command must produce a Markdown source edit.
- The app must not persist rendered text, attributed text, attachment-only content, or private rich-text state as the user's document.

Practical consequences for contributors:

- Do not normalize, delete, or synthesize Markdown syntax during rendering.
- Do not add editor state that can save content not present in the source string.
- Do not make visual concealment depend on text replacement unless the replacement is an explicit user edit.
- Do keep parser ranges, visibility policy, and editing commands testable without launching the app.
- Do add tests that prove rendered strings preserve source text whenever rendering behavior changes.

## Markup Visibility

Hi Markdown's core WYSIWYG behavior is context-sensitive markup visibility:

- Markdown markup outside the active editing context is visually concealed.
- Markup inside the active selection or insertion context is revealed.
- Concealment is an attributed presentation choice, not a source mutation.
- The `NSTextStorage` string remains identical to the Markdown source.

`MarkupVisibilityPolicy` owns this decision. It receives the editor's active `NSRange` values and answers whether a parsed block or span should reveal its markup. The renderer then applies presentation attributes to the parsed markup ranges.

Inactive markup is made effectively invisible while the source text is fully preserved underneath — concealment is a presentation choice layered over the unchanged source, never a rewrite of it.

## Table Cell Field Lifecycle

The shared cell commit planner targets the cell content range when the row
structure permits it. Inserting missing pipes or columns uses a wider edit.
Native edit ranges and the restored caret respect composed character boundaries.
On Mac, iPhone, and iPad, quoted grids use the same cell editor as top-level
grids. Table commands operate on the row bodies and translate their edits back
to original UTF-16 ranges. Structural commands carry row origins so moved rows
keep their quote markers and endings.
Editing a lower row invalidates the grid carrier on the first row.

On Mac, Up and Down navigate visual lines in the native cell field, then cross
into the neighboring row only at the edge. Both movements use its laid-out
text to retain the horizontal insertion position, including across short cells.

In formatted view, Mac keyboard and pointer selections expand to the source
boundaries of a rendered table, contents list, or horizontal rule that they
partially cover. Copy, cut, and replacement observe the same native selection.
Programmatic find ranges and Source Code Mode retain literal source boundaries.
A partial table match switches only that table to literal source before the
search UI locates the result. Matches within the same table share the same
layout. Replacing a match keeps the source visible at the insertion point,
and leaving the table restores its grid before the next search scroll.

The in-place table cell editor holds coordinates snapshotted at open time
(carrier location, source row, column), so every document mutation must
fall into one of three classes — enforced by the invalidation seam in
`MarkdownTableCellFieldInvalidation.swift`:

- **Field-originated** (commit, Tab navigation, click-away): accepts marked
  input-method text and latches the field before writing the draft back.
  Manual Save also accepts the composition, then updates the same field and
  its source baseline while preserving focus and its undo history.
  A quoted cell records its table's source range when it opens so a later
  viewport change can commit the draft even if the grid no longer fits.
- **Same-document flows that keep the field's text meaningful**
  (close/quit dirty checks, the find commands, source-code mode): commit
  the field first, via the `commitHiMarkdownPendingCellEdits`
  notification or a direct dismissal.
- **Foreign or document-replacing mutations** (Replace All, image drops,
  undo of earlier edits, tab switches, revert, encoding reopen): cancel
  the field — its coordinates are stale, and a commit would write through
  shifted offsets or into a different document. The storage-edit tracker
  disarms the open field synchronously on any character edit it did not
  originate (renderer full-applies and document swaps are exempt) and
  removes it on the next runloop turn, scoped to that instance so a
  replacement field opened by Tab navigation is never affected.

The iOS app reaches the same invariants differently: renders are
suppressed while its overlay field is open, and every tap/command path
commits the editor before acting (see `MarkdownEditorController+TableCells`).
The wrapping cell uses its own TextKit 1 view and input accessory. A cell
commit uses the source revision and quoted block range captured when the field
opened, then rebases the document selection through that edit. Resizing rebuilds
attributes over unchanged source and relocates the field with its draft and
marked text. If the grid can no longer fit, the draft is committed before the
field closes. A cell-sized opaque mask conceals the frozen reading text when
the editor is shortened to fit above the keyboard. The field and mask are removed
together.

## Math Rendering

Math is rendered as a presentation attachment over the literal `$…$` / `$$…$$` source, following the same source-authority boundary as all other rendering. Two layers handle block math:

- `BlockMathRenderer` draws the common cases (symbols, scripts, `\frac`, matrix-family and `cases` environments) with native AppKit drawing, avoiding any JavaScript cost.
- Whatever the native path declines — `\sqrt`, alignment environments, arbitrary LaTeX — is rendered by `MathJaxSVGRenderer`, which hosts a DOM-free MathJax build (`mathjax-full`'s `liteAdaptor`, Apache-2.0) in a JavaScriptCore context and returns self-contained SVG. `MathJaxSVGImage` rasterizes that SVG to a tinted `NSImage`. This is one of the project's two vendored JS bundles (`Sources/MarkdownRender/Resources/mathjax-svg.bundle.js`, rebuilt by `script/build_mathjax_bundle.sh`; the other is the Mermaid bundle described below); JavaScriptCore is part of macOS, so nothing is loaded over the network and the sandbox is unaffected.

A block-math body spanning multiple source lines renders as well: the rendered image is placed on the body's first line and the interior lines get a collapsing paragraph style so they do not trail the image (TextKit 2 keeps a small per-line floor, leaving a minor residual).

PDF and PNG export reuse the same `MathJaxSVGRenderer` to pre-render every math expression to inline `<svg>` before the HTML reaches WebKit (`MarkdownExportMathPreRenderer`), so math-bearing exports don't depend on the CDN MathJax script in `<head>` (which stays as a fallback) and don't race the async typeset before the snapshot.

Mermaid needs a real DOM and is therefore not on the JavaScriptCore path. The editor renders Mermaid via an offscreen-`NSWindow` `WKWebView` (`MermaidDiagramRenderer`) using a vendored `mermaid.bundle.js`, kicking an async render and invalidating the cached snapshot when the image arrives. HTML, PDF, and PNG export run `MarkdownExportMermaidPreRenderer` before writing/snapshotting, replacing successfully rendered Mermaid `<pre>` blocks with inline SVG from the same offline WebKit renderer. The CDN Mermaid loader remains only as an online fallback for diagrams that fail to pre-render; when every diagram is inlined, the self-contained HTML writer drops the otherwise-dead loader.

## Reliability Requirements

The app must eventually handle:

- explicit save
- dirty document state
- external file changes
- app sandbox file access
- security-scoped bookmarks
- crash recovery
- undo and redo across Markdown transformations
- encoding and newline preservation
- large-document performance budgets

These are product requirements, not cleanup tasks.

## File Boundary

`MarkdownFileService` is the first file persistence boundary. It loads and saves plain UTF-8 Markdown files and updates the document's saved snapshot after a successful write.

All file reads, writes, and metadata checks go through `SecurityScopedFileAccess`. In the unsandboxed local development build this is effectively harmless; in a sandboxed Mac App Store build it becomes the required boundary for files chosen through open/save panels. The same boundary coordinates reads and writes with `NSFileCoordinator` so Hi Markdown cooperates with iCloud Drive, Finder, backup tools, and other file presenters instead of reading or replacing user-selected files behind the system's back.

`MarkdownDocument` records the detected line ending style (`LF`, `CRLF`, `CR`, mixed, or none). Save writes normalize edited text back to the document's known single-style line ending (`LF`, `CRLF`, or `CR`) so a small edit does not churn an entire file's newline convention in Git. Mixed and no-newline documents are written without normalization until the editor has stronger per-line preservation semantics.

`MarkdownDocument` also records basic UTF-8 encoding shape. Plain UTF-8 and UTF-8 with BOM are loaded into clean editor text, and the original BOM choice is preserved on save so opening and saving an existing Markdown file does not introduce avoidable byte-level churn.

`DocumentAccessService` coordinates higher-level document access. It resolves any existing security-scoped bookmark before opening a URL, falls back to the requested URL when no bookmark exists, stores a fresh bookmark after successful open/save, refreshes stale bookmarks after successful loads, and registers the file with the system Recent Documents list.

The current app supports:

- Open through `NSOpenPanel`.
- Open Markdown files handed to the app by Finder or document association.
- Save to the current file URL.
- Save As through `NSSavePanel`.
- Dirty state based on `text != savedText`.
- Unsaved-change confirmation before replacing the current document through New, Open, or Finder/document-association open.
- External modification detection based on the file content state and metadata captured at load/save.
- Refusing to overwrite a file that changed on disk after it was opened.
- Security-scoped access wrapping around open, save, and external-change checks.
- File coordination for open, save, and external-change checks.
- Persisting security-scoped bookmarks for files the user successfully opens or saves.
- Registering successfully opened or saved files with the system Recent Documents list.
- Optional untitled-document autosave to plain Markdown files in an app-managed Application Support directory.
- Markdown document type metadata in the staged app bundle.
- App Sandbox, user-selected read/write, and app-scoped bookmark entitlements tracked in `Packaging/HiMarkdown.entitlements`.
- Mac App Store submission path documented in [`app-store-submission.md`](app-store-submission.md), with a pre-flight checklist that maps each requirement to an automated assertion in `PackagingMetadataTests`.

The launch path checks crash recovery before reopening recent files, so unsaved recovered work wins over the General preference for restoring the most recent document. Recent document restore uses the same bookmark-aware document access path as manual opens. Save conflict detection covers external text, encoding, deletion, and concrete line-ending-style changes so Hi Markdown does not silently overwrite another tool's newline normalization. External-change warnings are deduplicated by document URL plus an external file fingerprint (existence, modification date, and size), so the app avoids repeated alerts for the same disk state while still warning again if another editor changes the same file after the first warning. If the recovery payload exists but cannot be decoded, the store moves it aside as `RecoveryDraft.invalid-<timestamp>.json` before surfacing the restore error; this preserves the corrupt data for diagnostics while preventing every later launch from repeating the same failed recovery attempt. The next reliability layer should add richer conflict resolution and broader autosave/recovery hardening.

## Performance Requirements

Long-document behavior must be measured. The editor should maintain benchmark fixtures for 1 MB, 5 MB, and 10 MB Markdown documents and track:

- open latency
- first render latency
- scroll responsiveness
- typing latency
- deletion latency
- search latency
- save latency

The architecture should avoid full-document reparsing on every keystroke once the initial spike is proven.

The repository now includes opt-in XCTest benchmarks across deterministic 1 MB, 5 MB, and 10 MB documents. They measure parse, render, redundant render, load, save, search, scroll, input, input render, live input render, edit invalidation, render application, delete, statistics, selection render, return key, open, live input render end, and typing sweep paths, and are skipped during ordinary `swift test` runs. Execute them through:

```sh
./script/run_benchmarks.sh
```

Use `./script/capture_benchmarks.sh` when comparing changes over time. It writes timestamped local logs under `BenchmarkResults/` so parse, render, redundant render, load, save, search, scroll, input, input render, live input render, edit invalidation, render application, delete, statistics, selection render, return key, open, live input render end, and typing sweep measurements can be inspected after the run without committing machine-specific output. The capture script accepts the same `--size` and `--operation` filters as `run_benchmarks.sh`, so focused regressions can be captured with commands such as `./script/capture_benchmarks.sh --size "5 MB" --operation "Input Render"`. `./script/capture_benchmarks.sh --dry-run` verifies the capture path without running the heavy benchmark suite.

The benchmark fixture is deterministic and intentionally includes headings, prose, links, image spans, thematic breaks, quotes, lists, and fenced code blocks so parser and renderer work resembles real Markdown documents more closely than repeated plain text.

Captured baselines and the full operation table live in [`docs/performance.md`](performance.md). (`BenchmarkResults/` itself is gitignored: `capture_benchmarks.sh` writes machine-specific logs there.) Current local averages (debug build, Apple Silicon):

| Document | Parse | Render |
| -------- | ----: | -----: |
| 1 MB     | 0.50 s | 1.58 s |
| 5 MB     | 2.35 s | 6.93 s |
| 10 MB    | 4.71 s | — |

Parsing scales linearly with document size: span post-filtering runs a location-ordered sweep rather than a pairwise comparison, and block/span range-membership queries route through a sorted `MarkdownRangeOverlapIndex` (`O(log n)` per query) instead of linear scans. See [`performance.md`](performance.md) for methodology and captured baselines.

These full-document numbers are not the per-keystroke cost: interactive edits route through the incremental reparse-window planner and local render-attribute application, so editing work is bounded by the edited region.

## Shared export target and the iOS app

`Sources/MarkdownExport` holds the Foundation-only export emitters — the
HTML document/body renderer with its sanitization and code-highlighting
bridge, the JSCore math pre-renderer, the local-image data:-URI inliner,
XML text sanitation, and the table-row splitter — shared by the macOS
app's export commands and the iOS app's Share as HTML/PDF. The DOCX/RTF
emitters stay in the macOS target (they depend on AppKit imaging).

The iOS/iPadOS app (`Apps/iOS`, XcodeGen `project.yml`) is a
document-browser UIKit app over the same packages: `MarkdownTextView`
(UITextView, TextKit 1) draws the same overlay glyphs from the shared
renderer's attributes, and `MarkdownEditorController` routes typing
through the shared EditorKit calculators — Return continuations and the
paragraph break, the deletion chains, paired delimiters, smart
punctuation, list renumbering, checkbox taps, and in-place table cell
editing rebuilt from the shared grid layout.

## Terminology: concealed vs frozen

Two distinct hiding behaviors share the rendering machinery and must not be
conflated. **Concealed** markup is hidden until the selection touches its
span — the caret reveals it for editing (emphasis delimiters, link tails,
fences). **Frozen** markup never reveals: heading/bullet/task/quote markers
(`.hiMarkdownFrozenBlockMarkup`, edited via structured commands and glyph
clicks) and frozen-presentation blocks (tables' grid image, math previews),
which are edited through dedicated affordances instead. Caret normalizers
snap out of frozen runs; reveal logic applies only to concealed ones.

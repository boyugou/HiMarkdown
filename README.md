# Hi Markdown

A native Markdown editor for macOS, iPadOS, and iOS that renders your writing as you type, directly over plain `.md` files.

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
![Platform: macOS and iOS/iPadOS](https://img.shields.io/badge/Platform-macOS%2015%2B%20%7C%20iOS%2FiPadOS%2018%2B-lightgrey.svg)
![Open Source](https://img.shields.io/badge/Open%20Source-free-brightgreen.svg)

Hi Markdown is open source and free. It is built with Swift, SwiftUI, AppKit, and TextKit, and it edits your documents as ordinary Markdown text files — no proprietary container, no account, no cloud lock-in. Your writing stays as plain `.md` on your disk, readable by any tool you already use.

[Website and user guide](https://boyugou.github.io/HiMarkdown/) · [Download for Mac](https://github.com/boyugou/HiMarkdown/releases/latest/download/Hi-Markdown.dmg)

## Why Hi Markdown

- **True WYSIWYG, one surface.** Headings, lists, tables, code, math, and inline styles render in place as you write. There is no separate preview pane to keep in sync — you edit the rendered document directly, and the markup reveals itself around the caret when you need it.
- **Native and fast.** A genuine Mac app built on AppKit and TextKit, tuned to stay responsive on long, real-world documents.
- **Open source and free.** Released under the Apache License 2.0. No subscription, no telemetry, no tracking.

## See it in action

Real sample documents live in [`Samples/`](Samples/). Open [`showcase.md`](Samples/showcase.md) in the editor for a guided tour of every feature, or open [`showcase.pdf`](Samples/showcase.pdf) — Hi Markdown's own PDF export of that document, with math and diagrams rendered offline — to see the output without building the app. The [User Guide](docs/user-guide.md) then walks through the app end to end.

## Features

### Syntax and Rendering

- CommonMark core: headings, paragraphs, emphasis, strong, strikethrough, inline code, links, images, lists (ordered, unordered, and task) that nest to any indentation depth, blockquotes, fenced and indented code blocks, thematic breaks, hard line breaks.
- Extended Markdown features: tables with per-column alignment, task lists, autolinks, and alert/callout blocks (note, tip, important, warning, caution).
- Extended spans: inline math and math blocks, highlight, footnotes (with hover tooltips), wikilinks, hashtags, subscript and superscript, HTML underline, and emoji shortcodes (`:smile:`).
- Metadata blocks: YAML and TOML front matter, HTML comments, and reference link and image definitions, all rendered as visually de-emphasized metadata. Reference-style links and images, bare URL autolinking, escaped Markdown punctuation, and visible hard-line-break markers are supported.
- A `[toc]` table-of-contents directive.
- Inline image previews rendered from the source link; previews redraw on resize and stay scoped to the visible range.
- Fenced code blocks with language-aware syntax highlighting for Swift, Python, JavaScript/TypeScript, Go, C/C++, Java, Kotlin, C#, PHP, Rust, SQL, Ruby, YAML, TOML, JSON, Bash, Markdown, HTML, and CSS. Common language aliases (`py`, `js`, `kt`, `cs`, `rb`, `node`, `jsonc`, `htm`, and others) resolve to their canonical highlighter, case-insensitively.
- Optional LaTeX-style math delimiters `\(…\)` (inline) and `\[…\]` (display) in addition to `$`/`$$`, toggleable under Settings → Markdown.
- Presentation-only code-block line numbers and long-line wrapping, available from Appearance settings and the View > Code Blocks menu.

### Editing

- True WYSIWYG editing: markup is concealed or revealed contextually around the caret without rewriting the underlying source.
- Paired delimiter typing for inline emphasis, code, brackets, and link scaffolds, with clean empty-pair deletion (forward and backward).
- Heading shortcuts (Cmd+1 through Cmd+6) and heading promote/demote (Cmd+Opt+] / Cmd+Opt+[).
- Table insertion (Cmd+Opt+T), Tab/Shift-Tab cell navigation, Cmd+Return for a new table row, and insert/delete row and column commands.
- Clear Formatting (Cmd+\\), Source Code Mode toggle (Cmd+/), Select Word (Cmd+D), Select Line (Cmd+L).
- Focus Mode (F8), Typewriter Mode (F9), and an optional active-line highlight.
- Editor magnification through the View menu (Zoom In / Out / Actual Size), keyboard shortcuts, two-finger trackpad pinch, and Command + scroll-wheel — all sharing one clamped font-size preference so the level stays consistent across gestures.
- Copy/Paste/Cut operate on the raw Markdown source; Cut/Copy with no selection act line-wise on the caret's line. Copy as Plain Text, Copy as HTML, Copy as HTML Code, Copy Code Block, and Paste as Plain Text are also available.
- Smart HTML-to-Markdown paste: pasting from a web page converts the HTML payload to Markdown rather than dropping to flat text.
- Image import via drag and drop or clipboard paste, inserted as Markdown image references with sanitized alt text. Pasting a URL over selected text creates a link.
- Move Line Up/Down (Cmd+Opt+↑/↓), Duplicate Line (Cmd+Shift+D), Delete Line (Cmd+Shift+K), Sort Lines, and Tab/Shift-Tab indent and outdent inside code blocks.
- Every structured edit registers as its own named undo step (Bold, Move Line, Insert Row, and so on) and never coalesces into adjacent typing.

### Workspace and Views

- SwiftUI shell with an AppKit/TextKit editor bridge.
- An outline sidebar for heading navigation that highlights the section containing the caret, with a filter field and an optional automatic section-numbering display (1, 1.1, 2 …) toggled from the row context menu.
- An optional folder sidebar for navigating a working directory, with Quick Open (Cmd+Shift+O) for fuzzy file-name jumping and Find in Folder (Cmd+Shift+F) for content search across the folder's files, including case-sensitive, whole-word, and regular-expression matching.
- A document status bar with word and character counts that exclude Markdown markup, a reading-time estimate, and a statistics popover (words, characters, sentences, paragraphs).
- A welcome view for the empty editor state.
- A settings panel with tabbed General, Editor, Markdown, Themes, and Appearance sections, including typography and code-block presentation controls.
- User-editable color themes with JSON import/export, each declaring its appearance preference (System/Light/Dark). An optional "Match theme to system appearance" mode assigns separate light and dark themes that auto-switch with macOS.
- Native Find and Replace through the system text finder.
- An Open Recent submenu backed by a recent-documents store, with optional launch restore for the most recent document.

### File Reliability

- Plain `.md` files only; no proprietary container.
- Coordinated file reads and writes, with security-scoped file access and persisted bookmarks for user-selected files.
- Existing line endings and UTF-8 BOM state are preserved where supported.
- External change detection with explicit prompts; Save As never silently mutates the original file.
- Autosave and crash-recovery drafts that never resurrect discarded edits, with visible failure reporting.
- Optional untitled-document autosave that writes plain `.md` files into an app-managed Application Support folder instead of a private database.

### Export

- HTML export as a standalone HTML5 document with embedded CSS, sanitized at the emit site (dangerous URL schemes and raw-HTML event handlers and `style` attributes are stripped).
- PDF export via WebKit rendering, with print-specific page rules (margins, full page width, paper-light colors, and `break-inside: avoid` on code blocks, tables, blockquotes, images, math, and diagrams).
- PNG export as a full-height snapshot of the rendered document at a fixed width.
- Word (`.docx`) and RTF export via native block-model generators that emit real document structure — heading styles, bulleted/ordered/nested lists, tables, and code — with no external tools.
- Print uses the same paginated stylesheet as PDF.
- Math renders fully offline in PDF and PNG: every expression is pre-rendered to inline SVG by the bundled JavaScriptCore math engine before the HTML reaches WebKit, so there is no network dependency or async-timing race.
- EPUB export: a native EPUB 3 package assembled in-process (no external engine), with a heading-based table of contents, bundled local images, and offline-rendered math. Reachable from macOS (`Export as EPUB…`) and iOS (`Share as EPUB`).

## Status

Active development. The editor surface, file handling, and rendering pipeline are usable day-to-day. The app is not yet submitted to the Mac App Store; submission metadata is staged under `Packaging/AppStoreMetadata.md` and is re-verified against the shipped binary before any submission.

## Roadmap

- **macOS first.** The Mac editor gets first call on polish, and every product decision is judged against it.
- **iPadOS and iOS, a full second surface.** The dedicated touch app lives in `Apps/iOS` (XcodeGen project over the same SwiftPM packages): WYSIWYG editing with the shared renderer, structured typing through the shared edit calculators, a native My Files document browser, an iPad split-view workspace, tap-to-toggle checkboxes, in-place table cell editing, system find & replace, hardware-keyboard shortcuts on iPad, Handoff between devices, and rendered HTML/PDF sharing.
- **Windows and Linux, under consideration.** These are wanted longer term, but there is no good implementation approach yet that preserves the native feel. Suggestions and pull requests exploring them are welcome.

## Install and Build

Download the notarized disk image for macOS 15 or later. Open it and drag **Hi Markdown** into **Applications**. [Download for Mac](https://github.com/boyugou/HiMarkdown/releases/latest/download/Hi-Markdown.dmg) · [Release notes and checksums](https://github.com/boyugou/HiMarkdown/releases/latest)

Hi Markdown is a Swift Package Manager project. From the repository root, run the editor with:

```sh
swift run
```

For a staged local `.app` bundle that behaves like the shipping app, use the project script:

```sh
./script/build_and_run.sh
```

To see the supported build and run modes:

```sh
./script/build_and_run.sh --help
```

The same script can verify the staged bundle without launching it (`--check-bundle`) or confirm that the app process launches (`--verify`).

To stage and validate a release bundle without code-signing, run `./script/package_app.sh --check-bundle`. Detailed build, packaging, and distribution instructions live in [CONTRIBUTING.md](CONTRIBUTING.md), [docs/distribution.md](docs/distribution.md), and the [`docs/`](docs/) folder.

## Testing

Run the full Swift test suite:

```sh
swift test
```

The normal suite skips the heavy long-document benchmarks. Run them explicitly with `./script/run_benchmarks.sh`, and inspect the current matrix without running the heavy suite with `./script/run_benchmarks.sh --list-plan`. The benchmark suite measures parse, render, redundant render, load, save, search, scroll, input, input render, live input render, edit invalidation, render application, delete, statistics, selection render, return key, open, live input render end, and typing sweep paths using deterministic 1 MB, 5 MB, and 10 MB Markdown documents.

To keep a timestamped local log for comparison across changes, use `./script/capture_benchmarks.sh`; pass `./script/capture_benchmarks.sh --dry-run` to verify capture wiring without running the heavy suite, and scope a single workload with the same filters as the runner, for example `./script/capture_benchmarks.sh --size "5 MB" --operation "Input Render"`. Each capture records the current Git commit, whether the working tree was clean, the Swift toolchain, the macOS version, and the CPU architecture so comparisons stay traceable. Logs are written under `BenchmarkResults/`, which is ignored by Git.

Benchmark methodology and captured baselines are documented in [docs/performance.md](docs/performance.md).

## Continuous Integration

The hosted CI workflow defined in `.github/workflows/ci.yml` runs the macOS Swift Package Manager gate on pull requests and pushes to `main`. The workflow builds the package, runs `swift test`, and then runs the local App Store readiness gate.

## Non-goals

Hi Markdown deliberately does not include the following, and will not before the editor surface is excellent:

- No proprietary document database or note container; files stay as plain `.md` on disk.
- No web shell or cross-platform UI toolkit; the app is native AppKit and SwiftUI.
- No left/right source-and-preview split; editing happens in a single WYSIWYG surface.
- No account system, cloud sync, collaboration, or server backend.
- No AI features, knowledge-graph indexing, or plugin system in the first product version.
- No third-party analytics or tracking.
- No watchOS, CarPlay, or tvOS app. The product targets macOS, iPadOS, and iOS, and none of the others is an editing surface: a watch is too small for long-form WYSIWYG, CarPlay admits no text-editor category (and editing while driving is disallowed), and a TV has no text-entry use. These are permanent non-goals, not deferred work.

## Documentation

Full documentation lives in [`docs/`](docs/README.md), an index that routes you to the right place by what you need. Highlights:

- [User Guide](docs/user-guide.md) — how to use the app, end to end, with a keyboard-shortcut reference.
- [Markdown Feature Reference](docs/markdown-feature-reference.md) — every Markdown construct Hi Markdown understands today, with rendering notes.
- [Product Specification](docs/spec/README.md) — the target set of Markdown syntax, rendering, editing, export, and workspace features, each tagged Supported / Partial / Planned.
- [Architecture](docs/architecture.md) and [Performance](docs/performance.md) — how the editor is built, and how it stays responsive on long documents.
- [Distribution](docs/distribution.md) and [App Store submission](docs/app-store-submission.md) — producing and releasing a build.
- [CHANGELOG.md](CHANGELOG.md) — notable changes for the current pre-release cycle.

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers the development workflow, architecture boundaries, the source-to-rendering invariant, the three-touch pattern for adding new Markdown syntax, the hotspot policy, testing expectations, file-safety rules, and the pull request checklist.

## License

Hi Markdown is free and open source software, released under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for attribution.

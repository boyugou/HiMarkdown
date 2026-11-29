# Contributing to Hi Markdown

Hi Markdown is a product-grade native macOS Markdown editor, not a prototype. Contributions should protect the core product promises: native Mac behavior, plain Markdown files, WYSIWYG editing, long-document performance, and file safety.

## Repository Layout

The Swift package is split into focused source targets: `Sources/MarkdownCore/` (parser, block/span model, reparse planner), `Sources/MarkdownRender/` (attribute renderer, `SyntaxHighlighting/`, table/math/mermaid presentation), `Sources/EditorKit/` (pure edit calculators), `Sources/PlatformKit/` (platform shims), `Sources/MarkdownExport/` (Foundation-only export emitters), and the `Sources/HiMarkdown/` executable. The executable holds `App/` (entry point and command groups), `Views/` (SwiftUI surfaces and settings), `Editor/` (the TextKit 2 bridge, containers, and editing-command appliers — not the parser or renderer, which live in the core targets), `Models/` (document and editor value types), `Services/` (file IO, autosave, crash recovery, security-scoped bookmarks, export), `Support/` (small platform helpers), and `Resources/` (the `mermaid.bundle.js`). The iOS/iPadOS document-browser app lives in `Apps/iOS/` (XcodeGen project). Tests live in `Tests/HiMarkdownTests/`. Bundle inputs (Info.plist, entitlements, icon, privacy manifest, App Store metadata draft) live in `Packaging/`. Shell scripts for build, benchmark, and capture live in `script/`. Architecture and spec documents live in `docs/`. Local benchmark output goes to `BenchmarkResults/` and is ignored by Git.

## Architecture Notes

The Markdown source string is the document's single source of truth. The text storage's character contents must always equal the bytes that would be written to disk: `textStorage.string` is the original `.md` source verbatim. Rendering attaches attributes (fonts, colors, paragraph styles) and inline attachments (bullets, blockquote bars, image previews, syntax-highlight overlays) on top of those characters, but it never inserts, deletes, or substitutes a character. Every editing command must produce a Markdown source edit; no code path may persist rendered text. See `docs/architecture.md` for the longer source-to-presentation mapping discussion.

## Adding new Markdown syntax

New Markdown constructs follow a three-touch pattern. Skipping a step produces either a parser that finds nothing, a type the renderer cannot dispatch on, or a renderer branch that never runs.

For a new inline span:

1. Add a case to `MarkdownSpan.Kind` (or `MarkdownSpan.AlertKind`-style nested enum) in `Sources/MarkdownCore/MarkdownSyntax.swift`.
2. Extend the span parser in `Sources/MarkdownCore/MarkdownParser+SpanParsing.swift` to recognize the syntax and emit a `MarkdownSpan` with stable source ranges.
3. Add the inline branch in the renderer's inline switch in `Sources/MarkdownRender/MarkdownAttributeRenderer+InlineStyles.swift`.

For a new block:

1. Add a case to `MarkdownBlock.Kind` in `Sources/MarkdownCore/MarkdownSyntax.swift`.
2. Extend the block parser in `Sources/MarkdownCore/MarkdownParser+BlockParsing.swift`.
3. Add the block branch in the renderer's block switch in `Sources/MarkdownRender/MarkdownAttributeRenderer+BlockStyles.swift`.

Add parser tests in `Tests/HiMarkdownTests/MarkdownParserTests.swift` (or a dedicated `Markdown<Feature>ParsingTests.swift`) and renderer tests alongside the existing `Markdown<Feature>RenderingTests.swift` files before changing production code.

## Hotspot Policy

A handful of files attract every new feature and will become unreviewable if growth is unbounded. Keep these focused, and split new logic into colocated focused files rather than appending to them:

- `Sources/MarkdownCore/MarkdownSyntax.swift`
- `Sources/HiMarkdown/Editor/MarkdownEditorView.swift`
- `Sources/EditorKit/MarkdownInlineEdit.swift`
- `Sources/EditorKit/MarkdownBlockEdit.swift`
- `Sources/MarkdownRender/MarkdownAttributeRenderer.swift`

The existing split patterns are the model: paired delimiter typing lives in `MarkdownPairedDelimiterTyping.swift`, empty pair deletion in `MarkdownEmptyPairDeletion.swift`, block marker parsing in `MarkdownBlockMarkerParser.swift`, the NSTextView subclass in `MarkdownTextView.swift`, and per-responsibility editor commands in `MarkdownTextViewContainer+*.swift` extensions. Several `OpenSourceReadinessTests` cases assert line-count ceilings on these hotspot files; if your change would exceed a ceiling, split first.

## Development Workflow

Use the project-local build script as the normal run path:

```sh
./script/build_and_run.sh
```

Use `./script/build_and_run.sh --help` to see supported modes.

Before sending changes, verify the app launches from the staged bundle:

```sh
./script/build_and_run.sh --verify
```

Keep changes small and focused. A good contribution should make one product behavior more correct, reliable, or maintainable. Avoid unrelated refactors in the same change.

Behavior changes should be test-driven:

1. Add a failing test for the intended behavior.
2. Confirm the failure is about the missing behavior.
3. Implement the smallest production change that makes it pass.
4. Run the targeted test and then the broader suite.

## iOS/iPadOS App

The touch app lives in `Apps/iOS`, built from `project.yml` with XcodeGen
(`brew install xcodegen`; the `.xcodeproj` is generated and git-ignored).
`./script/ios_test.sh` regenerates the project and runs the unit and UI
test suites on a simulator (`--ipad` for an iPad destination,
`--unit-only` to skip the XCUITest flows). The app consumes the same
SwiftPM packages as the macOS editor; changes to MarkdownCore,
MarkdownRender, EditorKit, or MarkdownExport should run both `swift test`
and the iOS suite.

Use `--destination` with an explicit `xcodebuild` destination when the default
model is unavailable on the latest installed runtime. Simulator identifiers
are listed by `xcrun simctl list devices available`.

## Code Style

- English only in code, comments, commit messages, and documentation.
- No emojis in source, docs, or commit messages.
- No docstrings on obvious code; docstrings exist to capture non-obvious contracts, not to restate the signature.
- Prefer focused `apply_patch`-style edits over wholesale file rewrites.
- Run `swift test` before committing. Run the benchmark suite when parser, renderer, scheduling, search, input, delete, load, or save paths may be affected.

## Commit Messages

- Subject line in imperative mood, under ~72 characters (for example: `Add Open Recent submenu backed by a recent documents store`).
- Optional body that explains why the change exists, wrapped at ~72 characters. State the final integrated behavior; do not narrate development trajectory.
- Do not add AI marketing taglines. The only AI-related trailer we use is the existing `Co-Authored-By:` line.

## Testing

Run the full test suite with:

```sh
swift test
```

Run the fast static checks (no build; credentials, machine-local paths, scripts and property lists, platform-floor consistency, localization count, Markdown links) before every push:

```sh
./script/static_checks.sh
```

Packaging, resource, and toolchain changes also need `./script/build_and_run.sh --check-bundle` and `./script/package_app.sh --check-bundle`: the packaging tests assert script text, not behavior, so only running the scripts proves the staged app can find its resources.

Run long-document benchmarks explicitly:

```sh
./script/run_benchmarks.sh
```

Use `--size` and `--operation` to isolate one long-document workload during performance work:

```sh
./script/run_benchmarks.sh --size "5 MB" --operation "Input Render"
./script/run_benchmarks.sh --size "10 MB" --operation "Render" --dry-run
```

To keep a local timestamped benchmark log:

```sh
./script/capture_benchmarks.sh
```

Capture accepts the same workload filters as the benchmark runner:

```sh
./script/capture_benchmarks.sh --size "5 MB" --operation "Input Render"
./script/capture_benchmarks.sh --size "10 MB" --operation "Render" --dry-run
```

Captured benchmark logs include the current Git commit, clean/dirty working-tree state, Swift toolchain, macOS version/build, CPU architecture, and selected benchmark filters. Use `./script/capture_benchmarks.sh --dry-run` when you only need to verify benchmark log capture wiring.

The normal test suite skips heavy benchmarks. Benchmark changes should be treated as product changes because long-document responsiveness is a core feature.

For packaging or App Store readiness changes, also run:

```sh
./script/build_and_run.sh --check-bundle
./script/build_and_run.sh --verify
```

If a change touches `Packaging/`, verify the staged `.app` bundle contains the expected files and metadata.

## Architecture Boundaries

Keep the source Markdown string as the document source of truth. Rendering is a reversible presentation over that source, not a private document format.

Important boundaries:

- `Sources/MarkdownCore/` owns parsing; `Sources/MarkdownRender/` owns rendering; `Sources/EditorKit/` owns pure edit calculators; `Sources/HiMarkdown/Editor/` owns the TextKit/AppKit editor behavior and Markdown editing command appliers.
- `Sources/HiMarkdown/Models/` owns plain value types such as `MarkdownDocument`, `LineEnding`, and `TextEncoding`.
- `Sources/HiMarkdown/Services/` owns file persistence, security-scoped access, bookmarks, autosave, crash recovery, and document lifecycle helpers.
- `Sources/HiMarkdown/Views/` owns SwiftUI product surfaces and narrow AppKit bridges.
- `Packaging/` owns app bundle metadata, sandbox entitlements, and privacy manifest inputs.

Do not add a database, cloud service, account system, plugin system, AI integration, or knowledge-base graph to the first product version. Those are intentionally out of scope until the editor surface is excellent.

## File Safety

Markdown files are user data. Treat every file-path change as high risk.

File-related changes should preserve these expectations:

- Plain `.md` files remain readable by other tools.
- Saves do not silently overwrite external edits.
- Security-scoped access is used for user-selected files, with persisted security-scoped bookmarks where re-access is needed across launches.
- File reads and writes remain coordinated.
- Existing line endings and UTF-8 BOM state are preserved where supported.
- Save As semantics do not mutate the original file unless the user chose that destination.
- Crash recovery and autosave must not resurrect discarded edits.

If a change can affect user text, add regression tests before changing production code.

## UI and Editor Quality

The editor should feel like a serious Mac app. Prefer native AppKit/TextKit behavior over custom controls unless the native behavior cannot satisfy the product requirement.

UI changes should preserve:

- Standard macOS keyboard shortcuts and text editing expectations.
- Stable selection behavior while Markdown markup is concealed or revealed.
- Predictable undo and redo.
- Find and replace through native text finder behavior.
- Clear window dirty state.
- Calm, professional visual hierarchy.

Avoid demo-like UI, temporary labels, decorative clutter, and visual styles that fight the system appearance.

## Pull Request Checklist

Before opening a pull request or merging a change, confirm:

- The change has focused tests, with a failing test observed first for behavior changes.
- `swift test` passes.
- `./script/static_checks.sh` passes.
- `./script/build_and_run.sh --verify` passes when app behavior, packaging, or launch behavior changes.
- Long-document benchmarks were run when parser, renderer, editor scheduling, search, input, delete, load, or save performance may be affected.
- Documentation is updated when architecture, build, packaging, or contribution expectations change.
- The change does not introduce private storage or lock user Markdown into Hi Markdown.
- Hotspot files listed above have not grown unboundedly; new logic lives in a focused, colocated file.

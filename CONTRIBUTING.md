# Contributing to Hi Markdown

Hi Markdown is a native Markdown editor for Mac, iPad, and iPhone. Protect
source fidelity, native editing behavior, responsiveness, and the safety of
the user's files.

## Architecture boundaries

The shared packages are defined in [Package.swift](Package.swift).
MarkdownCore owns parsing and source ranges, MarkdownRender owns presentation,
EditorKit owns edit calculations, PlatformKit owns platform adaptations, and
MarkdownExport owns shared export logic. The Mac AppKit and SwiftUI surfaces
live in Sources/HiMarkdown. The UIKit document browser and editor live in
Apps/iOS.

The source string is the document model. Concealing or drawing syntax applies
attributes over its original UTF-16 ranges. Every explicit edit produces a
Markdown source edit, and file persistence writes the source. Review the
[architecture](docs/architecture.md) for the rendering and editing contracts
and the [product specification](docs/spec/README.md) for the expected behavior
of the feature being changed.

For new syntax, extend the block or span kind, its parser, and its renderer.
Check the source ranges and rendered attributes, then test the editing
interactions that reveal or change them.

Keep new logic with its owner and split files when they have distinct
responsibilities. The existing package source and test size limits run in
`script/static_checks.sh`. Avoid adding new architecture layers without a
product requirement. Accounts, proprietary document storage, cloud services,
plugin systems, AI integrations, and a knowledge-base graph are outside the
current scope.

## File and editor safety

- Coordinate access to user-selected files and preserve security-scoped
  bookmarks where the system requires them.
- Preserve line endings and UTF-8 BOM state. Protect saves against external
  edits. Save As must leave the original intact unless the user selects it.
  Autosave and recovery must respect discarded edits.
- Use native text input and platform conventions, with stable selections,
  caret position, undo/redo, and find/replace across presentation changes.
  Test focus transitions, composition, and edits at concealed markup boundaries.
- Keep interface copy clear and localized. Review changed surfaces in the
  running app, using isolated sample documents or offscreen captures.

## Development workflow

Use the normal entry points from the repository root:

```sh
./script/build_and_run.sh
./script/static_checks.sh
./script/swift_checks.sh
swift test
```

The Swift check runs on macOS and downloads checksum-pinned tools into
`build/swift-tools/` on first use. It runs in CI, outside app builds.
Add new files to Git before checking. Run `./script/swift_checks.sh format`
to fix whitespace in tracked Swift files, then review the diff. Both modes
report lint errors without rewriting logic.

[SwiftFormat](.swiftformat) preserves deliberate wrapping and alignment.
A trial of the toolchain formatter flagged 922 of 1,296 files even with
four-space indentation and 120 columns. The narrower rules removed 39
redundant blank lines. [SwiftLint](.swiftlint.yml) checks production code
for unsafe operations, suspicious conditions and unnecessary collection work.
Tests may force known fixtures. Expand either rule set only after checking
the proposed diagnostics against the whole tree.

For behavior changes, establish a failing focused regression test, fix it,
and run the relevant suite. Keep tests about observable results, computed
values, or executable contracts. Repository hygiene belongs in the static
checks. Use scripts and rendered artifacts to verify packaging and interface
changes.

On iOS/iPadOS, install XcodeGen (`brew install xcodegen`) and run
`./script/ios_test.sh`. It regenerates the project from
[project.yml](project.yml). Use `--ipad`, `--unit-only`, or
`--destination` as needed. List available devices with
`xcrun simctl list devices available`. Changes affecting shared MarkdownCore,
MarkdownRender, EditorKit, or MarkdownExport behavior need Mac and iOS
verification.

Use `./script/build_and_run.sh --verify` to verify the staged Mac app when
app, packaging, or launch behavior changes. Packaging, resource, and
toolchain changes also need `./script/build_and_run.sh --check-bundle` and
`./script/package_app.sh --check-bundle`. See the
[distribution guide](docs/distribution.md) for signing and shipping.

For parser, renderer, editor scheduling, search, input, deletion, loading,
or saving changes, use the relevant long-document benchmarks. The
[performance guide](docs/performance.md) describes the fixtures and baseline.
Run `./script/run_benchmarks.sh --list-plan` to get the current workload list.
Both benchmark scripts accept `--size` and `--operation` to narrow a run.
Use `./script/capture_benchmarks.sh` for machine-specific reports and
`--dry-run` to check its setup without running heavy benchmarks.

## Code and review

Write clear English code, comments, and commit messages. Keep comments for
non-obvious contracts. Prefer cohesive changes with concise imperative commit
subjects; explain the product reason in the body when needed. Avoid AI
marketing taglines.

Before merging, use the [pull request checklist](.github/PULL_REQUEST_TEMPLATE.md)
and review the relevant feature contract. Update the user-facing documentation
when the behavior changes. Describe the tests and measurements actually run,
including the device or operating system where it matters.

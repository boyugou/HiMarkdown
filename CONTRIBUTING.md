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
`script/static_checks.sh`. Padding, gaps, and corner radii in the interface use
the steps in `Sources/PlatformKit/InterfaceMetrics.swift`; the same script
refuses a number in their place. Avoid adding new architecture layers without a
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

## Branches

Start a branch from `next` and send the pull request there. We merge tested
changes into `main` in batches. Both branches can be ahead of the app you
download. To build a published Mac version, check out the tag on its
[release](https://github.com/boyugou/HiMarkdown/releases).

Only an [urgent correction](docs/distribution.md#when-to-release) goes to
`main` first. Merge it back into `next` as well.

## Development workflow

Use the normal entry points from the repository root:

```sh
./script/build_and_run.sh
./script/static_checks.sh
./script/swift_checks.sh
./script/mac_test.sh
```

`mac_test.sh` runs the same tests as `swift test`, in groups side by side. Give it
the classes you are working on, as in `./script/mac_test.sh MarkdownParserTests`,
and run everything once before a push. Failures and totals are printed, and
the complete output is in `build/test-logs/`.

Builds and test runs on one Mac take turns, whichever checkout starts them,
because the test scripts go through `script/heavy.sh`. It also waits while other
programs keep the computer busy. Put it in front of any other command that takes
minutes: `./script/heavy.sh ./script/run_benchmarks.sh`.

The Swift check runs on macOS and downloads checksum-pinned tools into
`build/swift-tools/` on first use. It runs in CI, outside app builds.
Add new files to Git before checking. Run `./script/swift_checks.sh format`
to apply [SwiftFormat](.swiftformat) to tracked Swift files, then review the
diff. It sorts imports, uses four spaces and aims for 120 columns. Long literals
and comments can exceed that width. Both modes run [SwiftLint](.swiftlint.yml)
on production code for unsafe operations, suspicious conditions and unnecessary
collection work. Tests may force known fixtures.

To see authorship before the repository-wide formatting pass, use
`git blame --ignore-revs-file .git-blame-ignore-revs -- path/to/File.swift`.

For behavior changes, establish a failing focused regression test, fix it,
and run the relevant suite. Keep tests about observable results, computed
values, or executable contracts. Repository hygiene belongs in the static
checks. Use scripts and rendered artifacts to verify packaging and interface
changes.

On iOS/iPadOS, install XcodeGen (`brew install xcodegen`) and run
`./script/ios_test.sh --unit-only`. It regenerates the project from
[project.yml](project.yml), builds with four jobs, and shuts down the simulator that
it started. `--test <class>` runs one class, `--skip-build` tests the last build
again, and `--ipad` or `--destination` chooses another device. Without
`--unit-only` the interface tests run too.

[CI](.github/workflows/ci.yml) covers what one Mac does not: the Mac tests on
macOS 15 and on the newest system, the iOS tests on an iPhone, an iPad, and an iPhone
with iOS 18, and the packaged app. One device is enough before a push. Changes
to the parser, the renderer, or the editor also need the
[random edits](.github/workflows/random-edits.yml), which GitHub runs for a
branch on request:

```sh
gh workflow run random-edits.yml --ref <branch> -f first=100000
```

`gh workflow run speed.yml --ref <branch>` compares the speed of a branch with the
point where it started. `./script/compare_speed.sh` does the same on your Mac.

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

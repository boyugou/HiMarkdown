<div align="center">

<a href="https://boyugou.github.io/HiMarkdown/"><img src="docs/images/app-icon.png" alt="Hi Markdown website" width="72" height="72"></a>

# Hi Markdown

**Edit the formatted page. Keep the Markdown file.**

Edit a table cell, check off a task, or change a heading right on the page. Hi Markdown is free and open source, with no in-app purchases, on Mac, iPad, and iPhone.

**[Get on the App Store](https://apps.apple.com/app/id6840929017)** · **[Download Mac DMG](https://github.com/boyugou/HiMarkdown/releases/latest/download/Hi-Markdown.dmg)**<br>
Apple silicon · macOS 15 Sequoia or later · iOS and iPadOS 18 or later

[User guide](https://boyugou.github.io/HiMarkdown/docs/) · [Changelog](https://boyugou.github.io/HiMarkdown/changelog.html) · [Report an issue](https://github.com/boyugou/HiMarkdown/issues) · [Try the sample](Samples/tidepool-notebook.md)

</div>

![Hi Markdown on Mac editing a cell directly in the formatted Tidepool notebook.](docs/images/store-gallery/en-US/mac/01-edit.jpg)

[Mac gallery](docs/images/store-gallery/en-US/mac) · [iPhone gallery](docs/images/store-gallery/en-US/iphone) · [iPad gallery](docs/images/store-gallery/en-US/ipad)

## Write directly on the page

Click a table cell to edit it. Check off a task in place. Move the caret into emphasized text to see its delimiters. Headings, links, and lists stay formatted around the passage you’re editing.

<details>
<summary><strong>See the same notebook in Source Code Mode</strong></summary>

Press <kbd>⌘</kbd> + <kbd>/</kbd> on Mac to switch views. The table above is three columns of pipe-delimited text. The checked task is a literal `- [x]` in the file.

![The Tidepool notebook in Source Code Mode. Line numbers, heading markers, table pipes, and task-list markers are visible.](docs/images/store-gallery/en-US/mac/04-source.jpg)

</details>

## Take the notebook with you

On iPad, browse files beside the page and jump between sections with the outline. On iPhone, open a search match directly at the passage or check off a task as you go. Both read and write the same Markdown files as the Mac app.

<p align="center">
  <img src="docs/images/store-gallery/en-US/ipad/01-edit.jpg" width="72%" alt="The Tidepool notebook on iPad, with the file list beside a formatted table and checklist.">
  <img src="docs/images/store-gallery/en-US/iphone/01-edit.jpg" width="25%" alt="The same notebook on iPhone, with a table cell open for editing.">
</p>

## Features

| When you want to… | What you can do |
| --- | --- |
| Write technical notes | Typeset LaTeX math, render Mermaid diagrams, and highlight fenced code. [Markdown reference](docs/markdown-feature-reference.md) |
| Work through a long draft | Navigate by heading, search across a folder, or keep the current line centered in Typewriter Mode on Mac. [User guide](docs/user-guide.md) |
| Share a finished document | Export HTML, PDF, or EPUB. On Mac, you can also export a PNG. [Open a PDF exported by Hi Markdown](Samples/showcase.pdf) |

<details>
<summary>More about the editor and file format</summary>

### Syntax and Rendering

CommonMark paragraphs, headings, lists, blockquotes, and inline styles sit alongside tables, footnotes, callouts, front matter, and a table of contents. The [showcase document](Samples/showcase.md) contains examples you can edit.

### Editing

On Mac, press <kbd>⌘</kbd> + <kbd>⌥</kbd> + <kbd>T</kbd> to insert a table, use Tab to move between cells, or press <kbd>⌘</kbd> + Return to add a row. Typing Return in a prose paragraph starts the next paragraph.

### Workspace and Views

Open a file or folder on Mac, switch between documents in tabs, and use Quick Open to find a file by name. Focus Mode dims the surrounding text.

### File Reliability

The editor preserves the document’s line endings and encoding. Autosave, recovery drafts, and external-change detection help protect work in progress.

### Export

HTML exports carry their styles. PDF and EPUB exports include rendered math, and EPUB includes a heading-based table of contents.

</details>

## Install

**Mac.** Get it from the [Mac App Store](https://apps.apple.com/us/app/hi-markdown/id6840929017?platform=mac), or open the [disk image](https://github.com/boyugou/HiMarkdown/releases/latest/download/Hi-Markdown.dmg), drag **Hi Markdown** into **Applications**, and open it. With Homebrew, run `brew install --cask boyugou/tap/hi-markdown`. Checksums accompany each [release](https://github.com/boyugou/HiMarkdown/releases/latest).

**iPhone and iPad.** Install Hi Markdown from the App Store on iOS or iPadOS 18 or later. [App Store listing](https://apps.apple.com/app/id6840929017)

## Build and contribute

Run these commands from the repository root.

```sh
./script/build_and_run.sh
./script/mac_test.sh
```

For the SwiftPM executable, use `swift run`. The [contribution guide](CONTRIBUTING.md) covers XcodeGen, the iOS project, and the development workflow.

<details>
<summary>Platform scope, release checks, and performance benchmarks</summary>

## Status

The Mac app is available as a direct download. Both platforms have internal TestFlight builds. The [product specification](docs/spec/README.md) tracks supported and planned behavior.

**iPadOS and iOS, a full second surface.** The dedicated touch app lives in `Apps/iOS` and uses the shared renderer and shared edit calculators with UIKit. The Mac editor uses AppKit and SwiftUI.

## Non-goals

No watchOS, CarPlay, or tvOS app is planned. The supported editing platforms are Mac, iPad, and iPhone.

## Continuous Integration

The [CI workflow](.github/workflows/ci.yml) runs the Mac tests on macOS 15 and the newest system, the iOS tests on iPhone, iPad, and iOS 18, and checks App Store readiness. To stage and validate a local release bundle, run `./script/package_app.sh --check-bundle`. [Distribution guide](docs/distribution.md)

**Performance.** Hi Markdown is built in Swift for Apple platforms. The [Mac performance measurements](docs/performance.md) show the results for specific workloads. Run `./script/run_benchmarks.sh --list-plan` to inspect the workloads or `./script/run_benchmarks.sh` to run them. The benchmark suite measures parse, render, redundant render, load, save, search, scroll, input, input render, live input render, edit invalidation, render application, delete, statistics, selection render, return key, open, live input render end, and typing sweep paths using deterministic 1 MB, 5 MB, and 10 MB Markdown documents.

Use `./script/capture_benchmarks.sh` to save a report or `./script/capture_benchmarks.sh --dry-run` to inspect the configuration. For a single workload, run `./script/capture_benchmarks.sh --size "5 MB" --operation "Input Render"`. Reports record the Git commit, whether the working tree was clean, the toolchain, and the system configuration. [Performance measurements](docs/performance.md) · [Architecture](docs/architecture.md)

</details>

Free and open source under the [Apache License 2.0](LICENSE). [Attributions](NOTICE)

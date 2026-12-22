# Performance Benchmarks

Captured long-document benchmark numbers for Hi Markdown. Long-document
performance is a core product claim, so these are tracked to catch regressions.

## How to reproduce

```sh
./script/run_benchmarks.sh
```

The script builds and runs the release configuration (`--debug` exists, but its
numbers are not comparable). Or a single size/operation, e.g.:

```sh
./script/run_benchmarks.sh --size "5 MB" --operation "Input Render"
./script/run_benchmarks.sh --size "5 MB" --operation "Live Input Render"
./script/run_benchmarks.sh --size "10 MB" --operation "Typing Sweep"
./script/run_benchmarks.sh --size "10 MB" --operation "Render" --dry-run
```

Capture targeted logs with the same filters when comparing regressions over time:

```sh
./script/capture_benchmarks.sh --size "5 MB" --operation "Input Render"
./script/capture_benchmarks.sh --size "10 MB" --operation "Render" --dry-run
```

Each benchmark is an XCTest `measure` run (one warm-up plus five iterations)
against a deterministic fixture (`LargeMarkdownFixture`) containing headings,
prose, links, image spans, thematic breaks, quotes, lists, and fenced code
blocks. Set `HIMARKDOWN_CONTIGUOUS_LAYOUT=1` on the Typing Sweep to price the
layout manager's contiguous mode against the non-contiguous mode the editor runs.

For a sustained editing profile after cold layout, run:

```sh
HIMARKDOWN_PROFILE_EDITING=1 HIMARKDOWN_PROFILE_POSITION=0.95 HIMARKDOWN_PROFILE_SECONDS=30 \
  swift test -c release -j 4 --filter MarkdownEditingProfileTests
```

After `PROFILE_READY` appears, attach `sample` to the printed process ID. Compare
positions `0.02` and `0.95` to expose work that grows with the text before the
caret. `HIMARKDOWN_PROFILE_BYTES` changes the document size (default 1,048,576).
The workload alternates insertion and deletion inside a prose word, verifies
source fidelity and incremental parsing, and reports per-edit instructions and
CPU time. Sampling overhead affects wall time, so use the unprofiled benchmarks
for latency comparisons.

## Typing before formatted text on Mac (2026-12-22)

Release wall times for one typed character and its render, in a paragraph that
has strong text and inline code after the caret.

| Live Input Render | Before | After |
| ----------------- | -----: | ----: |
| 1 MB | 534 ms | 7 ms |
| 5 MB | 2.7 s | 28 ms |
| 10 MB | 5.4 s | 56 ms |

The text storage reported an edit after it had fixed attributes, which extends
the edited range to the end of the paragraph. The delimiters there then counted
as typed, and typed delimiters need a parse of the whole document. The editor now
reads the range before attributes are fixed, as the iPhone and iPad editor did.

The benchmark had missed this, because it changed the text storage directly. It
now types through the text view and its delegate, so its earlier numbers in this
file are not comparable. The typing sweep has a position before formatted text.

## Opening long documents (2026-12-22)

Release wall times on the machine described below, before and after the styling
passes began to write into `SegmentedAttributes`.

| Operation | Before | After |
| --------- | -----: | ----: |
| Open, 1 MB | 1.09 s | 0.51 s |
| Open, 5 MB | 10.5 s | 2.7 s |
| Open, 10 MB | not measured | 5.2 s |
| Render, 1 MB | 0.76 s | 0.47 s |
| Render Application, 1 MB | 0.33 s | 0.05 s |

`NSMutableAttributedString` keeps its runs in one array. A pass that adds runs in
the middle moves all later ones, so 57% of the time to open 5 MB went to moving
memory. A full render longer than one segment now keeps the runs of every 8,192
UTF-16 units apart and joins them once at the end. It also gives each paragraph
one style before the text storage would do so run by run. Opening now takes time
in proportion to the length. The reference tables further down predate this.

The table leaves out one step. A view that has drawn once has a layout manager,
and the text storage then also chooses a font for every character that the styled
font lacks. On each full render this adds 0.14 s for 2 million characters of
Latin text and 0.55 s for 1.2 million of Chinese. A document with an emoji on every
line is much slower: 6.6 s for 1.3 million characters. The step cannot be skipped,
because text without a font that covers it disappears.

To check a change to `SegmentedAttributes`, set its `segmentLength` to 16 and run
the whole test suite: almost every style then crosses a boundary.

## macOS storage measurements (2026-11-15)

Release measurements on an Apple M4 Pro (14 cores, 24 GB), macOS 27.2,
Xcode 27.2 / Swift 6.4.2. Baseline is `3355e324`, built in a separate checkout
on the same machine. CPU instructions are the primary comparison because other
jobs share the machine; wall times are observations, not latency guarantees.

| Operation, 1 MB | Baseline instructions | Current instructions | Reduction | Baseline / current wall time |
| --------------- | --------------------: | -------------------: | --------: | --------------------------: |
| Live Input Render | 233.6 M | 112.9 M | 52% | 17 / 7 ms |
| Open | 26.33 G | 23.44 G | 11% | 1.65 / 1.31 s |
| Render Application | 22.98 G | 7.07 G | 69% | 1.75 / 0.35 s |

`MarkdownTextStorage` applies a full presentation with one backing-store copy.
Identical UTF-16 source reports only an attribute edit, keeping parse versions
and pending edit ranges intact. Native attribute fixing is eager; individual-key
and effective-range queries go directly to the backing attributed string.
The end-of-document live input workload costs 159.3 M instructions and 10 ms.
Full attribute application at 5 / 10 MB costs 43.5 / 106.9 G instructions and
2.63 / 7.17 CPU seconds (2.76 / 7.13 wall seconds).

The same-machine typing sweep covers 240 jumps and 480 keystrokes. Disjoint
windows commit in separate storage editing sessions so native attribute fixing
never joins distant ranges into a document-sized update.

| 1 MB sweep, p50 / p90 / max | Baseline | Current |
| ------------------------- | -------: | ------: |
| Caret jump instructions, M | 329 / 498 / 527 | 228 / 259 / 283 |
| Keystroke instructions, M | 234 / 273 / 303 | 122 / 152 / 165 |
| Caret jump wall time, ms | 15.7 / 23.7 / 26.2 | 10.7 / 12.8 / 16.1 |
| Keystroke wall time, ms | 12.5 / 14.5 / 16.9 | 7.7 / 9.8 / 11.4 |

Both sweeps perform one initial full parse, 560 incremental parses (including
warm-up), and one full nested-span scan.

Render Application measures installing already-rendered attributes, excluding
parsing and attribute generation. The latter still dominates opening very large
documents; the full-apply improvement is not an equivalent speedup for the entire
open operation. The broader tables below are a reference baseline on a different
host and do not include this storage change.

## Emphasis parser follow-up (2026-11-15)

On the same M4 Pro, replacing the separate emphasis regex passes with one
delimiter-run parser lowers the 1 MB parse from 3.186 G to 2.753 G instructions
(14%), and from 148 to 128 ms wall time, versus `ebebcd2b`. At 5 / 10 MB the
parser uses 13.716 / 27.454 G instructions and 641 / 1285 ms. The corrected
adjacent and nested emphasis behavior resolves 44 tracked CommonMark examples.

The 1 MB live edit remains 113.9 M instructions / 7 ms. In the typing sweep,
keystroke p50 / p90 / max instructions are 122.4 / 152.1 / 164.0 M and CPU time
is 7.72 / 9.77 / 10.93 ms; caret jumps use 229.4 / 259.2 / 283.3 M instructions.
Those costs match the storage baseline above. Wall-time keystrokes are
7.76 / 9.90 / 93.64 ms: a single wall-time outlier remains in this run despite
the stable CPU and instruction tail, so these measurements do not establish
a maximum interactive latency. The load average was 17.35 at the end of the run.
The sweep retains one full parse, 560 incremental parses, and one nested scan.

## Viewport and canvas layout follow-up (2026-11-15)

On the same M4 Pro, the scrollbar-width and canvas-magnification fixes retain
the instruction cost of `582cc0f5`. The 1 MB Live Input Render uses 114.4 M
instructions versus 113.9 M (less than 0.4% difference); observed wall time is
8 ms versus 7 ms. Scroll uses 2.383 G versus 2.389 G instructions, with wall
time of 152 versus 135 ms. Scroll samples include progressively populated
layout caches and have about 33% instruction-count relative standard deviation
in both runs; they do not measure steady-state frame latency.

The 240-jump / 480-keystroke sweep reports keystroke p50 / p90 / max of
121.3 / 151.8 / 164.1 M instructions and 8.48 / 10.49 / 11.80 ms CPU time
(8.51 / 10.53 / 11.88 ms wall time). Caret jumps use 227.3 / 258.6 / 283.0 M
instructions. The parse counters remain one full parse, 560 incremental parses,
and one nested scan. These results check editing and scrolling cost; physical
trackpad smoothness still needs live-device verification.

## Indexed local rendering and planning (2026-11-15)

Release measurements on the same M4 Pro, compared with `0c902112` on the same
machine. Local block/span styling, paragraph spacing, spell-check exclusions,
and reparse boundary checks share source-range indexes. Each index is rebuilt
once per parse and reused for caret-only renders. Prefix maximum ends retain
enclosing blocks/spans; the passes still apply their exact overlap rules.

| Live input workload | Baseline instructions | Indexed instructions | Reduction | Baseline / indexed wall time |
| ------------------- | --------------------: | -------------------: | --------: | ---------------------------: |
| 1 MB, middle | 114.4 M | 85.0 M | 26% | 8 / 6 ms |
| 1 MB, end | 158.8 M | 104.1 M | 34% | 11 / 8 ms |
| 5 MB, end | 728.8 M | 463.7 M | 36% | 73 / 38 ms |

The 1 MB sweep reports keystroke p50 / p90 / max instruction counts of
88.3 / 107.1 / 113.6 M, down from 121.3 / 151.8 / 164.1 M. Caret jumps use
212.9 / 228.0 / 229.4 M, down from 227.3 / 258.6 / 283.0 M. Parse counters stay
at one full parse, 560 incremental parses, and one full nested-span scan.

Keystroke CPU time is 7.46 / 9.52 / 16.66 ms and wall time is
7.48 / 13.37 / 85.11 ms. Caret CPU time is 10.88 / 13.56 / 16.53 ms and wall
time is 10.98 / 20.36 / 143.48 ms. The instruction reductions are consistent,
but the shared machine's wall-time outliers do not establish a latency ceiling.
Index construction and several global-context scans still scale with document
size; this change does not make an entire keystroke constant-time.

The sustained profile at 2% / 95% uses median 91.7 / 105.5 M instructions,
versus 99.9 / 161.7 M before indexing. CPU medians are 5.76 / 7.11 ms,
versus 6.42 / 10.51 ms. The two paragraph-spacing scans and spell-check scan
together account for about 0.1% of sampled main-thread stacks at 95%, down from
12.2%. Index construction accounts for 0.8%. The prefix delimiter scan and
native attribute application remain measurable costs; sampling proportions are
diagnostic and are not a separate latency benchmark.

## macOS table cell typing (2026-11-15)

The cell alignment and keyboard changes were checked against `44842fc0` in
release using the same native field-editor workload: 100 insert/delete pairs
inside a wrapped cell, with five measured iterations after warm-up. Run it with:

```sh
HIMARKDOWN_RUN_BENCHMARKS=1 swift test -c release -j 4 -Xswiftc -enable-testing --filter MarkdownTableCellPerformanceTests
```

Two runs measured 46–49 ms and 797–802 M instructions for all 200 edits before
the change, versus 14–15 ms and 223–229 M afterward. The new alignment work stays
within the active cell. This is a narrow regression check: removing the native
field's extra padding also changes wrap geometry, so the result is specific to
this fixture. It does not measure document parsing, grid rasterization on
commit, on-screen frame latency, or general document typing speed.

## Table word wrapping (2026-11-15)

Compared with `ef796197`, keeping words whole adds measurable native layout
work. The same 200-edit cell benchmark rises from 224 M to 265–267 M
instructions, with CPU time from 17 to 19 ms for the whole batch. Observed wall
time is 14 ms before and 16–22 ms afterward; the slower run has high variance.

`MarkdownTableWrappingTests.testTableRasterizationBenchmark` rebuilds ten
uncached table images with 12 data rows and three columns per iteration, with
five measured iterations. Instructions rise from 1.119 G to 1.196–1.209 G, and CPU time from
63 ms to 71–81 ms per ten images. Wall time ranges from 62 ms before to
70–127 ms afterward on the shared machine. Word wrapping also changes row
geometry, so this includes the cost of the resulting image, not just choosing
line breaks. These small absolute costs are the tradeoff for readable wrapping;
this change is not a speed improvement. The benchmarks exclude full-document
rendering and on-screen interaction latency.

## iOS table cell input (2026-11-15)

`MarkdownTableCellMultilineTests.testNativeCellTypingBenchmark` measures 100
native insert/delete pairs in a windowed table cell, forcing layout after each
operation. It runs one warm-up batch and five measured batches in an iOS 26.5
iPhone simulator, with a Release build and `ENABLE_TESTABILITY=YES`.

Against `67da58d2`, the wrapping `UITextView` uses 355 M instructions per
200-operation batch, compared with 3.087 G for the single-line `UITextField`
(about 88% fewer). CPU time is 30 ms versus 226 ms; observed wall time is 29 ms
versus 222 ms. Instruction variation is below 0.1% in each run. Shared-machine
load differs, so wall time is supporting evidence rather than a general speed
claim. This fixture measures native cell input and layout; it excludes commit,
whole-document rendering, persistence, and on-screen keyboard latency.

## iOS reading viewport changes (2026-11-15)

`MarkdownEditorTypingBenchmarkTests.testReadingViewportResizeCosts` uses a
Release iOS 26.5 iPhone simulator controller and forces native layout through
the document end after each resize. It excludes on-screen compositing, keyboard
input, and file IO. One warm-up pair precedes five measured pairs; the table
reports the sample at the median instruction count, with its thread CPU time.

| Case | Document | `870ea2e2` CPU / instructions | `d09845a4` CPU / instructions |
| --- | ---: | ---: | ---: |
| Outer width 900 / 1050pt, text column stays 760pt | 100 KB | 76 ms / 1.079 G | 57 ms / 0.851 G |
| Outer width 900 / 1050pt, text column stays 760pt | 1 MB | 641 ms / 10.089 G | 482 ms / 7.950 G |
| Width 390 / 620pt, text must rewrap | 100 KB | 58 ms / 0.849 G | 150 ms / 2.749 G |
| Width 390 / 620pt, text must rewrap | 1 MB | 522 ms / 8.437 G | 3110 ms / 55.599 G |

Skipping redundant controller callbacks reduces centered-column instructions
by about 21%. Height-only changes remain below 0.03 ms / 0.21 M instructions.
The narrow-width baseline is **incorrect**: it rewraps native prose but leaves
table and image presentation at the old width. Correct block reflow adds a
whole-document render and apply, exposing a remaining long-document bottleneck.
These are complete-layout costs, not measured rotation animation latency.
Source-byte, reading-position, composition, and native rotation regressions
cover the behavior separately from this opt-in benchmark.

## iOS restyling and typing (2026-11-29)

The same 1 MB Markdown fixture ran before and after the change in a Release
build on the iPhone 17 Pro simulator, iOS 26.5, Xcode 27.2. The baseline uses
the production editor from `d09845a4`. Both versions use UIKit's native text
storage. The updated editor writes only attributes during a redraw and compares
source snapshots by their literal contents. A caret jump applies the styles in
the regions around the old and new selections.

| Operation | Before, CPU ms / G instructions | After, CPU ms / G instructions |
| --- | ---: | ---: |
| First controller render | 1,528 / 25.87 | 1,494 / 24.56 |
| Synchronous work for one insertion or deletion | 777 / 15.05 | 480 / 10.23 |
| Deferred render after the edit | 3,008 / 43.75 | 974 / 15.54 |
| Rewrap between 390 and 620 pt, layout through document end | 3,698 / 54.53 | 1,694 / 26.00 |
| Resize with a fixed 760 pt text column | 606 / 7.93 | 598 / 7.88 |

`testReadingResizeStageCosts` also times each stage with a warm parse. The
main reduction is in attribute application, from 1,955 ms / 27.05 G to
204 ms / 3.33 G. Style generation took 754 ms / 9.79 G before and
639 ms / 9.63 G after. Forced native layout took 817 ms / 10.71 G before
and 785 ms / 10.68 G after. These stages have independent medians.

Each resize case warms up with one width pair and measures five more pairs.
The typing sweep measures opening once, then six insert/delete pairs. Each
median is selected by process instructions retired and reported with the
corresponding main-thread CPU time. The host was shared. This fixture
measures editor work and excludes file I/O, keyboard event delivery, on-screen
compositing, and rotation animation.

### Incremental input parsing

The same Release typing fixture also compares the attribute-only editor at
`d74ee9d0` with native character edits feeding the shared incremental parser.
At 1 MB, synchronous input fell from **480 ms / 10.23 G** to **46 ms / 0.97 G**.
At 100 KB it fell from 51 ms / 1.03 G to 5 ms / 0.10 G. The formatting
toolbar queries the new parse on the selection callback. The deferred renderer
then reuses both the parse and its nested spans.

The 1 MB first render took 1,209 ms / 23.41 G. The deferred render after an
edit still took 745 ms / 12.93 G (previously 974 ms / 15.54 G). It generates
and applies styles across the document. Typing inside a long paragraph,
pasting multiple lines and editing structural delimiters can require more
work than the ordinary prose edit measured here.

In a separate six-second main-thread sample during the 1 MB opening and
typing sequence, 1,244 of 1,918 samples were in style generation and 502 in
writing attributes to native text storage. Parse resolution accounted for
135 samples. This includes the first render and both insertions and deletions.

Reusing the live parse between native edits for toolbar and render lookups further
reduced synchronous input to **36.5 ms / 0.704 G at 1 MB** and **4.3 ms /
0.077 G at 100 KB**. The 1 MB deferred render took 733 ms / 12.36 G, the first
render 1,221 ms / 22.41 G, and the 390/620 pt complete rewrap 1,398 ms /
23.13 G. Pasting identical characters can still replace their attributes, so
each native character edit invalidates the displayed styles.

### Local iOS style updates

The Release iPhone 17 Pro simulator typing sweep compares the whole-document
style pass at `e4b7721e` with generating and applying styles in the affected
paragraphs. Both runs use the same fixture, six insert/delete pairs and the
instruction-sorted median described above.

| File size | Deferred styles before (CPU / instructions) | Deferred styles after (CPU / instructions) |
| --- | ---: | ---: |
| 20 KB | 14.2 ms / 226.3 M | 0.4 ms / 5.5 M |
| 100 KB | 57.8 ms / 974.5 M | 0.5 ms / 8.6 M |
| 500 KB | 323.7 ms / 5,289.2 M | 3.4 ms / 61.3 M |
| 1 MB | 733.3 ms / 12,363.8 M | 4.7 ms / 79.0 M |

At 1 MB the synchronous keystroke took 35.3 ms / 744.2 M instructions,
compared with 36.5 ms / 704.1 M. The first render took 1,179 ms / 22.87 G.
The change primarily affects the work after typing. Local windows carry the
previous selection through edits and refresh rendered contents links when
headings move. The full style pass still handles whole-document reparses,
changes to global definitions, viewport rewraps, and theme changes.

### Synchronous iOS input and document updates

The Release iPhone 17 Pro simulator sweep edits the middle of an open document
through the text view delegate, TextKit character storage and selection
callbacks. These are main-thread CPU times and process instructions for six
insert/backspace pairs, with the median selected by instruction count. The
baseline is `6a45b672`, compared with `ad0de8ee`.

| File size | Synchronous input before | Synchronous input after |
| --- | ---: | ---: |
| 20 KB | 1.3 ms / 20.6 M | 0.5 ms / 7.9 M |
| 100 KB | 4.5 ms / 76.8 M | 0.9 ms / 13.6 M |
| 500 KB | 21.7 ms / 393.7 M | 4.6 ms / 78.3 M |
| 1 MB | 43.2 ms / 743.1 M | 6.8 ms / 112.3 M |

At 1 MB, sampling showed repeated whole-string comparisons in the selection
callback and backspace command. The live editor now reuses a parse by TextKit
character revision. An edit inside an open storage transaction still gets a
parse of its exact snapshot. After an incremental parse, only spans within
the reparsed lines need checking for embedded newlines. The separately timed
deferred render used 79.7 M instructions (baseline 80.5 M), and the first
render still took 1.19 s / 22.82 G. A repeat with the indexed typing-context lookup
measured 7.4 ms / 111.8 M for synchronous input and 4.6 ms / 79.7 M for deferred styles.

`MarkdownEditorTypingBenchmarkTests.testSynchronousTypingStages` also loads
the document host and measures its dirty-state notification. An inserted or
deleted character used to take about 3.0–3.2 ms / 65 M in that callback.
Checking lengths in the strings' native encoding before comparing contents
reduced it to 0.13–0.15 ms / 0.61 M. Native character storage and setting the
new selection now take about 3 ms each. The benchmark excludes keyboard
event delivery, on-disk autosave and screen presentation.

### Caret movement with the iPad outline open

With 800 headings in a document, moving the caret within one paragraph used
to extract every heading and submit a new sidebar snapshot on each move.
The editor now builds the outline on demand for each parse and uses a binary
search to find the current heading. Each pane updates its rows when the
headings change.

On an iPad Pro 11-inch (M5) simulator running iPadOS 26.5, 40 caret moves
with an explicit outline refresh took 295 ms of main-thread CPU time before
the change and 0.92 ms after it. These are Release builds and the median of
five batches by retired instruction count. Run
`MarkdownEditorTypingBenchmarkTests/testCaretMovementWithVisibleOutline`
with the benchmark environment described above to repeat the measurement.

### VoiceOver navigation on iOS

On an iPhone 17 Pro simulator running iOS 26.5, a Release build navigated an
open document with 200 headings and 200 links. Each batch alternated between
UIKit's Headings and Links rotor callbacks for 24 searches.

| Main-thread CPU time per batch | Before | After |
| --- | ---: | ---: |
| First navigation after opening | 119.72 ms | 0.088 ms |
| Repeated navigation | 115.94 ms | 0.035 ms |

The editor builds a position index on the first search and reuses it until
the text or syntax settings change. The repeated result is the median of
three batches by retired instruction count. This measures target lookup and
excludes speech playback. Run
`MarkdownEditorTypingBenchmarkTests/testVoiceOverHeadingAndLinkNavigation`
using the Release benchmark settings above.

### My Files body search on iOS

A folder search for a phrase on the last line of a 666,023-byte Markdown file
took 26.0 ms on the baseline and 5.7 ms after reusing the first match to extract
its preview. The file has 9,002 lines of mixed Chinese, English, and emoji.
These are median wall times for five warm searches on an iPhone 17 Pro simulator
running iOS 26.5 in Release. The measurement includes directory enumeration,
file reads, decoding, matching, and snippet creation. Run
`MyFilesSearchEngineTests/testSearchNearTheEndOfALongFileBenchmark` with
the opt-in benchmark environment above.

### First styled document load on iOS

Five fresh document and editor instances opened local files on the iPhone 17 Pro
simulator (iOS 26.5, Xcode 27.2, Release). The benchmark times the coordinated
file read separately, then assigns the decoded source to the hosted editor.
The table shows median main-thread CPU time and process instructions for that
assignment. The baseline is `398daa4a`.

| 1 MB Markdown fixture | Before | After |
| --- | ---: | ---: |
| English prose, links, lists and fenced code | 1,411 ms / 23.33 G | 743 ms / 12.62 G |
| Chinese and English, emoji, decomposed accents and repeated tables | 1,715 ms / 28.12 G | 1,190 ms / 21.62 G |

An empty editor now parses the incoming UTF-8 source and installs the styled
document in one TextKit character transaction. Table-free lines bypass table
classification, and table rendering reuses measurements from raster creation.
The repeated-table fixture benefits from bitmap cache hits. After installation,
layout of the first 390 × 800 pt viewport took 0.2 ms in both runs. The benchmark
covers a hosted editor and excludes app startup and screen presentation. Run
`testOpeningDocumentCosts` and `testOpeningMixedScriptDocumentCosts` with
`TEST_RUNNER_HIMARKDOWN_RUN_BENCHMARKS=1` in the iOS Release test scheme.

On the iPad Pro 11-inch (M5) simulator, five Release samples per fixture
compared the shared parser with commit `d9729bca`. The editor reuses inline
matches for primary and nested styling. Wrapped spans map back to the file
using one UTF-16 offset pair per line. The same synchronous source assignment
produced these median costs.

| 1 MB Markdown fixture | Baseline CPU / instructions | Updated CPU / instructions |
| --- | ---: | ---: |
| English prose | 685 ms / 12.57 G | 655 ms / 11.30 G |
| Chinese and English with tables | 1,094 ms / 21.74 G | 826 ms / 16.14 G |

The browser opens a file with `UIDocument` and prepares its parse away from the
main thread. UIKit installs the styled text and reuses its parse for the first
edit. `testOpeningFromBrowserToEditableDocument` measures from the hosted
editor's `viewWillAppear` until the styled document is editable. In paired
runs on the same iPad simulator, the mixed fixture took 1,158 ms elapsed and
1,154 ms of main-thread CPU at `d9729bca`, and 844 ms elapsed and 630 ms of
main-thread CPU with background preparation and the shared scans. Each value
is the median of five fresh editors opening the same local file.

### Opening and saving files with native line endings

The file services scan UTF-8 for CR and LF. They reuse the existing string when
its line endings already match the requested style and copy untouched byte runs
when a conversion is needed. On the same iPhone, the median coordinated read
of the English fixture fell from 21.4 to 5.3 ms and the mixed-script fixture
from 29.7 to 5.6 ms. Both files use LF.

`MarkdownEditorTypingBenchmarkTests.testSavingDocumentCosts` opens a local 1 MB
file, makes five successive edits, and times each coordinated overwrite through
`UIDocument`. It checks the file's bytes after each write, outside the timing.
On the iPad Pro 11-inch (M5) simulator, median elapsed time fell from 21.9 to
8.3 ms for UTF-8 with LF and from 23.9 to 6.5 ms with CRLF. Local filesystem
and simulator load contribute to these timings.

On macOS, `MarkdownPerformanceBenchmarks.testSaveEditedOneMegabyteBenchmark`
loads a 1 MB document and alternates two edits through the file service. Each
save reads the previous file for conflict detection and writes the new contents
atomically. Across five Release samples, mean elapsed time fell from 39.5 to
1.9 ms, and retired instructions from 960 M to 29 M. The separate first-save
benchmark measured 23.0 to 1.4 ms. Both use UTF-8 with LF on the local volume.

### iOS viewport drawing

`MarkdownEditorTypingBenchmarkTests.testReadingOverlayDrawCosts` draws each
decoration into a 390 × 800 pt bitmap on the Release iPhone 17 Pro simulator.
The editor has already laid out the 1 MB document. Each figure is the median
of five draws after warm-up, selected by retired instructions.

| Decoration | Whole-document traversal (CPU / instructions) | Viewport traversal (CPU / instructions) |
| --- | ---: | ---: |
| Inline code backgrounds | 63.9 ms / 1,346.7 M | 0.2 ms / 2.5 M |
| List bullets | 71.8 ms / 1,537.7 M | 0.2 ms / 2.0 M |
| Code panels | 30.9 ms / 570.9 M | 0.3 ms / 2.9 M |
| Blockquote bars | 31.6 ms / 701.8 M | 0.2 ms / 1.8 M |

The viewport path finds the visible source range through TextKit. At its
edges, drawing recovers complete attribute runs to position panels and their
labels. These measurements isolate four drawing passes and exclude native
text, initial layout, scrolling animations and screen compositing.

## Reference baseline environment

- Machine: Apple silicon (arm64), 8 cores, 16 GB, shared with other build and
  test jobs (load average between 3 and 37 during these runs).
- macOS 27.2, Xcode 27.1, Apple Swift 6.4, release configuration.
- Times are thread CPU seconds of one run; they stretch under load. Instructions
  retired (billions, G, or millions, M) do not, so compare runs by those: a run
  that only changes the machine's load changes the time by up to 2x and the
  instruction count by nothing measurable.

## Reference whole-document operations

CPU seconds, with instructions retired in billions in parentheses. Lower is better.

| Operation | 1 MB | 5 MB | 10 MB |
| --------- | ---: | ---: | ----: |
| Parse | 0.21 (3.2) | 1.46 (16.2) | 2.13 (32.3) |
| Render (attributed string) | 1.39 (16.7) | 12.9 (144) | 37.4 (439) |
| Input Render (full render after a synthetic insertion) | 2.14 (16.8) | 16.5 (145) | 37.4 (439) |
| Render Application (full apply to the text storage) | 3.19 (23.0) | 93.1 (569) | 225 (2260) |
| Open (fresh container to first styled paint) | 2.82 (26.4) | 15.4 (193) | 43.0 (537) |
| Statistics (full status computation, debounced in-app) | 0.59 (6.6) | 3.33 (32.9) | 4.59 (65.2) |
| Scroll | 0.23 (2.3) | 2.06 (15.7) | 3.79 (42.6) |
| Save | 0.036 (0.56) | 0.145 (2.8) | 0.265 (5.5) |
| Load (read and decode) | 0.006 (0.06) | 0.019 (0.26) | 0.036 (0.52) |

Parse and Statistics scale linearly (5 MB is 5.0x the 1 MB instruction count,
10 MB is 10x). In these older figures Render and Render Application grow faster
than the document, see "Opening long documents". Render Application is the pessimistic full apply, paid on open and by an
edit that cannot be spliced (typing inside a fence marker, say), never by an
ordinary keystroke. Scroll's run-to-run spread is 36% to 88%.

## Reference per-keystroke operations

| Operation | 1 MB | 5 MB | 10 MB |
| --------- | ---: | ---: | ----: |
| Live Input Render (edit, windowed re-render) | 0.030 (0.24) | 0.086 (1.04) | 0.103 (1.27) |
| Live Input Render End (same edit at the document's end) | 0.041 (0.33) | 0.117 (1.57) | 0.230 (3.13) |
| Selection Render (caret move, arrow-key path) | 0.014 (0.19) | 0.061 (0.71) | 0.092 (1.37) |
| Return Key (edit derivation, caret at the end) | 0.019 (0.32) | 0.111 (1.56) | 0.161 (3.11) |
| Edit Invalidation (plan the reparse window) | 0.001 (0.01) | 0.003 (0.02) | 0.009 (0.10) |

Redundant Render, Search, Delete, and Input stay under a millisecond at every size.

## Typing sweep methodology and reference baseline

`Typing Sweep` visits about 40 positions spread across the document (inside
words of paragraphs, quotes, list items, and prose directly after a fenced
block). At each it moves the caret there, then types one character and deletes
it, after one untimed pass that lets the layout manager lay the document out.
It prints the distribution (p50, p90, max) of thread CPU time, wall time, and
instructions retired for the caret jumps and for the keystrokes separately, and
the slowest rows. A single mid-document edit can sit on the fast path while other
positions fall back to a full parse, and a caret jump across the document is a
different cost from a keystroke; the sweep exposes both.
`MarkdownTypingSweepTests` pins the structural half in `swift test`: ordinary
typing across a 150 KB document never re-parses the whole document and never
rescans nested spans over it.

| Document | Caret jump p50 / p90 / max | Keystroke p50 / p90 / max |
| -------- | -------------------------: | ------------------------: |
| 1 MB | 28 / 39 / 54 ms (331 / 503 / 531 M) | 20 / 29 / 41 ms (236 / 272 / 306 M) |
| 5 MB | 133 / 237 / 307 ms (1381 / 2631 / 2784 M) | 79 / 109 / 243 ms (723 / 885 / 2102 M) |
| 10 MB | 277 / 523 / 629 ms (2678 / 5178 / 5468 M) | 166 / 219 / 319 ms (1319 / 1646 / 2269 M) |

These times were taken at a load average of 14 to 37; the same 1 MB sweep at a
load of 3 takes 16 ms at the keystroke median and 21 ms at the jump median.

A steady keystroke at one place in the 1 MB document costs 103 million
instructions near the start, 163 in the middle, and 195 at 95% of the text: a
fixed part (slice parse, windowed render, apply) plus a part that grows with the
text before the caret. The non-contiguous layout the editor runs matters most
for far caret moves: with the layout manager's contiguous mode a far jump at
1 MB costs up to 11 billion instructions (1.4 s) and a keystroke 717 million at the median.

## iOS editor reference typing sweep

`MarkdownEditorTypingBenchmarkTests` (opt-in: `TEST_RUNNER_HIMARKDOWN_RUN_BENCHMARKS=1`, Release,
`ENABLE_TESTABILITY=YES`, iPhone simulator). Open is the controller's first render of the fixture.
Keystroke sync is the delegate path for one typed character and one deletion (the gates, the text
edit, and the change and selection callbacks); the debounced render that follows is measured
separately. Opening is a single measurement. Each typing and rendering cell uses the median
by instruction count across six insert/delete pairs, in milliseconds and millions of instructions.
The machine was at a load average of 25 to 55 during the run, so compare instructions.

| Document | Open | Keystroke sync | Debounced render |
| -------- | ---: | -------------: | ---------------: |
| 20 KB  | 66 ms (707 M)     | 27 ms (354 M)       | 33 ms (354 M)       |
| 100 KB | 253 ms (2856 M)   | 139 ms (1752 M)     | 168 ms (1848 M)     |
| 500 KB | 1240 ms (14274 M) | 642 ms (8720 M)     | 1415 ms (15132 M)   |
| 1 MB   | 2570 ms (30303 M) | 990 ms (17420 M)    | 3297 ms (45675 M)   |

The figures above predate native attribute-only restyling. The same fixture also
measures incremental input parsing and paragraph-scoped styling on a later
toolchain. See [Local iOS style updates](#local-ios-style-updates).

## Methodology notes

Parsing stays linear because span post-filtering runs a location-ordered
sweep (`O(n log n)`) rather than a pairwise comparison, reference-definition
parsing is restricted to `.referenceDefinition` blocks, and block/span range
membership queries route through `MarkdownRangeOverlapIndex`, an
`O(log n)`-per-query sorted overlap index, instead of linear scans.

`Input Render` is a pessimistic full-document render after a synthetic insertion;
`Live Input Render` is the representative typing-path benchmark. It edits the
`MarkdownTextViewContainer` text storage, records the affected source range, and
applies the same incremental render path used by the app. Interactive editing
should be judged from the live benchmark and the typing sweep, not from
full-document parse and render numbers. `Live Input Render End` runs the same
workload with the edit at the document's end, where linear pre-window walks are
maximal; `Selection Render`, `Return Key`, `Statistics`, and `Open` cover the
keystroke-adjacent paths the container-driven workloads miss (cursor movement,
the Return edit derivation with its open-fence/math prefix scans, the debounced
status computation, and open-to-first-styled-paint).

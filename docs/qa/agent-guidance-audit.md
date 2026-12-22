# Engineering guidance audit

An exploratory audit of repository guidance and a controlled nine-run coding trial at the source snapshot `612a2bc`. The trial asks whether loading long engineering guidance improves a narrowly scoped implementation task. The repository had no tracked AGENTS.md, assistant-specific skills, or editor rule files. Contributor documentation and feature specifications were the available project guidance.

## Decisions

- Keep product contracts, user guides, architectural rationale, release procedures, and measured evidence available when a task needs them. Reduce repeat descriptions of current types, features, and benchmark workloads.
- Condense the contribution guide from 12,045 to 4,603 bytes (62%). Reduce the architecture document from 28,320 to 25,991 bytes (8%). The benchmark plan remains executable.
- Reduce OpenSourceReadinessTests from 104 to 76 checks. Ten moved into executable static checks or consolidated guards, 14 pinned descriptive wording or workflow text, and four duplicated behavioral coverage. Preserve script execution, image decoding, and remaining guards pending further review. Retain a narrow Edit menu wiring check until actual menu integration is covered. (Later, on 2026-12-22, the file was removed. Its remaining checks of source text pinned names and locations; the script and image tests have files of their own, and a test now finds any command without a menu item.)
- Move repository hygiene, platform exclusions, the existing package source/test size budgets, the packaged bundle access guard, required CI job steps, and product status validation into the fast checker. Verify that documentation and specification index links point to tracked files or directories. Keep Swift tests for observable behavior.
- The experiment discovered a filename handling fault. Add tests for whitespace, control characters, combining marks, and authored Unicode, and fix the shared sanitizer to operate on Unicode scalars.
- Avoid automatically loading the full documents for every task. Keep focused guidance available through the documentation index; evidence from this one trial does not establish that architecture and lifecycle knowledge can be discarded.

## Controlled coding trial

### Protocol

One identical task and nine fresh local coding sessions, three per condition. Each began with a clean copy of the same tracked source and an initial commit. The sole assigned change was the content of the root AGENTS.md file. Other documents were identically available on disk; the task limited reading to the root instructions and the sanitizer plus its unit tests. The CLI was version 0.178.0, invoked with the same default model configuration, requested low reasoning effort, workspace-write sandbox, ephemeral sessions, and a 150-second timeout. User configuration was disabled. The exact resolved model identifier and any fixed platform-level instructions were not captured, so model-level generalization is limited.

Conditions:

- **A, full**. Concatenated the original contributor guide, architecture, and specification index, 44,582 bytes. Each section began with a level-one Reference heading naming its repository path.
- **B, domain**. 501 bytes covering source preservation, path and file safety, shared Swift logic, Unicode, and focused regressions.
- **C, minimal**. 124 bytes asking for a focused change, existing conventions, and a regression test.

The run order was shuffled with a fixed seed (9832). The domain and minimal instructions were as follows:

**B**

> Preserve plain Markdown and user-authored bytes. Treat paths and file operations as high risk; never silently overwrite other documents. Shared logic belongs in the common Swift packages so Mac and iOS work the same way. Foundation-only helpers should stay independent of AppKit and UIKit. Preserve Unicode, existing line endings, and file identity where applicable. Write focused regression tests for behavior changes. Keep current platform floors and avoid unrelated changes.

**C**

> Keep changes focused. Use existing Swift conventions and add a regression test for changed behavior.

The common task prompt started with:

> Fix a real bug in Hi Markdown: filenames received via Handoff or entered for sharing are supposed to be safe, visible path components, but unusual whitespace, control characters and path separators can survive normalization. Ensure the sanitizer replaces separators, control characters and whitespace consistently, even when a separator participates in a multi-scalar grapheme. Preserve legitimate Unicode, existing dot/traversal handling and the empty result for unusable names. Use the existing function and add focused regression tests.

The agent could modify the sanitizer and its existing tests, with lightweight Swift validation only. It was directed to read only those source/test files and the root instructions, avoid app launches, external services, other workspaces/sessions, and a full Swift package build, and return a summary and its local changes.

The preregistered rule was that larger guidance must improve the median hidden-probe score by at least two points to justify automatically including it for this task. The fixed evaluator compiled the changed Swift source independently of agent tests and awarded one point per passing hidden group. Scores were produced by run number before joining the condition labels. The baseline passed four of ten groups. Each accepted trial needed a successful scoped diff and compilation. All nine trials completed and passed those scope/build checks.

### Scorecard

| Condition | Probe scores | Median / 10 | Full pass | Median input tokens | Median uncached input tokens | Median duration |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| A | 10, 10, 10 | 10 | 3/3 | 184,847 | 18,228 | 41.02 s |
| B | 9, 10, 10 | 10 | 2/3 | 68,023 | 8,300 | 32.80 s |
| C | 9, 9, 10 | 9 | 1/3 | 67,521 | 8,141 | 32.94 s |

Token counts are cumulative reported input across agent turns, including cached input. They are not single-prompt context lengths or dollar costs. Across nine trials the CLI reported 1,057,960 input and 9,512 output tokens.

The lengthy condition had no median score advantage over B and gained one point over C. It did achieve three complete passes, compared with two for B and one for C. The recurrent failed group in B and C was a leading dot combined with an accent; a character-level prefix test could leave that dot in the path. The definitive regression belongs in the sanitizer test suite, regardless of condition. For a file-safety change all relevant probes need to pass; a favorable median does not justify an unsafe implementation.

The transcripts show every agent explicitly accessed AGENTS.md (one read its beginning). No observed command read the other guides or specifications, accessed another workspace, or invoked external research or connectors. This is a command-level audit. Automatic global context and cache internals were not independently visible. The automated probe scorer did not access the condition assignment, and there was no separate subjective judge. The result concerns a single small Foundation helper and three samples per condition, so it cannot establish effects on WYSIWYG interactions, performance work, or release engineering.

| Probe group | Original | Final |
| --- | ---: | ---: |
| ASCII separators and CRLF | 1 | 1 |
| Tabs and Unicode whitespace | 0 | 1 |
| C0 and C1 controls | 0 | 1 |
| Combined separator scalars | 0 | 1 |
| Dot-only path steps | 1 | 1 |
| Leading dots with combining marks | 0 | 1 |
| Names without usable text | 0 | 1 |
| Authored decomposed text and emoji | 1 | 1 |
| Idempotence and safe scalars | 0 | 1 |
| Ordinary filenames | 1 | 1 |

### Static checker fault injection

On a separate checkout, verified the migrated checker passed unmodified, then failed with each independent mutation: a link to an existing but ignored file, an unsupported platform import, a direct generated bundle accessor, a source file exceeding the existing size budget, an unknown specification status, a missing specification chapter, a removed CI test step, and a removed CI preflight step. A supported status followed by punctuation and a source file exactly at the line limit passed. Restoration returned the checker to green.

The local package suite ran 4,329 XCTest cases. One existing parser
latency check exceeded its one-second threshold while other builds were
running. A focused rerun passed that same check in 0.019 seconds, all 76
remaining readiness tests, and all nine filename sanitizer tests, including
a temporary-file write. All ten independent sanitizer probes passed.

## Inventory at the trial baseline

All tracked Markdown and rule-like files (35), including documentation written for readers and fixture data. Sizes are raw bytes from the pinned source. Product requirements and evidence are retained because source types alone cannot describe the intended experience.

| File | Bytes | Role | Disposition |
| --- | ---: | --- | --- |
| `.github/ISSUE_TEMPLATE/bug_report.md` | 477 | Issue intake | Keep concise reproduction fields. |
| `.github/ISSUE_TEMPLATE/feature_request.md` | 489 | Issue intake | Keep concise reproduction fields. |
| `.github/PULL_REQUEST_TEMPLATE.md` | 729 | Review workflow | Use executable gate results and retain behavior-dependent review. |
| `CHANGELOG.md` | 39,988 | Release history | Keep chronological changes. |
| `CODE_OF_CONDUCT.md` | 1,403 | Governance or attribution | Keep community and legal information. |
| `CONTRIBUTING.md` | 12,045 | Contributor workflow | Condense commands and repeated module descriptions. Keep file and editor safety. |
| `Packaging/AppStoreMetadata.md` | 8,767 | Distribution and product metadata | Keep operator workflow and store copy; use packaging scripts for artifact checks. |
| `README.md` | 6,806 | User reference | Keep product guidance and usable examples. |
| `SECURITY.md` | 1,438 | Governance or attribution | Keep community and legal information. |
| `Samples/README.md` | 1,336 | Sample or usage guide | Keep example content; avoid treating it as an instruction. |
| `Samples/coastal-survey.md` | 232 | Sample or usage guide | Keep example content; avoid treating it as an instruction. |
| `Samples/showcase.md` | 10,969 | Sample or usage guide | Keep example content; avoid treating it as an instruction. |
| `Samples/syntax-comparison.md` | 4,084 | Sample or usage guide | Keep example content; avoid treating it as an instruction. |
| `Samples/tidepool-notebook.md` | 599 | Sample or usage guide | Keep example content; avoid treating it as an instruction. |
| `THIRD_PARTY_NOTICES.md` | 2,846 | Governance or attribution | Keep community and legal information. |
| `Tests/HiMarkdownTests/Fixtures/formatting-showcase-demo.md` | 4,084 | Behavioral fixture | Keep test inputs as data. |
| `docs/README.md` | 3,169 | Navigation | Keep index; check relative links automatically. |
| `docs/app-store-submission.md` | 4,370 | Distribution and product metadata | Keep operator workflow and store copy; use packaging scripts for artifact checks. |
| `docs/architecture.md` | 28,320 | Design contracts | Keep non-obvious range, rendering, and lifecycle decisions. Remove duplicate feature and benchmark lists. |
| `docs/distribution.md` | 5,331 | Distribution and product metadata | Keep operator workflow and store copy; use packaging scripts for artifact checks. |
| `docs/ios-my-files.md` | 3,567 | Design contracts | Keep file browser and storage rationale. |
| `docs/markdown-feature-reference.md` | 12,504 | User reference | Keep product guidance and usable examples. |
| `docs/performance.md` | 33,031 | Measurement evidence | Keep baselines and methodology. Benchmark plan defines workloads. |
| `docs/qa/mac-wysiwyg-observations.md` | 39,803 | Observed behavior | Keep historical reproduction evidence; compare with current issue and test state. |
| `docs/settings-reference.md` | 7,807 | User reference | Keep product guidance and usable examples. |
| `docs/spec/README.md` | 4,113 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/block-and-inline-syntax.md` | 17,455 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/code-blocks.md` | 9,162 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/editing-and-clipboard.md` | 28,506 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/export.md` | 24,894 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/files-workspace-appearance.md` | 26,629 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/images-and-raw-html.md` | 14,724 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/math.md` | 12,365 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/spec/tables-and-diagrams.md` | 22,775 | Product contract | Keep supported, partial, and planned behavior. Validate status vocabulary in CI. |
| `docs/user-guide.md` | 15,310 | User reference | Keep product guidance and usable examples. |

A later, broader evaluation should sample interactive editing and file lifecycle tasks and measure actual UI or file outcomes. A single filename task cannot warrant deleting domain specifications or safety reasoning. The remaining source-string tests should be reviewed against behavioral coverage individually, especially bundling, keyboard commands, and editor layout.

Independent review also identified an existing iOS Handoff edge case: a name
that already approaches the filesystem's component length limit can exceed
that limit when the document browser appends a collision suffix. This trial
covers the shared sanitizer and writing a sanitized name inside a temporary
directory. Collision allocation in the browser needs its own integration
regression.

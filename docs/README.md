# Hi Markdown Documentation

Documentation for Hi Markdown, a native Markdown editor for macOS, iPadOS, and
iOS. This page is the map: it groups every document by who it is for, so you can
jump straight to what you need.

New to the project? The top-level [README](../README.md) is the fastest
overview, and the [User Guide](user-guide.md) is the fastest way to learn the
app.

## Using the app

For anyone writing in Hi Markdown.

- **[User Guide](user-guide.md)** — a task-oriented walkthrough: how WYSIWYG
  editing works, opening and saving files, the editing commands and keyboard
  shortcuts, the Markdown features, exporting, appearance and themes, and the
  iPhone/iPad app.
- **[Markdown Feature Reference](markdown-feature-reference.md)** — the exact
  set of Markdown constructs the editor understands today, with rendering notes.
  A precise companion to the guide, and a manual-QA checklist you can open in the
  editor.

## Product specification

The feature contract, tagged per item.

- **[Product Specification](spec/README.md)** — the full target set of syntax,
  rendering, editing, export, and workspace behavior, each item tagged
  **Supported**, **Partial**, or **Planned**. Read this to see where a feature
  stands and what is still ahead. The spec's own index explains the status
  legend and the source-fidelity invariant that governs every feature.
- **[Settings Reference](settings-reference.md)** — the preference surface a
  mature WYSIWYG Markdown editor is expected to offer, and the smallest native
  version of it that fits Hi Markdown's principles.

## How it works

For contributors reading or extending the codebase. Start with
[CONTRIBUTING.md](../CONTRIBUTING.md) for the workflow and conventions, then:

- **[Architecture](architecture.md)** — the module boundaries, the model that
  maps Markdown source to rendered text without ever rewriting the source, the
  incremental reparse pipeline, and how math and diagram rendering fit in.
- **[Performance](performance.md)** — the long-document benchmark methodology
  and captured baselines, with the commands to reproduce them.
- **[iOS/iPadOS "My Files"](ios-my-files.md)** — the design stance behind the
  touch app's document storage and browser.
- **[Engineering guidance audit](qa/agent-guidance-audit.md)** — a repository
  inventory, a controlled coding trial, and executable-check migration results.

## Building and releasing

For anyone producing a distributable build.

- **[Distribution](distribution.md)** — the signed `.app` and `.dmg` pipeline
  for sharing builds outside an app store, including how to validate a bundle
  without a signing certificate.
- **[App Store submission](app-store-submission.md)** — the archive, codesign,
  notarize, staple, and upload path, mapped to the packaging readiness checks.

## Project-wide references

- **[Changelog](../CHANGELOG.md)** — notable changes, grouped under the current
  pre-release development cycle.
- **[Contributing](../CONTRIBUTING.md)** — development workflow, architecture
  boundaries, the three-touch pattern for new Markdown syntax, and the pull
  request checklist.
- **[Security policy](../SECURITY.md)** — how to report a vulnerability.
- **[Code of conduct](../CODE_OF_CONDUCT.md)** — community expectations.

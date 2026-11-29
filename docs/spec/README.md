# Hi Markdown Product Specification

This directory is the consolidated **product specification** for Hi Markdown: the
full set of Markdown syntax, rendering behavior, editing affordances, and
workspace features the editor supports, each tagged with its current status.

A companion document sits alongside it:
[`../markdown-feature-reference.md`](../markdown-feature-reference.md) — what
the editor renders today, doubling as a manual-QA showcase.

Where this spec and the feature reference overlap, the feature reference is the
authority on current rendering behavior; this spec is the authority on the full
feature contract, including work still in progress.

## Status legend

Every feature in these documents carries a **Status** line:

| Status | Meaning |
| ------ | ------- |
| `Supported` | Implemented and confirmed in the current capability docs (feature reference / changelog). |
| `Partial` | Some of the contract works; the named gap remains. |
| `Planned` | Not yet built. |

## Governing invariant

One rule constrains every feature across all of these documents: **source
fidelity**. The text storage always equals the original `.md` bytes. Rendering
hides, dims, reveals, or decorates markup through display attributes and
attachments — it never rewrites the underlying characters. A construct the editor
does not understand is shown as plain text, never silently altered.

## Documents

| Document | Scope |
| -------- | ----- |
| [block-and-inline-syntax.md](block-and-inline-syntax.md) | Headings, paragraphs, line breaks, blockquotes, lists, task lists, footnotes, table of contents, alerts/callouts, thematic breaks, front matter; emphasis/strong/strike/highlight, links, autolinks, sub/superscript, emoji, escapes. |
| [code-blocks.md](code-blocks.md) | Fenced and indented code blocks, the info-string language identifier, syntax-highlighted languages, language autocomplete, default language, line numbers, long-line wrapping, nested fences. |
| [math.md](math.md) | Inline `$…$` and block `$$…$$` math, alternative delimiters, `math` fenced blocks, supported TeX packages and environments, chemistry, equation numbering, and copy/export representations. |
| [tables-and-diagrams.md](tables-and-diagrams.md) | Markdown pipe tables and the table-editing command set; diagram rendering across Mermaid diagram types, the legacy sequence/flow engines, and external DOT/PlantUML services. |
| [images-and-raw-html.md](images-and-raw-html.md) | Image syntax, relative-path and root-url resolution, drag/drop, copy-to-assets and upload integrations; inline and block raw-HTML passthrough with its safety allow-list. |
| [export.md](export.md) | Native HTML/PDF/RTF/Word/PNG export, the external-engine formats and their optional dependency, per-format options, export variables, and import formats. |
| [editing-and-clipboard.md](editing-and-clipboard.md) | Keyboard shortcuts, formatting and wrap commands, list/blockquote continuation, auto-pairing, smart punctuation, editing modes, the clipboard family, find & replace, spellcheck, and line/paragraph operations. |
| [files-workspace-appearance.md](files-workspace-appearance.md) | Outline sidebar, file management and recovery, the file-tree/folder sidebar, encoding and line endings, themes and appearance, macOS system integration, and sync posture. |

## Scope notes

- **macOS and iOS/iPadOS.** The shared library targets (parser, renderer, edit
  calculators, export) back a macOS editor and an iOS/iPadOS document-browser app
  (`Apps/iOS`); platform-specific behavior is called out per section where it
  differs. Other operating systems are out of scope.
- **App Store safety.** Any feature that would depend on an external command-line
  tool (for example, the document-conversion engine behind non-native export
  formats) must remain optional, must not be bundled, and must not compromise a
  sandboxed App Store build.
- **Settings restraint.** New preferences are added only when a behavior cannot be
  made correct by default, and presentation-only settings are preferred over
  ones that mutate the Markdown source.

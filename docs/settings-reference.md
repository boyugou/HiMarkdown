# Settings Reference

This document captures the preference surface expected of a mature WYSIWYG
Markdown editor, as product reference for Hi Markdown. It is not a clone spec.
Use it to understand those expectations, then implement the smallest native
macOS version that fits Hi Markdown's product principles:

- plain Markdown files stay authoritative;
- the editor remains fast on long documents;
- the UI stays quiet and native rather than exposing every switch up front;
- settings should be added only when users need durable control, not when a
  behavior can be made correct by default.

## Reference Corpus

The repo-adjacent reference corpus contains product reference material for
Markdown behavior, preferences, export, images, themes, shortcuts, math, code
fences, outline, file management, and release-history notes. Treat those files
and the captured settings screenshots as a benchmark for mature-editor breadth,
not a clone spec.

When borrowing an idea, write down the Hi Markdown interpretation in this
document or a `docs/spec/` page before implementing it. The implementation must
stay native, source-preserving, tested, and visually distinct.

## Files

Observed setting groups:

- launch behavior: open a new file, restore recent work, or choose another
  startup action;
- outline behavior: left-panel outline can be collapsible;
- default file type / extension, with Markdown `.md` as the expected default;
- save and recovery behavior, including save-on-file-switch semantics;
- recent files and folders recording, plus a clear-recents action;
- drag-and-drop behavior for folders and Markdown files.

Hi Markdown direction:

- One setting covers startup: Reopen windows and documents on launch, on by
  default. It never overrides the system setting that closes windows when an app
  quits.
- Prefer native Recent Documents integration over a parallel custom recent list.
- Treat file switching, unsaved-change prompts, autosave, and crash recovery as
  reliability features first, not as cosmetic preferences.

## Editor

Observed setting groups:

- indentation size used when generating quote and list markup;
- pretty indentation toggle;
- auto-pairing for brackets, quotes, and common Markdown delimiters;
- emoji autocomplete;
- live rendering behavior, including whether simple blocks reveal source while
  focused;
- default copy behavior: copy Markdown source as plain text, and optionally copy
  whole lines when there is no selection.

Hi Markdown direction:

- Core: bracket/quote pairing, Markdown delimiter pairing, predictable list and
  quote indentation, source-preserving copy semantics.
- Optional later: expose indentation width and simple-block reveal policy once
  the WYSIWYG projection is mature enough that these choices are meaningful.
- Avoid adding a large preferences page for behaviors that should be ergonomic
  by default.

## Images

Observed setting groups:

- insert/drop behavior for local and online images;
- whether local images should be copied, moved, or left in place;
- preferred image syntax, including relative paths where possible;
- auto escaping image URLs;
- optional image upload integration.

Hi Markdown direction:

- Core: source-preserving local image preview, robust relative-path resolution,
  safe drag/drop insertion, and no unexpected file movement.
- Later: user-selected copy-to-assets-folder behavior.
- Out of early scope: image upload services and YAML-driven upload automation.

## Markdown

Observed setting groups:

- syntax preference: strict mode, heading style, unordered list marker, ordered
  list numbering style;
- syntax support toggles for autolinks, inline math, subscript, superscript,
  highlight, alert callouts, diagrams, smart punctuation;
- code fence options: line numbers, wrapping, Shift+Tab indentation, code
  indentation size, default language, and when to apply the default language;
- math options: inline math, LaTeX `\(...\)` / `\[...\]` delimiters, math code
  fences, physics package support, legacy inline parsing, equation numbering,
  and HTML copy/export math representation;
- whitespace and line break behavior for writing and export/print.

Hi Markdown direction:

- Core syntax should be enabled when it is broadly expected and testable:
  autolinks, inline/block math, code fences, tables, task lists, highlights,
  subscript/superscript, footnotes, alerts, and images.
- Settings should not become a parser fork. Prefer one well-tested dialect and
  document it in `markdown-feature-reference.md`.
- Every code block setting is in Settings → Appearance → Code Blocks: theme,
  line numbers, long-line wrapping, and tab width, which do not alter source,
  and the default language.
- Default code language is partially supported for code blocks inserted from the
  Format menu and the context menu; typed fences are not auto-mutated so
  hand-written source stays predictable.
- Syntax-normalization preferences should wait until editing commands can
  guarantee no source churn.
- Diagram support should be treated separately from math: Mermaid needs DOM-like
  rendering in exports and a distinct editor rendering path.

## Export

Observed setting groups:

- export categories for PDF, HTML, HTML without styles, image, Word `.docx`,
  OpenOffice, RTF, EPUB, LaTeX, MediaWiki, reStructuredText, Textile, and OPML;
- default export folder;
- external converter path, such as Pandoc;
- after-export action, such as opening the exported file location;
- editable export profiles.

Hi Markdown direction:

- Core: HTML, PDF, RTF, Word (.docx), and PNG export with deterministic native behavior.
- Later: Pandoc-backed formats, but keep Pandoc optional and clearly separated
  from App Store-safe built-in exports.
- Avoid promising every export target before the source-preserving editor is
  solid.

## Appearance

Observed setting groups:

- automatic or customized font size;
- zoom percentage and reset-to-default action;
- optional command-wheel zoom behavior;
- word count display and reading speed;
- light and dark themes, including separate dark-mode theme selection;
- theme folder and theme discovery actions.

Hi Markdown direction:

- Core: native light/dark appearance, readable typography, editor zoom, reading
  statistics, and high-contrast math/code rendering. **Implemented**, plus a
  light/dark/system appearance override, body and code font-family pickers,
  user-authored color themes (built-in + editable, Settings → Themes), and a
  pair of themes that follows the system's light and dark appearance.
- The Themes pane shows a short page in the selected theme. The editor itself
  draws it, so it cannot differ from a document.
- Later: importing themes from a folder and theming code-block panels /
  remaining feature colors.
- Theme architecture is constrained to a fixed token palette resolved to colors,
  so custom themes recolor without destabilizing the editor layout or source
  mapping.

## General

Observed setting groups:

- quit behavior when the last window closes;
- app language selection;
- update checks;
- registration / activation status;
- custom shortcut keys;
- dialog behavior.

Hi Markdown direction:

- For the open-source app, registration and activation do not apply.
- App Store update behavior should be handled by the distribution channel.
- Custom shortcuts are useful, but should come after the command surface is
  stable.
- Quit-on-last-window-close should follow normal macOS expectations unless
  product testing shows a strong reason to expose it.

## Implementation Notes

- Treat each new setting as a product decision with a testable owner, default,
  persistence key, and migration story.
- Prefer presentation-only settings first; source-mutating preferences need much
  stronger tests.
- Settings UI should remain compact and native. A large, exhaustive preferences
  surface is a reference for breadth, not the target first impression.
- When implementing a setting, update this reference or the feature reference so
  future contributors know whether the choice is deliberate.

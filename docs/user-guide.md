# Hi Markdown User Guide

This guide walks through using Hi Markdown day to day: how the editor works, how
to open and save files, the writing and formatting commands, the Markdown
features, exporting, appearance, and the iPhone and iPad app. For the exact list
of Markdown constructs the editor understands, see the
[Markdown Feature Reference](markdown-feature-reference.md); for where each
feature stands, see the [Product Specification](spec/README.md).

Hi Markdown is in active development. Everything described here works in the
current build; keyboard shortcuts below are the macOS defaults.

## Contents

- [The editing model](#the-editing-model)
- [Working with files](#working-with-files)
- [Writing and formatting](#writing-and-formatting)
- [Structure and blocks](#structure-and-blocks)
- [Tables](#tables)
- [Math and diagrams](#math-and-diagrams)
- [Moving around a document](#moving-around-a-document)
- [Line and text operations](#line-and-text-operations)
- [Appearance and themes](#appearance-and-themes)
- [Exporting and printing](#exporting-and-printing)
- [On iPhone and iPad](#on-iphone-and-ipad)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Your files stay yours](#your-files-stay-yours)

## The editing model

Hi Markdown edits plain `.md` files directly and renders them as you type. There
is no separate preview pane to keep in sync: headings, lists, tables, code,
math, and inline styles appear in place, and you edit that rendered document.

The rendering is a display layer *over* your Markdown, never a replacement for
it. The bytes on disk are always exactly what you wrote — the editor changes how
the source looks, not what it is. When your caret enters a construct, its markup
reveals itself so you can edit the raw syntax; when the caret leaves, the markup
recedes and the rendered form returns.

When you want to see or edit the whole document as raw Markdown, toggle **Source
Code Mode** (⌘/), available in the window toolbar and the View menu. The toolbar
button stays selected while source mode is on. It shows the untouched source
with no rendering, which is handy for bulk edits, pasting large blocks, or
checking exactly what will be saved.

## Working with files

Hi Markdown works with ordinary Markdown files on your disk. There is no import
step and no private container: a file you open is the file you save, readable by
any other tool.

- **New, open, save.** New Document (⌘N), Open… (⌘O), Save (⌘S), Save As… (⇧⌘S),
  and Save All (⌥⌘S) behave the way they do in any Mac app. Documents open in
  tabs; New Tab is ⌘T and Reopen Closed File is ⇧⌘T.
- **Rename, move, duplicate.** Rename… and Move To… in the File menu change the
  name or the folder of the file you are editing, and the document follows. They
  never replace another file, and pictures and links in the document keep
  working. If other documents in the open folder link to the file, Hi Markdown
  offers to update their links. Duplicate makes a copy beside the file and opens
  it in a new tab.
- **Windows.** New Window (⌥⌘N) opens another window, and Open in New Window
  moves the current document, or a file you right-click in the sidebar, to a
  window of its own. A file is only ever open once: opening it again brings its
  window and tab forward. Close (⌘W) closes the document and then the empty
  window; Close Window (⇧⌘W) closes the window at once.
- **A folder sidebar.** Open Folder… (⇧⌘O) shows a working directory in a
  sidebar, below the documents that are open. Click a file or folder to open it,
  move with the arrow keys and press Return, or type the first letters of a name.
  Drag a file onto a folder to move it there. ⌘⌫ moves the selected file or folder
  to the Trash, and ⌘Z in the sidebar brings it back. **Open Quickly…** (⇧⌘P) jumps to
  a file by fuzzy name match, and **Find in Folder…** (⇧⌘F) searches the text of
  every file in the folder, with case-sensitive, whole-word, and regular
  expression options.
- **Picking up where you left off.** Your windows return at the next launch
  with their documents, carets, and scroll positions, unless you have asked
  macOS to close windows when quitting an app or turned off Reopen windows and
  documents on launch in Settings → General. Documents on a disk that is not
  connected return at a later launch, when it is. Open Recent lists earlier
  files, and a window without a document offers recent documents and folders.
- **Safety by default.** Saves are coordinated and never silently overwrite a
  file that changed on disk underneath you. If that happens while you have
  unsaved edits, a notice above the page says so: save your edits as a new file,
  or revert to the version on disk. Save As never mutates the original. Autosave
  and crash-recovery drafts protect in-progress work without ever resurrecting
  edits you discarded, and they report failures visibly rather than silently.
- **Encoding and line endings.** A file's existing line-ending style and UTF-8
  byte-order mark are preserved. If a file was saved in another encoding, use
  Reopen with Encoding… to read it correctly.

## Writing and formatting

Inline formatting is available from the Format menu and by keyboard. Each
command is selection-aware and toggles off when you invoke it on text that
already carries that style, so the same key both applies and removes formatting.

| Style | Shortcut | Markdown |
| ----- | -------- | -------- |
| Bold | ⌘B | `**bold**` |
| Italic | ⌘I | `*italic*` |
| Underline | ⌘U | `<u>underline</u>` |
| Strikethrough | ⇧⌘X | `~~strike~~` |
| Highlight | ⇧⌘H | `==highlight==` |
| Inline code | ⌃⌘C | `` `code` `` |
| Inline math | ⌃⌘M | `$x^2$` |
| Link | ⌘K | `[text](url)` |
| Clear formatting | ⌘\ | — |

A few conveniences make the raw syntax pleasant to type:

- **Paired delimiters.** Typing an opening `*`, `_`, `` ` ``, `(`, `[`, or a link
  scaffold inserts its partner and places the caret between them. Deleting into
  an empty pair removes both sides cleanly.
- **Links by name.** After `[[`, a list offers the documents of the folder. Type a
  part of the name, choose with the arrow keys, and press Return. `[[Page#` offers
  the headings of that page. ⌘-click the link to open the page.
- **Comment out drafts.** Toggle Comment (⌥⌘/) wraps or unwraps a selection in an
  HTML comment so you can hide a passage without deleting it.
- **Smart paste.** Pasting content copied from a web page converts its HTML into
  Markdown — headings, emphasis, links, lists, tables, and code blocks — instead
  of dropping to flat text. Paste as Plain Text (⇧⌘V) forces the plain path when
  you want it. Pasting a URL over selected text turns the selection into a link.
- **Images.** Copy a picture or screenshot, then paste it into the document.
  You can also drag an image file into the editor. A pasted picture is saved
  beside the Markdown file when possible. In an untitled Mac document or when
  the folder cannot accept an attachment, the pasted picture is stored in the
  Markdown itself.
- **Pictures that are missing.** In place of a picture that cannot be shown, the
  page says why, for example that the file was not found. On the Mac, click it to
  correct the address.

## Structure and blocks

Block structure is one keystroke away, and list and quote structure continues
itself as you write.

- **Headings.** Set a level directly with ⌘1 through ⌘6, or nudge the current
  line's level with Increase / Decrease Heading Level (⌥⌘] / ⌥⌘[).
- **Lists.** Bulleted List (⌥⌘U), Numbered List (⌥⌘O), and Task List (⌥⌘L) wrap
  the selected lines. Return continues the list at the current depth; Return on
  an empty item outdents one level and finally exits. Lists nest to any depth,
  and Increase / Decrease Indent (⌘] / ⌘[) re-nest the current item. Toggle a
  checkbox with Toggle Task Checkbox (⇧⌘U) or by clicking it. A heading or a
  code block can start directly behind the marker of an item, as in `- ## Title`.
- **Blockquotes and alerts.** Blockquote (⌥⌘') wraps the selection. A quote whose
  first line is `> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, or
  `> [!CAUTION]` renders as a colored callout.
- **Code blocks.** Code Block (⌥⌘C) inserts a fenced block. Give the opening
  fence a language and the contents are syntax-highlighted; a broad set of
  languages and their common aliases are recognized. Code is never reinterpreted
  as Markdown. Optional line numbers and long-line wrapping are presentation
  only and can be toggled from Appearance settings or the View menu.
- **Thematic breaks and line breaks.** Thematic Break (⌥⌘-) inserts a horizontal
  rule; Hard Line Break (⇧Return) inserts a Markdown hard break.
- **Metadata.** YAML and TOML front matter, HTML comments, reference
  definitions, and a `[toc]` table-of-contents directive all render as
  de-emphasized metadata while staying in the source.
- **Raw HTML.** Block-level HTML from a safe allow-list (such as `<details>`)
  passes through to HTML export; interactive or executable tags stay as inert
  text.

## Tables

Press ⌥⌘T to insert a table. Click any cell to edit it.

- Press **Tab** to move forward or **Shift-Tab** to move back. Tab in the last
  cell adds a row.
- Press **⌘Return** to insert a row below the current one. To start a new
  line in the same cell, press **⌥Return**. Press **Return** to keep writing
  below the table.
- **Rows and columns.** Insert or delete rows and columns, and move a row or
  column, from the Table menu or the right-click menu.
- **Alignment** follows the separator row (`:---` left, `:---:` center, `---:`
  right), and you can set a column's alignment from the menu.
- **Tidy up.** Format Table aligns the source pipes into even columns
  (idempotent on already-aligned tables), and Sort Column Ascending / Descending
  sorts by the current column — numerically when every cell is a number,
  otherwise alphabetically.

## Math and diagrams

- **Math.** Write inline math between `$…$` (Inline Math, ⌃⌘M) and display math
  between `$$…$$` (Math Block, ⇧⌘M). Every formula, from a single letter to
  matrices, alignment environments, and chemistry, is set in the same typeface
  by a bundled math engine that runs entirely offline. Optional alternative delimiters `\(…\)` and
  `\[…\]` can be enabled under Settings → Markdown. Display equations are
  numbered automatically, and `\label` / `\ref` cross-reference them. A command
  that a formula defines, such as with `\newcommand`, works in every
  formula of the same document.
- **Diagrams.** A fenced code block tagged `mermaid` is shown as a diagram, with
  the colors of your theme and text in the size of the page. While your caret is
  inside the block you see its source. All types of Mermaid 13 work, from
  flowcharts and sequence diagrams to boards, timelines, and charts. A
  diagram that names its own Mermaid theme keeps it.

Math and diagrams render offline, so exports never depend on a network
connection.

## Moving around a document

- **Outline.** Show Outline (⇧⌘L) lists the headings beside the page and tracks
  the section your caret is in. A long outline can be filtered by name, and the
  row menu can number the sections (1, 1.1, 2, …) or move them. In a narrow
  window the outline and then the sidebar give way to the page, and return when
  there is room.
- **Find and replace.** Find… (⌘F) and Replace… (⌥⌘F) use the system text
  finder; Find Next (⌘G) and Find Previous (⇧⌘G) step through matches.
- **Jump.** Go to Line… (⌥⌘G) and Jump to Selection (⌘J) move the view; Previous
  and Next Heading (⌃⌘↑ / ⌃⌘↓) step between sections.
- **Document statistics.** A status bar shows word and character counts that
  exclude Markdown markup, plus a reading-time estimate; a statistics popover
  breaks down words, characters, sentences, and paragraphs.

## Line and text operations

- **Move Line Up / Down** (⌥⌘↑ / ⌥⌘↓) reorder lines.
- **Duplicate Line** (⇧⌘D) and **Delete Line** (⇧⌘K) act on the caret's line.
- **Sort Lines Ascending / Descending** reorder the lines a selection touches.
- **Select Word** (⌘D) and **Select Line** (⌘L) extend the selection.
- Cut and Copy with no selection act on the whole current line.

Every structured edit — Bold, Move Line, Insert Row, and the rest — is its own
named undo step and never merges into surrounding typing, so undo and redo stay
predictable.

## Appearance and themes

- **Themes.** Choose from built-in color themes or edit your own, with JSON
  import and export. Settings shows a short page in the theme, drawn by the
  editor, which follows every color you change. Each theme declares whether it
  prefers Light, Dark, or System appearance. A "Match theme to system
  appearance" mode pairs a light and a dark theme that switch automatically with
  macOS.
- **Zoom.** Zoom In (⌘=), Zoom Out (⌘-), and Actual Size (⌘0) change the editor
  magnification, as do a two-finger trackpad pinch and Command-scroll. All
  gestures share one font-size preference so the level stays consistent.
- **Text column.** Narrow, Widen, and Reset the text column width (⇧⌥⌘- /
  ⇧⌥⌘= / ⇧⌥⌘0) to control the measure of a line.
- **Writing modes.** Focus Mode (⌃⌘O) dims everything but the active passage;
  Typewriter Mode (⌃⌘T) keeps the caret line vertically centered; an optional
  active-line highlight marks the current line.
- **Settings.** The settings window has the panes General, Editor, Markdown,
  Appearance, and Themes. Everything about code blocks is in Appearance:
  colors, line numbers, wrapping, tab width, and the language of a new block.

## Exporting and printing

Hi Markdown exports the rendered document natively, with no external tools:

- **HTML** — a standalone HTML5 document with embedded styles, sanitized at the
  point of emission so dangerous URL schemes and unsafe HTML attributes are
  stripped.
- **PDF** — pages with working links, bookmarks for the headings, and text that can
  be selected and searched. Choose the paper size, the margins, page numbers, and
  whether each Heading 1 starts a new page below the file name in the save panel. The
  next export begins with the same choices. The title, author, subject, and keywords
  of the file come from the document's front matter if it has them. To start a new
  page anywhere, put `<div style="page-break-after:always"></div>` on a line of its
  own.
- **PNG** — a full-height snapshot at a fixed width.
- **Word (`.docx`)** and **RTF** — real document structure (heading styles,
  lists, tables, code), generated in-process.
- **EPUB** — an EPUB 3 package with a heading-based table of contents and
  bundled local images.
- **Print** uses the same layout as PDF, on the paper that you choose in the print
  panel.

Math and diagrams are pre-rendered to inline images before export, so PDF, PNG,
and self-contained HTML render them fully offline. The Copy submenu also offers
Copy as Plain Text (⇧⌘C), Copy as HTML, Copy as HTML Code, and Copy Code Block.

## On iPhone and iPad

The touch app edits the same plain `.md` files with the same rendering engine.

- **My Files.** The sidebar lists the documents and folders in the app's own
  folder, which the Files app shows as **Hi Markdown** on your device. Search
  finds names and the text inside documents. Deleted items go to **Recently
  Deleted** in the Files app.
- **New notes.** The button with the pencil opens a new note. Its first line becomes
  its name. Tap the title above a document to give it another name. If other notes
  link to a file that you rename or move, Hi Markdown offers to update their links.
- **Files elsewhere.** **Open from Files…** and **Add Folder…** in the menu above the
  list open documents and whole folders from iCloud Drive or another service. They
  stay where they are, your changes are saved there, and My Files keeps them at
  the top of the list. The same is true of a document that you open from the
  Files app. If the document shows pictures from its folder, choose that folder
  once when the app asks for it.
- **Changes on another device.** What another device, app, or window writes into an
  open document appears in it and joins what you typed. If both changed the same
  lines, the app asks whether to keep both versions or one of them.
- **Editing.** Tap a checkbox to toggle it. The bar above the keyboard shows
  which formats are active and has the most frequent ones; in a list, it moves
  items in and out. **Text Styles** (Aa) opens Title, Heading, Subheading, Body,
  quotes, code, and all the styles for words in place of the keyboard. The **+**
  menu adds pictures, tables, links, code blocks, formulas, footnotes, callouts,
  and dividers. Touch and hold Undo for Redo. A format chosen on an empty line or
  between words applies to what you type next. Return continues lists and quotes,
  and ordered lists renumber themselves.
- **Spelling.** The keyboard capitalizes sentences and corrects words in prose,
  and leaves code, formulas, addresses, and front matter as you type them. Turn
  the correction off with **Correct Spelling Automatically** in Settings.
- **Tables.** Tap a cell to edit it. The Table button in the bar adds, moves,
  and deletes rows and columns, aligns a column, and deletes the table. Next goes
  from cell to cell and adds a row after the last one.
- **Links to other documents.** After `[[`, or with **+ → Link to Document**, a list
  offers your documents. Type a part of the name and tap it, or press Return.
- **Links.** **+ → Link** and ⌘K ask for the text and the address, or open an
  existing link so that you can change or remove its address. Paste an address
  over selected words to link them at once. A link to another note opens the
  note, at the linked heading when the address has one.
- **Pictures, tables, formulas, and code blocks.** Delete beside a rendered one
  selects it first, and a second press removes it whole.
- **iPad.** The formats are in the shortcut bar beside the word suggestions. Touch
  and hold a document and choose **Open in New Window**, or drag it to the edge of
  the screen, to have two side by side. A hardware keyboard gets the full shortcut
  set.
- **Find, share, and hand off.** Find and replace uses the system find panel.
  Share sends the Markdown file together with its local pictures, or a PDF, a web page,
  or an EPUB book with offline math and diagrams. The settings hold the paper size,
  the margins, and page numbers of a PDF. Handoff carries a document between your
  devices.

## Keyboard shortcuts

### Files and documents

| Command | Shortcut |
| ------- | -------- |
| New Document | ⌘N |
| New Tab | ⌘T |
| New Window | ⌥⌘N |
| Open… | ⌘O |
| Open Folder… | ⇧⌘O |
| Open Quickly… | ⇧⌘P |
| Close | ⌘W |
| Close Window | ⇧⌘W |
| Reopen Closed File | ⇧⌘T |
| Save | ⌘S |
| Save As… | ⇧⌘S |
| Save All | ⌥⌘S |
| Print… | ⌘P |
| Previous / Next Tab | ⇧⌘[ / ⇧⌘] |

### Formatting

| Command | Shortcut |
| ------- | -------- |
| Bold | ⌘B |
| Italic | ⌘I |
| Underline | ⌘U |
| Strikethrough | ⇧⌘X |
| Highlight | ⇧⌘H |
| Inline code | ⌃⌘C |
| Inline math | ⌃⌘M |
| Link | ⌘K |
| Clear formatting | ⌘\ |
| Toggle comment | ⌥⌘/ |

### Blocks and structure

| Command | Shortcut |
| ------- | -------- |
| Heading 1–6 | ⌘1 … ⌘6 |
| Increase / Decrease Heading Level | ⌥⌘] / ⌥⌘[ |
| Increase / Decrease Indent | ⌘] / ⌘[ |
| Bulleted List | ⌥⌘U |
| Numbered List | ⌥⌘O |
| Task List | ⌥⌘L |
| Toggle Task Checkbox | ⇧⌘U |
| Blockquote | ⌥⌘' |
| Code Block | ⌥⌘C |
| Math Block | ⇧⌘M |
| Insert Table | ⌥⌘T |
| Image | ⇧⌘I |
| Thematic Break | ⌥⌘- |
| Hard Line Break | ⇧Return |

### Selection, lines, and navigation

| Command | Shortcut |
| ------- | -------- |
| Select Word | ⌘D |
| Select Line | ⌘L |
| Duplicate Line | ⇧⌘D |
| Delete Line | ⇧⌘K |
| Move Line Up / Down | ⌥⌘↑ / ⌥⌘↓ |
| Previous / Next Heading | ⌃⌘↑ / ⌃⌘↓ |
| Go to Line… | ⌥⌘G |
| Jump to Selection | ⌘J |

### View and find

| Command | Shortcut |
| ------- | -------- |
| Show or Hide Sidebar | ⌃⌘S |
| Show or Hide Outline | ⇧⌘L |
| Source Code Mode | ⌘/ |
| Focus Mode | ⌃⌘O |
| Typewriter Mode | ⌃⌘T |
| Zoom In / Out / Actual Size | ⌘= / ⌘- / ⌘0 |
| Find… | ⌘F |
| Find Next / Previous | ⌘G / ⇧⌘G |
| Replace… | ⌥⌘F |
| Find in Folder… | ⇧⌘F |

## Your files stay yours

Hi Markdown keeps plain `.md` files on your disk and nothing else. There is no
account to create, no cloud service in the loop, and no analytics or tracking.
The macOS app is sandboxed and reaches only the files you explicitly open,
remembering that access across launches through the system's security-scoped
bookmarks. Optional untitled-document autosave writes plain `.md` files into an
app-managed folder — never a private database. What you write is what is saved,
and it stays readable by every other tool you use.

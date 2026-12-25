# Files, Workspace, and Appearance

This document specifies how Hi Markdown manages documents on disk, presents the
workspace around the editor (outline, file navigation, recent items), renders
its appearance (light/dark themes, zoom, typography, and reading statistics),
and integrates with macOS system services. Hi Markdown is a macOS-only,
document-based application: plain Markdown files on disk stay authoritative, and
the editor adds workspace and appearance affordances on top of them without
introducing a proprietary document format. Each feature carries a **Status:**
line of exactly `Supported`, `Partial`, or `Planned` describing its current
implementation state.

## Outline and table of contents

### Outline sidebar

**Status:** Supported

Hi Markdown provides an outline panel that summarizes the current document and
lets the user jump to any section. The outline hierarchy is derived from the
heading levels in the Markdown source. Clicking an outline item scrolls the
editor to the corresponding heading. As the user edits or scrolls, the outline
marks the heading of the section currently in view, keeping the active section
highlighted. The panel scrolls the active heading into view as it changes. The
outline is shown or hidden from the View menu and the toolbar, and is hidden
until someone asks for it. On Mac, its rows are as high as those of the sidebar,
in the system font at 13 pt whatever the zoom of the page, and a long heading
takes up to two lines.

On iPhone and iPad, the Outline button opens a sheet when the editor is narrow.
A wide iPad editor shows the outline alongside the document and remembers
whether you opened it. Narrowing the window or opening My Files gives that space
back to the text. Tapping a heading in the outline or the document's table of
contents keeps your selection and brings the heading near the top of the page.
Typing afterwards returns the page to the insertion point.
While you scroll, the active outline row follows the section you are reading.
Rows display the heading's visible text, including link labels and inline code.
An empty heading gets a localized label such as “Heading 2.” Rows wrap at the
system text size. At accessibility sizes, the sheet opens at full height and
nested headings use less indentation. On iPad, you can scroll to the last
sidebar row with the keyboard open.

VoiceOver exposes each row's heading level and marks the current row as selected.
In the editor, the Headings and Links rotors move focus to heading text or link
labels while preserving the insertion point.

### Outline filter

**Status:** Supported

An outline with more than 15 headings has a filter field at its top: typing narrows the listed
headings to those whose title contains the text (case- and diacritic-
insensitive), so a heading can be located in a long document without scrolling
the panel. Clearing the field restores the full outline.

### Outline display modes and numbering

**Status:** Partial

Automatic section numbering is supported: the outline context menu's "Show
Section Numbers" toggle prefixes each heading with a computed hierarchical
number (1, 1.1, 2 …). Numbering follows the headings' relative nesting, so a
document that opens at `##` still starts at "1". It is a presentation concern
layered on the outline — the source headings are never renumbered.

Still planned: a choice between the current flat heading list and a collapsible
tree.

### Outline popover

**Status:** Planned

A toolbar-anchored popover that reveals the outline transiently without
pinning the sidebar, for quick navigation in a focused editing layout.

### Inserted table of contents

**Status:** Supported

A `[toc]` line shows a table of contents made from the document's headings. See
[Table of contents](block-and-inline-syntax.md#table-of-contents).

## File management

### Open, save, and Save As

**Status:** Supported

Hi Markdown opens and saves plain Markdown files, supports Save As to write the
current document to a new location, and tracks dirty (unsaved-change) state so
the window reflects whether edits are pending and prompts before discarding
them. Editing an accented letter into its equivalent base letter and combining
mark also counts as a change. Saving preserves the form the user entered.

On Mac, New Document (⌘N) opens a new tab and places the insertion point
in its editor, including when the Outline filter had focus.

### Windows on Mac

**Status:** Supported

- `File` → `New Window` (⌥⌘N) opens an empty window. `Open in New Window`, in
  the File menu and in the context menus of open files and of the folder tree,
  gives a document a window of its own. A document that is open already moves
  there with its unsaved text, its caret, and its scroll position; its undo
  history starts anew. While its file is being written it stays in the old
  window, and it stays there for good if the new window closes first.
- When no window is open, New Document, New Tab, Open…, Open Recent, Open
  Folder…, the Services command, and files opened or dropped in Finder or on
  the Dock icon open one.
- `Close` (⌘W) closes the document, and the window once it has none.
  `Close Window` (⇧⌘W) closes the window with all its documents and asks about
  unsaved changes. Both also work in Settings and Acknowledgements.
- A file is open in one tab of one window at most. Opening it anywhere else,
  through whatever command or spelling of its path, brings that window and tab
  forward. `Save As…` onto a file that is open in another tab is refused, since
  that tab would later overwrite it.
- A name counts as taken when an open document has it, even if its file is gone:
  the tab then holds the only copy of the text. Renaming, moving, and `Save As…`
  refuse such a name, and new files and duplicates get another one.
- A change of a file or a folder in the app (renaming, moving, the Trash) and
  the writes of the files in it never overlap. The change waits for the writes
  that are under way in any window. No window begins a new one meanwhile; what
  is typed is saved at the new place afterwards. `DocumentFileWork` owns this
  order.
- Documents follow a renamed or moved file or folder in every window: open ones,
  recently closed ones, the folder of the sidebar, recent files and folders, and
  the session for the next launch. This includes files that were opened through
  a link or with other capitals.
- Text that an input method is still composing belongs to the document. Saving,
  renaming, moving to another window, and closing confirm it first.
- Quitting asks about the unsaved documents of all windows before it changes
  anything. Each question brings the window it is about to the front.

On Mac, saving a copy in another folder updates relative Markdown links,
images, and front matter paths for its image root and EPUB cover to keep the
same destinations. The original document keeps its paths. If the copy needs
these edits, Hi Markdown keeps your selection in the corresponding text and
starts a fresh undo history for that tab.

### Autosave and untitled-draft recovery

**Status:** Supported

Saved documents use the system document-autosave mechanism. An untitled
document that has not yet been written to a user-chosen location is autosaved as
plain Markdown into an app-managed Application Support location and recovered on
the next launch, so unsaved work survives an unexpected quit. Recovered text
opens as a document without a file, beside the documents of the last session on
Mac, and is the first one shown. It never replaces a file by itself.

### Crash-resilient recovery

**Status:** Supported

Recovery state is kept in a discrete, clearable location. If a recovery payload
exists but cannot be decoded, it is moved aside (preserving the data for
diagnostics) rather than retried on every launch, so a single corrupt payload
does not trap the app in a repeating failed-recovery loop.

### External-change detection

**Status:** Supported

When a file changes on disk after Hi Markdown opened it, the app detects the
change before overwriting and warns the user. Detection compares external text,
encoding, deletion, and line-ending-style changes, so the app does not silently
overwrite another tool's edits or newline normalization. Warnings are
deduplicated by document URL plus a file fingerprint (existence, modification
date, size), avoiding repeated alerts for the same on-disk state while still
warning again if the file changes anew. On Mac, resolving access and checking
open files happens in the background. If an older check finishes after a
newer request for the same tab, only the newer result can update the editor.

On Mac, a notice above the page says what happened to the file and what that
means for the text in the window. A changed file with unsaved edits: the edits
are not saved, `Save As…` keeps them in a new file, and `Revert to Saved` loads
the changed file and loses them. A deleted or moved file: the window holds the
only copy, `Save As…` keeps it, and `Discard` drops it. While the notice is
there, neither Save nor autosave writes to the file.

### Security-scoped bookmarks and file coordination

**Status:** Supported

Document access resolves a security-scoped bookmark before opening a URL,
stores a fresh bookmark after a successful open or save, and refreshes stale
bookmarks, so sandboxed access to user-selected files persists across launches.
File access is coordinated through the system file-coordination machinery to
interoperate safely with other processes touching the same file.

### Text encoding and byte-order mark

**Status:** Supported

Plain UTF-8 and UTF-8 with a byte-order mark are read into clean editor text,
and the original byte-order-mark choice is preserved on save, so opening and
re-saving an existing file introduces no avoidable byte-level churn. `File` → `Reopen with Encoding…` re-reads the current file's bytes with an
explicitly chosen encoding (UTF-8, UTF-16, Windows-1252, ISO Latin 1, Mac OS
Roman, GB 18030, Big5, Shift JIS, Japanese EUC, EUC-KR), for files that are not
UTF-8 and open garbled. Encodings are chosen explicitly rather than auto-detected
(heuristic detection of legacy encodings is unreliable). A general encoding
picker for *saving* in other encodings remains **Planned**.

### Line-ending preservation

**Status:** Supported

The document records its detected line-ending style (LF, CRLF, CR, mixed, or
none). Saves normalize edited text back to the document's known single style so
a small edit does not rewrite the whole file's newline convention; mixed and
no-newline documents are written without normalization until stronger per-line
preservation exists.

### Recent files and folders

**Status:** Supported

Successfully opened and saved files are registered with the system Recent
Documents list, surfaced under File → Open Recent, using native Recent Documents
integration rather than a parallel custom recent-files list; clearing the list
uses the standard system action. Recent *folders* are tracked separately by the
folder browser (see "Pinned and recent folders" below), since the system Recent
Documents list does not cover opened workspace folders.

### Restore last session on launch

**Status:** Supported

On Mac, all windows return at the next launch with their documents, the active
document, the caret and the scroll position of each, the folder, and the
sidebar. The system decides whether windows return (System Settings → Desktop &
Dock → "Close windows when quitting an application"); each window has an
identity that the system keeps, and `WindowSessionStore` keeps what the window
with that identity showed. Files that are gone are left out. Files and folders
on a disk that is not connected are left out too, but the next launch tries them
again. A window that was closed does not return.

If no window returns, the first window opens the most recent document. Files
opened from Finder take the place of that document. Settings → General →
`Reopen windows and documents on launch` turns all of this off.

### Side columns on Mac

**Status:** Supported

The page never gets narrower than 420 pt because of the columns beside it. When
a window has less room, the outline gives way first and then the sidebar; both
return when there is room again, because the choice of the person is kept apart
from what fits. A column that someone asks for in a narrow window appears at
once: the window grows within its screen, or, where it cannot grow, the column
takes the place of the other one. A window can be as narrow as 480 pt. Opening a
folder or a second document shows the sidebar, unless it was closed by hand.

### File tree / folder sidebar

**Status:** Partial

`File` → `Open Folder…` (⌘⇧O) loads a folder and presents its Markdown files.
On Mac, the sidebar is one source list: `Open Files`, sized to its content,
above the tree of the folder, which takes the rest. Clicking a file opens it in
a tab (focusing the existing tab if already open), and clicking the name of a
directory discloses its children. The arrow keys move the selection and open
nothing, Return opens the selected file and puts the caret in its text, and
typing a name selects it. The selection returns to the active document when the
list loses the focus. Of two documents with the same name, each shows its
folder. Dragging a file or directory onto another directory, or onto the name of
the folder, moves it there; a file of the same name is never replaced, and open
documents follow the move. Markdown files dragged in from outside are opened
where they are. Only directories and Markdown files appear — directories with no
Markdown beneath them are pruned, and hidden/package entries are skipped. The
tree refreshes after a save (so a newly written file appears) and the chosen
folder is restored on next launch via its security-scoped bookmark. The folder
menu offers `New Markdown File`, `Open Folder…`, and `Close Folder`. Right-click
context menus provide `New Markdown File` (on a directory), `Open` (on a file),
`Rename…`, `Duplicate`, `Reveal in Finder`, `Copy Path`, and `Move to Trash`. A new file is
created with a non-colliding name, the tree refreshes, and the file opens for
editing. Rename re-points the open tabs of a file, or of every file in a renamed
folder. A folder gets exactly the name that was typed; a document keeps its
extension unless the new name ends in another document extension. The name of an
open document is taken even when its file is gone, because its tab has the only
copy of the text. Move to Trash, or ⌘⌫ while the list has the keyboard, asks
nothing, because Undo brings the file or folder back; an open tab keeps its text,
saves nothing while its file is gone, and saves again once it is back. Nothing is
selected in the list then, and the arrow keys go on from the same place, so that a
second ⌘⌫ takes no other file. What comes back or gets a new name is selected.
While the folder of an open document is gone, no picture or new page is written
there, so that the folder can return.
The app never opens or writes a file or folder in the Trash because it was at
another place before. Only a disk without a Trash brings a question, whether to
delete for good. The tree also watches the folder and refreshes when files are added, removed, or renamed in its top
level outside the app (e.g. in Finder); changes nested deeper than the immediate
children are picked up on the next in-app save or reopen.

The folder menu also offers a `Sort By` submenu (Name and Name Z→A in
Finder-style natural order, plus Date Modified newest/oldest), a `Layout` toggle
between the nested tree and a flat file list, a `Pin Folder` / `Unpin Folder`
action, and a `Recent Folders` submenu (pinned folders first, then most-recent,
selecting one reopens it). Sort order and layout persist across launches.

`File` → `Open Quickly…` (⌘⇧P) opens a fuzzy file finder over the open folder:
typing ranks the folder's files by a subsequence match on the file name (with
bonuses for word-boundary and consecutive matches), Return opens the top result,
and clicking a row opens that file. It is available only while a folder is open.

`Edit` → `Find` → `Find in Folder…` (⌘⇧F) searches the *contents* of the open folder's
files. The query runs on Return; results group by file with each matching line,
its line number, and the hit highlighted. Clicking a result opens that file and
scrolls the editor to the match. Three precision toggles in the search field
refine matching: case-sensitive, whole-word, and regular-expression (a malformed
pattern is reported rather than silently matching nothing); they default off, so
the unconfigured search is a bounded case-insensitive substring scan. Flipping a
toggle re-runs the search. It is available only while a folder is open.

The folder menu and a directory row context menu also offer `New Folder`, which
creates a subfolder containing a starter Markdown file (a brand-new empty folder
would be hidden by the empty-directory pruning) and opens that file.

### File tree sorting

**Status:** Supported

The folder sidebar's `Sort By` submenu orders entries by Name or Name Z→A
(Finder-style natural order — `1-`, `2-`, `10-` rather than lexically) or by
Date Modified, newest or oldest. Directories always sort ahead of files, and the
choice persists across launches and applies to both the tree and flat-list
layouts. Group-by-folder/created-date orders and independent per-layout sort
remain **Planned**.

### Pinned and recent folders

**Status:** Supported

The folder browser keeps a recent-folders list, surfaced in a `Recent Folders`
menu (available whether or not a folder is currently open). A folder can be
pinned (`Pin Folder` / `Unpin Folder`) so it sorts first and is never evicted by
the recents cap. A preference to disable recent file/folder tracking entirely
remains **Planned**.

### Open Quickly

**Status:** Supported

The current picker locates and opens files in the open workspace folder. Typing
ranks matches by fuzzy subsequence scoring over file names first, with folder
path matching as a fallback for queries such as `research/agents`. Return opens
the selected result; clicking a row opens that file. Matching recent documents
that also belong to the current workspace are promoted into a `Recent` group
above the ordinary folder matches, preserving recent-document order while the
folder group keeps the normal Quick Open rank.

## Themes and appearance

### Light and dark appearance

**Status:** Supported

Hi Markdown renders a native light and dark appearance. Settings → Appearance →
`Mode` offers `System`, `Light`, and `Dark`: `System` (the default) follows the
OS and switches automatically when the system appearance changes, while `Light`
and `Dark` pin the whole app to that appearance regardless of the system
setting. The chosen mode is applied on launch and the moment it is changed. The
Settings window adapts to the active appearance.

### Separate theme per appearance

**Status:** Supported

Settings → Themes offers "Match theme to system appearance": when enabled, a
Light slot and a Dark slot each name a theme, and the editor renders the slot
matching the current appearance — switching automatically when macOS (or the
manual Appearance Mode) flips between light and dark. The slots default to System
(light) and Solstice Dark (dark) so the option is useful immediately. While
matching is on, the appearance follows the manual mode / OS rather than any
single theme's own `prefersDarkAppearance`, so the day/night switch is never
pinned; the single-theme selection above is bypassed. The switch is driven by the
view's resolved color scheme, so it is immediate and requires no relaunch.

### Built-in and user color themes

**Status:** Supported

Settings → Themes offers a set of built-in color themes — System (the default,
which uses the system semantic colors and keeps adapting to light/dark),
Daylight, Midnight, Sepia, Solstice Light, Solstice Dark, and High Contrast —
and lets the user create their own. A theme assigns colors to a set of tokens: background, text, headings, secondary text,
accent, links, code background, code text, highlight, and the code syntax
colors (keyword, string, number, comment, type, attribute). Any token a theme
leaves unset falls back to its system semantic color (and unset syntax tokens
fall back to the code-block theme), so a theme can recolor as much or as little
as it likes — including a full custom code syntax-highlight palette. Selecting a
theme applies it live to the editor canvas (background, prose text, headings,
blockquotes, links, accent markup, inline code / kbd / samp backgrounds, and the
==highlight== tint). Built-in themes are read-only; "Duplicate to Customize"
creates an editable user copy, whose name, appearance, and per-token colors are
edited (an Appearance segmented control and color wells) and which can be
deleted. Beside the list, a short page shows the selected theme in the theme's
own appearance. The editor draws it, with the fonts and code block theme from
Settings, and it follows each color while it is edited. User themes and the
selection persist across launches (`ThemeStore`).

On iOS/iPadOS, the editor's Settings sheet exposes the built-in themes as a
deliberate subset (no user-theme creation): selecting one applies it live to the
open editor and pins the editor chrome to the theme's appearance, persisting the
choice across launches. This mirrors the rest of the iOS preference surface,
which is intentionally narrower than the macOS Settings window.

Each theme declares an **appearance**: Follow System, Light, or Dark. A theme
with a fixed background must pick Light or Dark so the whole window — sidebar,
toolbar, titlebar, and the dynamic system colors of any token it leaves unset —
resolves on the side it was designed for; otherwise a dark theme viewed under a
light system appearance would render near-black headings on its dark canvas. A
theme's declared appearance overrides the Settings → Appearance `Mode`; the
System theme declares none, so it honors that mode (and, in `System`, the OS).
The built-ins set this accordingly: System follows the mode, Sepia / Solstice
Light / High Contrast force Light, and Solstice Dark forces Dark. Solstice uses
a low-contrast, warm-paper-toned palette; High Contrast is a black-on-white
accessibility theme whose foreground colors clear WCAG AAA against the
background.

Themes import and export as JSON files (the editor list's import button and the
detail "Export…" button). A theme file is a small, hand- or tool-authorable
document — its `name` and a `colors` map of token → hex string — so a theme can
be generated by any tool (including a coding agent) and shared:

```json
{
  "name": "Midnight",
  "isBuiltIn": false,
  "prefersDarkAppearance": true,
  "colors": { "background": "#0E1116", "text": "#E6E6E6", "accent": "#5AB0FF" }
}
```

`prefersDarkAppearance` is optional (`true` dark, `false` light, omitted follows
the system). Importing always creates a fresh editable user theme (a new id,
`isBuiltIn` false), so it can never collide with or overwrite a built-in theme;
tokens left out fall back to their system semantic color.

Code-block panels keep their own light/dark/auto theme (see Code Blocks), and
the remaining feature colors (math, wikilinks, hashtags, alert kinds) are not
yet token-driven.

Full arbitrary-CSS theming of the *editor* is not offered: the editor is a
native renderer, not a web view, so it themes through this fixed token palette
rather than CSS. Arbitrary CSS is feasible only in the WebKit-based export
pipeline; custom export CSS is **Planned** (see the Export spec).

### Custom CSS themes and theme folder

**Status:** Planned

Presentation is driven by CSS, with each selectable theme corresponding to one
`.css` file in an app theme folder under
`~/Library/Application Support/<app-bundle-id>/Themes/`. Users install a theme
by copying its `.css` file and any companion resources (fonts, images) into that
folder and selecting it. A preferences action opens the theme folder. Theme
filenames avoid capital letters and special characters except hyphens; the
filename is converted into a readable menu label (for example
`my-first-theme.css` displays as "My First Theme"). A lighter "add custom CSS"
mechanism for small adjustments (font family, heading color) layers on top of a
theme rather than replacing it. The theme architecture is constrained so a
custom theme cannot destabilize the editor layout or the source-to-display
mapping.

### Theme import

**Status:** Planned

Importing a downloaded theme into the theme folder from within the app, rather
than only by copying files manually.

### Zoom

**Status:** Supported

Two distinct zoom modes; both affect display only (the Markdown file is never
rewritten):

- **Font-size zoom** changes the reading size and re-wraps the text. It is
  driven by the View menu and keyboard shortcuts (Zoom In, Zoom Out, Actual
  Size) and Command-scroll zoom (a physical mouse wheel), sharing one clamped
  editor font-size preference.
- **Canvas magnification** is pinch-to-zoom on trackpads: it scales the rendered
  surface around the gesture to inspect a region (a dense diagram, a wide
  figure) without reflowing the text. It is clamped with 1.0 as the floor, so a
  pinch-out only returns to the natural layout.

On macOS, text wrapping, centered margins, and block rendering share the width
inside the scrollbars. Changing between overlay and always-visible scrollbars
updates that width without requiring an edit. Canvas magnification retains the
pre-zoom width and margins even if a scrollbar appears during the gesture or
the window changes size; returning to 1.0 restores wrapping at the current
viewport width. Window resize continues to defer reflow until the resize settles.
The scrollable canvas keeps its document width before zoom begins, so the right
edge remains reachable by panning and content stays under the zoom anchor.

### Typography (font, size, line height)

**Status:** Supported

On iPhone and iPad, the Text Size menu, keyboard shortcuts, and Settings slider
adjust the same base size from 13 to 28 points. The editor applies the system
Dynamic Type scale to that value. A size change preserves the chosen theme,
fonts and remote-image setting.

Settings → Editor → Typography exposes the body **Font** (any installed family,
or "System Default"), a separate **Code Font** (fixed-pitch families only, or
the system monospace), a **Font Size** slider, and a **Line Height** slider. The
body font applies to prose, headings, emphasis, and table cells; the code font
applies to fenced/indented code blocks, inline code, and source mode. An
unresolvable saved family (e.g. an uninstalled font) falls back to the system
(or system monospace) font. All four persist and are covered by the Editor tab's
Reset to Defaults.

### Page layout

**Status:** Supported

The Mac editor and the iPhone and iPad editor take their spacing from the same
rules, in `MarkdownPageRhythm` and `MarkdownPageMetrics`. All measures grow with
the font size.

- The space between two blocks depends on what they are and on whether an empty
  line stands between them. An empty line has exactly the height of that space.
  Every edge, such as that of code, a table, a formula, a picture, or a callout, has the
  same distance to the text above and below it.
- More space stands above a heading than below it, so it belongs to what follows.
- Bullets, numbers, and checkboxes stand in one column, and the text of every
  kind of list starts at the same place. Everything inside a list item, such as code,
  a table, or a quote, starts where the text of the item starts.
- A wide picture is as wide as the column it stands in, like a table or code. A small one keeps
  its size.
- The text column has the chosen width, 680 points at first, and gets narrower only
  when the window has less room. On iPad it holds the same number of words in a line at every text
  size.

### Reading statistics and word count

**Status:** Supported

Hi Markdown computes reading-time and document statistics for the current
document. The toolbar status line stays visible with the live word count,
character count, and reading time, and shows detailed statistics (words,
characters with and without spaces, sentences, paragraphs, lines, reading time)
in a popover via View → Document Statistics. While a non-empty selection exists, the
status line also reports the selection's word and character count (CJK-aware,
spanning multiple selected ranges).

A configurable *default statistic* (letting the compact widget show one chosen
metric such as lines) remains **Planned**.

## Editing-mode workspace controls

### Focus mode

**Status:** Supported

Focus mode (⌃⌘O) dims everything except the active text unit to reduce
distraction.

### Typewriter mode

**Status:** Supported

Typewriter mode (⌃⌘T) keeps the active line vertically centered as the user
types.

### Active-line highlight

**Status:** Supported

The line containing the cursor is highlighted to keep the editing position
visible.

### Source-code mode

**Status:** Supported

A source-code mode (⌘/) shows the raw Markdown text instead of the rendered
view.

### Welcome view

**Status:** Supported

A window without a document offers New Document, Open…, and Open Folder…, up to
five recent documents, and up to three pinned or recent folders. A long name is
shortened in the middle, so that its version and its file type stay visible. The
view scrolls in a small window.

## macOS integration

### Document-based application

**Status:** Supported

Hi Markdown is a macOS document-based application built natively for Apple
Silicon, integrating with system document management for open, save, autosave,
and window restoration. It is registrable as the default handler for `.md` files
through LaunchServices and opens files passed via the standard `open` command;
no app-specific command-line interface is required.

### Rename, move, and duplicate

**Status:** Supported on Mac

`File → Rename…` and `File → Move To…` change the name or the folder of the file
of the active document, which stays open and is saved to its new place. A name
without a document extension keeps the present one. Nothing is ever replaced: a
taken name is an error, and a file that is open in another tab or window has to
be closed there first. The App Sandbox does not allow a new name for a file that
was opened by itself, outside a folder the person has opened; the system's save
panel then asks to confirm the new place. `File → Duplicate` makes a file
`Name copy` beside the first one, with the text of the editor, and opens it in a
new tab. Its pictures and links work there. Where the app may not add a file, the
copy is an unsaved document. All three need a document that has been saved.

A document that gets another place, by a command, by dragging in the sidebar, or
with its folder, keeps its pictures and links: relative addresses in it change so
that they lead to the same files as before. That goes for links, images, `<img src>`,
reference definitions, and the front matter keys `cover-image` and `root-url`, and
not for code, comments, and other HTML. A saved document stays saved, and text that
is not saved yet stays unsaved. Documents that are not open are changed too, with
their encoding and line ends. A link without a file at its old place stays as it
is: it can mean a file at the new place, or an address on a website that has the
document. An alert names the files that could not be changed, for example because
they are only in iCloud or in an encoding that the app does not write.

Other documents in the open folder can link to what was moved or renamed. The app
looks for such links and asks once whether to update them, with the number of
documents. Without such a link there is no question. The answer can be given for
good; Settings → General has it as `When a linked file is renamed or moved`: Ask,
Update links, or Leave links unchanged. All kinds of relative links and pictures
follow, and wikilinks to pages: a wikilink changes only if it would lead to
another page or to none. It keeps the number of folders that it names, and gets
more only if it needs them. Its label and its part stay.

A document that is open is changed in its tab, where that is one step of undo, and
saved like after any other change. Each file is read again just before it is
changed, so what somebody has written in the meantime is kept, and nothing else in
it changes. These links do not follow: wikilinks to files that are not pages, links
to a file that leaves the folder, links to one that comes into it from outside, and
those in documents that are only in iCloud.

Files that are dragged together move together, all of them or none, and count as
one change. While the sidebar has the keyboard, `Edit → Undo` (⌘Z) and Redo take
the last change there back: a move, a new name, or Move to Trash. The way back never
replaces a file that is at the old place by now; from the Trash it can be tried again
once that file has gone. After the Trash has been emptied, the change before it is
the next one that Undo takes back, and another file that has got the name in the
Trash stays there. The links do the same as they did with the change, without
another question. A window remembers these changes until its folder is closed or
changed. When another command, or another window, changes the place of a file, or
the file has been deleted, its earlier changes can no longer be undone.

Saving replaces the file at once, so that a crash leaves the old or the new text.
The new file keeps the creation date, the tags, the color, and everything else
that people and other apps have attached to it.

### Wikilinks

**Status:** Supported on Mac, iPhone and iPad

`[[Page]]` opens the document of that name. The app looks for it in this order:

1. beside the document that has the link,
2. from the top of the folder, for a name with folders such as `[[travel/Budget]]`,
3. anywhere in the folder. Of several, it takes the one with the shortest way from
   the document.

The folder is the one in the sidebar on Mac, and My Files or the folder that was
opened from Files on iPhone and iPad. Capital letters and the form of accented
letters make no difference. A name needs no extension; `md` comes before the other
document types. `[[Version 2.1]]` is a name and not a file type.

`[[Page#Part]]` opens the page at the heading, and `[[#Part]]` goes to a heading of
the same document. `[[Page|Label]]` shows the label. If there is a page with all of
the name, such as `Issue #12.md`, the link means that page and not a heading. A title
with a colon or a slash also finds the file that got its name from it:
`[[Meeting: Budget]]` leads to `Meeting Budget.md`.

A page that nobody has written yet is made beside the document, or in the folder
that the link names, and opens empty. Its file name is made as for every new
document: without slashes and colons, and without a dot at the start, which would
hide it. A file that exists is never replaced. While a part of the folder cannot be
read, nothing is made on iPhone and iPad, because the page may be there. On these
devices the new page goes away again when it is left without a word, with the
folders that were made for it. A missing picture is not made.

On the Mac a click works in the window that has the link, also when another window
is in front. There, `[[../Page]]` also opens an existing page outside the folder.

### Names while a wikilink is written

**Status:** Supported on Mac, iPhone and iPad

After the second bracket of `[[`, a list at the insertion point offers the
documents of the folder. It narrows with what is typed. A name matches when it has
the typed text; names that start with it come first, then names in which a word
does. Capital letters, accents and full-width letters make no difference. A slash
in the typed text searches the folders too. Without text the list starts with the
documents that were open last on Mac, or changed last on iPhone and iPad.

`[[Page#` offers the headings of that page, and `[[#` those of the document itself.
Of two headings with the same words only the first is offered, because the link
leads there.

Return or Tab writes the selected name, the arrow keys move the selection, Escape
closes the list for this link, and a click or a tap chooses a name. What is written
is the shortest text that leads to this document: its name, and folders in front of
it only where another document has the same name. The brackets are closed, a label
behind `|` stays, and one Undo takes the name back.

The list opens only while somebody writes. It does not open in code, formulas and
front matter, in table cells, or in a document outside the folder. While an input
method composes, it waits for the finished text. `【【` and `［［`, which Chinese and
Japanese keyboards write in the place of `[[`, become a link with its closing
brackets, and `】】` closes it. The Wikilink command on Mac, and **+ → Link to
Document** on iPhone and iPad, open the list too.

### Title-bar rename and folder navigation

**Status:** Partial

Command-clicking the title shows the folders above the current file, as in other
document apps. Rename is in the File menu; a name typed in the title bar itself
is **Planned**.

### Version browsing and Revert To

**Status:** Planned

Integration with native document versioning so users can browse and restore
previous versions through File → Revert To → Browse All Versions.

### System spelling, grammar, and substitutions

**Status:** Supported

The built-in macOS spelling and grammar checker is exposed through the Edit →
Spelling and Grammar menu (Show Spelling and Grammar, Check Spelling While
Typing, Check Grammar With Spelling, Correct Spelling Automatically), with
learned words stored in the system dictionary so they carry across applications.
macOS text substitutions (smart quotes, smart dashes, smart links, smart
copy/paste, text replacement) are toggleable from the Edit → Substitutions menu.
The menu items show a checkmark while an option is on. A choice made in a menu,
the context menu, or the Substitutions panel applies to every document and window
and is kept for the next launch. Checking spelling while typing and smart
copy/paste are on at first, the other options are off. Smart Punctuation, the
app's own option that knows code from text, is beside the Substitutions menu.

### Services

**Status:** Planned

Extension through the macOS Services menu, so helper services (for example
date/time insertion or common text operations) can act on the editor's
selection.

### Continuity Camera

**Status:** Planned

Inserting scanned documents, sketches, or photos captured from a nearby iPhone
or iPad directly into the document through macOS Continuity Camera.

### Dictionary look-up and link preview

**Status:** Planned

A three-finger trackpad tap to invoke word look-up and link previews, matching
standard macOS behavior.

### Finder context-menu "New Markdown File"

**Status:** Planned

A Finder extension that adds a "New Markdown File" entry to the file-manager
context menu.

### Share

**Status:** Planned

Sharing the current file, or selected text and images, through the macOS share
sheet under File → Share and from the context menu.

### Isolated, clearable configuration and cache

**Status:** Supported

Configuration, cache, and restorable state are stored in discrete standard
macOS locations — `~/Library/Application Support/<app-bundle-id>/`,
`~/Library/Caches/<app-bundle-id>/`,
`~/Library/Preferences/<app-bundle-id>.plist`, and
`~/Library/Saved Application State/<app-bundle-id>.savedState` — so that
removing them resets the app to a clean state and resolves corruption without
data loss, and the app uninstalls cleanly by deleting these paths plus the
bundle. The app must not become stuck infinitely re-restoring a file that
previously crashed it at launch.

### Telemetry

**Status:** Planned

Any anonymous telemetry defaults to disabled, consistent with an offline-first
app that declares no network or tracking entitlements.

## Sync

### File-based sync

**Status:** Supported

Hi Markdown does not ship a sync engine. Documents are plain `.md` files on
disk, so any file-syncing service — iCloud Drive, or another folder-syncing
service the user already uses — keeps them synchronized across devices with no
proprietary mechanism. A dedicated in-app sync engine is out of early scope.

### Image-assets management

**Status:** Planned

Managing images as document assets — copying or moving dropped or pasted images
into a configurable per-document assets folder and keeping relative-path
references consistent. Source-preserving local image preview and relative-path
resolution exist today; user-directed copy-to-assets-folder behavior is the
planned addition.

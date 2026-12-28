# Editing and Clipboard

This specification covers Hi Markdown's text-editing surface: the keyboard
shortcut set, formatting and wrap commands, list and blockquote continuation,
auto-pairing, smart punctuation, editing modes (focus, typewriter, source-code,
live preview), the clipboard family (the copy/paste variants and paste
sanitization), find and replace, spellcheck, line- and paragraph-level
movement, line sorting, and heading navigation. Each feature carries a status
line — `Supported`, `Partial`, or `Planned` — reflecting the
current implementation as recorded in the changelog and the Markdown feature
reference. File management, themes, export, and syntax rendering are specified
elsewhere.

## Keyboard shortcuts

Hi Markdown is a macOS-native editor. It binds keyboard shortcuts to insert and
modify styles and to perform editing and navigation operations. Each bound action
shows its shortcut on the right side of its menu-bar item. Users can rebind menu commands through
the system App Shortcuts mechanism (System Settings → Keyboard → Keyboard
Shortcuts → App Shortcuts: add the app, enter the exact menu command name, assign
a combination).

On iPadOS/iOS, a connected hardware keyboard exposes a subset of these as
discoverable key commands (hold Command to list them): Bold (⌘B), Italic (⌘I),
Inline Code (⌘E), Strikethrough (⌘⇧X), Highlight (⌘⇧H), Inline Math (⌘⌃M), Link
(⌘K), Code Block (⌘⌥C), Math Block (⌘⌥M), Clear Formatting (⌘\), Headings (⌘1–6,
⌘0 for body), Blockquote (⌘'), Bulleted/Numbered/Task lists (⌘⌥U/O/T), Indent and
Outdent (⌘] / ⌘[), and Find (⌘F). The combinations mirror the Mac bindings where
practical; a few differ to fit the touch editor's command set.

### File shortcuts

**Status:** Partial — core open/save/close and in-window new-tab commands are
Supported; reopen-closed is Supported for clean file tabs; new-window and
duplicate are Planned.

| Action | Shortcut |
| ------ | -------- |
| New | Command+N |
| New Tab | Command+T |
| Open | Command+O |
| Open Quickly | Command+Shift+P |
| Reopen Closed File | Command+Shift+T |
| Save | Command+S |
| Save As / Duplicate | Command+Shift+S |
| Preferences | Command+, |
| Close Document | Command+W |

### Edit shortcuts

**Status:** Supported — paragraph/line entry, cut/copy/paste, copy and paste as
plain text, select-all, select line (⌘L) and select word (⌘D), find/replace, the
table-scoped row/column commands, and the heading-jump commands.

| Action | Shortcut |
| ------ | -------- |
| New Paragraph | Return |
| New Line | Shift+Return |
| Cut | Command+X |
| Copy | Command+C |
| Paste | Command+V |
| Copy as Plain Text | Command+Shift+C |
| Paste As Plain Text | Command+Shift+V |
| Select All | Command+A |
| Select Line | Command+L |
| Select Word | Command+D |
| Duplicate Line | Command+Shift+D |
| Jump to Selection | Command+J |
| Find | Command+F |
| Find Next | Command+G / Return |
| Find Previous | Command+Shift+G / Shift+Return |
| Replace | Command+Option+F |

### Paragraph shortcuts

**Status:** Partial — headings (⌘0–⌘6, ⌘=/⌘-), code fences, math block,
blockquote, and lists are Supported; the table-insert and indent/outdent
table-aware bindings track the editing surface below.

| Action | Shortcut |
| ------ | -------- |
| Heading 1–6 | Command+1…6 |
| Increase Heading Level | Command+Option+] |
| Decrease Heading Level | Command+Option+[ |
| Table | Command+Option+T |
| Code Fences | Command+Option+C |
| Math Block | Command+Shift+M |
| Quote | Command+Option+' |
| Ordered List | Command+Option+O |
| Unordered List | Command+Option+U |
| Indent | Command+] / Tab |
| Outdent | Command+[ / Shift+Tab |

In formatted lists, Tab nests selected items under their preceding sibling.
Shift-Tab moves them up one level. These commands keep child items and
indented continuation lines attached to the item. A list item without a
preceding sibling stays at its current level when you press Tab.

### Format shortcuts

**Status:** Supported — strong, emphasis, underline, code, strikethrough,
hyperlink, image, and clear-format are all available. Underline has no native
Markdown delimiter, so ⌘U wraps the selection in `<u>…</u>` (the parser's
allow-listed underline tag) and toggles it back off when the selection is
already underlined.

| Action | Shortcut |
| ------ | -------- |
| Strong | Command+B |
| Emphasis | Command+I |
| Underline | Command+U |
| Code | Command+Control+C |
| Strike | Command+Shift+X |
| Hyperlink | Command+K |
| Image | Command+Shift+I |
| Clear Format | Command+\ |

Inline Code is bound to Command+Control+C and Strikethrough to Command+Shift+X (no
native Markdown delimiter forces a particular key, so a non-conflicting mnemonic
is used). Any binding can be changed through the macOS App Shortcuts mechanism.

### View shortcuts

**Status:** Supported — source-code mode (⌘/), focus mode (⌃⌘O), typewriter
mode (⌃⌘T), and editor zoom are Supported, as are the sidebar (⌃⌘S) and outline
(⌘⇧L) toggles and document tab switching (⌘⇧[ / ⌘⇧]). No command uses a function
key, because those change brightness and volume on a MacBook, or a shortcut that
macOS uses itself.

| Action | Shortcut |
| ------ | -------- |
| Show or Hide Sidebar | Command+Control+S |
| Toggle Outline | Command+Shift+L |
| Source Code Mode | Command+/ |
| Focus Mode | Command+Control+O |
| Typewriter Mode | Command+Control+T |
| Actual Size | Command+0 |
| Zoom In | Command+= |
| Zoom Out | Command+- |
| Previous Tab | Command+Shift+[ |
| Next Tab | Command+Shift+] |

Source Code Mode is also available in the window toolbar. Its toggle remains
selected while the editor displays raw Markdown source. On Mac, line numbers
appear as soon as a line is created, including on an empty document. Wrapped
continuations share the original line's number. The number of digits in the
gutter does not change where the source text wraps or where typing starts.

### Inline preview / autocomplete trigger

**Status:** Planned.

On macOS, pressing **Esc** opens an inline preview for inline math, an
autocomplete popover for emoji, and similar context-sensitive completions.

### Customize key bindings

**Status:** Planned.

Users can rebind menu-bar commands through macOS App Shortcuts. The command name
must match the visible menu item exactly, and the binding applies through the
native menu system without any Hi Markdown-specific key-binding file.

## Formatting and wrap commands

**Status:** Supported.

Selection-aware wrap commands toggle off on already-wrapped text: bold, italic,
strikethrough, Highlight (`==…==`, ⇧⌘H), inline code, Inline Math (`$…$`, ⌃⌘M),
Wikilink (`[[…]]`), and Toggle Comment (`<!-- … -->`, ⌘⌥/) for hiding draft
passages without deleting them. Block-level insertions wrap selected lines or
insert empty scaffolds at the caret: Code Block, Math Block (`$$ … $$`, ⇧⌘M),
Blockquote, Thematic Break, Footnote (with an auto-incrementing numeric label),
and Image. Heading shortcuts ⌘0–⌘6 set the level directly; ⌘= and ⌘- promote
and demote the current heading; Clear Format (⌘\) strips inline formatting from
the selection. All commands edit the `.md` source directly and apply paired
typing and deletion.

An inserted block (table, code, formula, divider, or callout on an empty line)
stands on lines of its own with a blank line on each side. It goes above a line
when the caret is at its start and below it otherwise, and it never cuts or
replaces written text. Code Block chosen as the *style* of a line turns the line
into code and drops its heading or list marker; inside a fenced block it removes
the fences.

With no selection, an inline format chosen on an empty line or between words
waits for the next typed text and applies to it. Choosing it again cancels it.
Inside code, commands that would write Markdown markers are unavailable.

On Mac, iPhone, and iPad, ⌘K creates a link or opens **Edit Link** when the
selection is already in a link. Insert → Link on iPhone and iPad does the same.
Use **Remove Link** to remove its Markdown markup. Pasting a URL over a linked
label updates the address and keeps the label and title. Editing a reference
link changes that occurrence of the link.

On iPhone and iPad, a new link starts in the **Add Link** form, and nothing is
written before it has an address. The selected words fill in the text; a
selected address fills in the address. Links in the selected words are flattened,
and brackets that would break the link are escaped. An address without a scheme
that names a web site or a mailbox gets `https://` or `mailto:`; file names,
paths, and `#headings` stay as typed. Without a text, a web address becomes
`<https://example.com>`. The form asks the system what *kind* of text the
clipboard holds and offers the system's Paste button for an address, so that
the clipboard is never read without the person's tap. Pasting an address over
selected words in the document makes the link at once. Each way is one undo step.

### Controls around the keyboard on iPhone and iPad

**Status:** Supported.

On iPhone, one bar above the keyboard shows all its controls at 44 points or
more, on a 375-point screen too: Text Styles, Bold, Italic, Task List, List,
Insert, Undo, and Hide Keyboard. In a list, Italic and Task List make room for
Decrease Indent and Increase Indent. A phone on its side shows every inline
style, the three lists, and Redo without a menu. Touch and hold Undo for Redo.

Text Styles opens a panel in the place and at the height of the keyboard: Title,
Heading, Subheading, and Body, the inline styles, Quote, and Code Block. It stays
open while several styles are chosen and marks those that apply at the caret.
Body takes a heading, list marker, quote, or code fence off the line. Insert
offers a picture, table, link, code block, formula, footnote, callout, and
divider. A formula goes into the line where there is text and becomes a block
on an empty line.

On iPad, the same commands stand in the system's shortcut bar beside the word
suggestions. The system's own Undo, Redo, and hide-keyboard controls are not
repeated. With a hardware keyboard, an iPhone keeps the bar at the bottom of the
screen, and an iPad shows its shortcut bar.

## List and blockquote continuation

**Status:** Supported.

Pressing Return inside a list item continues the list at the current nesting
depth: ordered markers increment, task checkboxes reset to unchecked. Return on
an empty item outdents one level and, at depth 0, exits the list. Tab and
Shift+Tab indent and outdent items. Definition lists continue with another
`: ` description line on Return from a non-empty description, and Return on an
empty description removes the marker and exits.

On Mac, `1.` and `1)` stay at the surrounding text's indent while you type the
marker. Space or Tab starts the list. Return puts the caret in the final layout
of the new item or paragraph, and Undo restores the selection from before
the edit. A prefix with more than nine digits remains text.

Toggling a task checkbox recognizes both `[x]` and `[X]` as completed and
writes lowercase `[x]` when completing. An authored capital `[X]` therefore
becomes `[x]` after a toggle round-trip: the unchecked form `[ ]` carries no
case, so plain Markdown cannot preserve the original character through it.

A line has one type. The list, heading, and paragraph commands replace its list
marker, checkbox, and `#` instead of adding to them, apply to every selected line,
and work behind the quote markers of a quoted line. A numbered task keeps its
checkbox when it becomes a bulleted one, and the other way round. Choosing the type
that all selected lines have already removes it. The body of a list item moves with
its text, so that nested items stay nested. A line joins the list beside it: it takes
over its marker and goes on with its numbers. Where a line leaves a list or quote, or
text follows a new one, a blank line keeps them apart. Rows of a table, thematic
breaks, titles of callouts, and definitions stay as they are.

Blockquote toggling wraps or unwraps the selected paragraph range. The
Paragraph > Alert submenu's five toggles (Note, Tip, Important, Warning,
Caution) behave the same way: invoking one wraps the selected lines into a
`> [!KIND]` callout, invoking the active kind again removes it, and invoking a
different kind switches the marker in place.

In source-code mode, Return continues lists correctly and Shift+Tab outdents
selected content.

A lone newline arriving through the text-change delegate is treated as Return
(IME commits and accessibility input insert Return that way), except during
paste: pasting a one-newline clipboard inserts exactly that newline.

## Input method composition on iPhone and iPad

On iPhone and iPad, native input methods keep their marked text and selection
while the editor waits for the candidate. Confirming it updates the document
and outline. Autosave during composition writes the last committed text.
Closing or sharing the file commits the visible input first.

## Caret movement over concealed markup

**Status:** Supported.

Left/right arrow presses step over a concealed markup run in one press, so the
caret always moves visibly. Entering a span costs one press (its markup is
still concealed at that moment); leaving back out through the now-revealed
delimiters is per-character, because revealed markup is real editable text.
Revealing markup lengthens the line and shifts the following text — the
concealment is an attribute over the unchanged source, so the reveal has no
reserved width. Clicks, Home, and vertical landings inside a permanently
concealed block marker (heading `# `, bullet, checkbox, quote `> `) snap to
the content start; the markers never reveal, so a caret inside them would be
invisible and typing there would rewrite the marker.

Lists nest in indentation columns where a tab counts as one column, matching
the Tab/Shift-Tab indentation steps; space indentation is the recommended
form, and mixing tabs and spaces at one visual level separates the runs that
ordered-list renumbering maintains.

Structural editing repairs the numbering only in ordered runs whose items the
edit changes. Continuing a nested list preserves the parent numbering. Removing
an item repairs its surviving siblings, including across blank lines. Numbers
authored in separate runs are preserved verbatim on both platforms. A quote at
the list's own indentation separates the runs around it, while a quote nested
under an item can continue that item.

The starting number belongs to the list. When its first item is removed or
reordered, the surviving list keeps that start. If an edit splits a list, the
new fragment begins at its own first marker. On Mac, Delete Line keeps the
caret on the immediate next line, at the equivalent body position when both
lines are numbered items. A shorter destination clamps the caret to the end
of its content.

On Mac, a structural command publishes the document and selection together
after all its replacements are done. Undo and Redo do the same after restoring
the selection, so the outline and status bar see the final location.

## Paragraph break and merge

**Status:** Supported.

In a plain prose paragraph (or heading), Return inserts a paragraph break — a
blank line — so one press starts a new paragraph instead of a single-newline
soft break that would render as a space.

Deleting the line break between two lines is the inverse and joins their
displayed text in one press, whatever the source has in between:

- Forward Delete and Control-K at the end of a line, and Option-Forward Delete
  in front of a line with a marker, remove the blank lines and the quote, list,
  task, or heading marker of the next line. Its text goes on in the block of the
  first line. What is inside a joined list item moves with it, and ordered items
  are numbered again.
- Backspace at the start of a paragraph joins it to the paragraph, heading, list
  item, or quote above.
- With a marker in front of the caret, Backspace removes the marker or outdents
  the item first. Option-Delete and Command-Delete do the same there.
- Deleting, cutting, typing, or pasting over a selection that ends behind a line break
  removes the marker of the next line too, so `- - b` cannot appear. In front of
  a table or another block without text, the line break stays. Ordered items
  below a deleted one are numbered again.
- Code, math, tables, pictures, and rules are not joined to text; see below. At
  the end of the title of a callout, or of the text above a callout, forward
  deletion changes nothing.

On iPhone and iPad, this applies to a hardware keyboard.

In the Mac visual editor, Return inside a link or an emphasized span keeps
the formatting on both sides of the split. The two link fragments keep the
original destination and title. Undo restores the original paragraph and
caret.

On iPhone and iPad, Backspace beside a rendered picture, table, formula,
diagram, or code block selects it, and the next Backspace deletes it.

In the Mac visual editor, Backspace or forward Delete can remove an extra
blank line next to a code, Mermaid, or display-math block. At a boundary
that would break the block, the first press selects it and the next deletes
the selection.

## Deleting formatted text from the caret

**Status:** Supported.

Deleting a word or a line from the caret (Option-Delete, Command-Delete,
Control-K and their forward forms) follows the displayed text, as deleting a
selection does. `MarkdownFormattedSelection.deletion(fromCaretAt:)` holds the
rules for Mac, iPhone, and iPad:

- Text that is gone takes its markers along, so no `**` stays behind without its
  partner and no `****` turns into a divider.
- A span that loses only a part keeps markers around the rest.
- When the caret was inside the span, its format is held for the text typed next.
- Backspace over the last character of a styled span does the same. A link keeps
  its address, because its text is often deleted only to be written again.
- Source Code Mode deletes exactly the characters it shows.

## Auto-pairing of brackets, quotes, and delimiters

**Status:** Supported

Typing an opening bracket, quote, or formatting delimiter (`*`, `_`, `` ` ``,
`"`, `'`, `[`, `(`) automatically inserts its closing counterpart and places the
caret between them; with a non-empty selection the pair wraps the selection; and
typing the closing character over an auto-inserted one steps past it rather than
duplicating it. Implemented by `MarkdownPairedDelimiterTyping`, invoked live from
the editor's `insertText`.

At the start of a paragraph, heading, quote, or list item, type emphasis marks
literally. This lets `***`, `* * *` and `___` become rules without adding a
closing run, and lets leading bold or italic text close with exactly the marks
you type. In the middle of text, consecutive emphasis keys grow the same
auto-pair. Space, Tab, and Return discard its generated closing run while the
pair is still empty. Backspace shortens a tracked run by one pair.

Backspace between an empty pair removes both sides; forward delete at its
opening removes the pair. Existing nonempty formatting is protected: a caret
between the markers of `**text**`, or between `**bold**` and `*italic*`, deletes
one source character through the native editor. Nested formatting receives the
same protection. A genuinely empty pair inside formatted content still deletes
as a pair. Literal pairs inside inline code are not treated as auto-pairs.

## Smart punctuation

**Status:** Supported.

Smart typography converts straight quotes to curly quotes, `--` to an en dash,
and a following `-` upgrades the en dash to an em dash (so `---` typed in
sequence becomes —), as the user types, opt-in from the Edit menu and off by
default. The conversion is **not** applied inside inline code or fenced/indented
code, where literal punctuation must be preserved, and never fires at line start
(so list markers and `---` thematic breaks are untouched). It rides the
typing-coalescing flow, so undo removes it together with the surrounding
keystrokes. A "Prefer em dashes over en dashes" option (Settings ▸ Editor ▸
Behavior, available while smart punctuation is on) makes `--` convert straight to
an em dash, skipping the intermediate en-dash step; with it on a third hyphen has
no en dash to upgrade and stays literal.

## Editing modes and live preview

### Live preview

**Status:** Partial.

Inline styles render as soon as their markup completes; block styles render as
the user types or after pressing Enter. Inline markers (e.g. `**`) display
intelligently near the caret while block-level markers (e.g. `###`, `- [x]`)
hide once the element is rendered. The text storage always equals the original
`.md` source — rendering hides, dims, or reveals markup via display attributes
and never substitutes the underlying characters. Inline rendering is Supported;
the precise "block renders after Enter" timing contract is not yet documented
as a guaranteed behavior, so the feature is marked Partial.

### Source-code mode

**Status:** Supported.

Source-code mode (⌘/) shows the raw Markdown source. In this mode the editor
recognizes the end of fenced code blocks, highlights links, continues lists on
Return, outdents with Shift+Tab, and provides a context menu. Scroll position is
preserved when switching between source-code and live-preview (hybrid) modes.

### Focus mode

**Status:** Supported.

Focus mode (⌃⌘O) dims all content except the sentence or block at the caret to
reduce distraction. A first-run notice explains the mode with a "never show
again" option.

### Typewriter mode

**Status:** Supported.

Typewriter mode (⌃⌘T) centers the insertion line as you type, including the first
and last lines of the document. Centering keeps the canvas's horizontal position
when magnified. You can scroll away from the insertion line to read before
resuming typing. A first-run notice explains the mode.

## Clipboard

### Copy and cut behavior

**Status:** Supported.

Standard Copy (⌘C), Cut (⌘X), and Paste (⌘V) operate on the current selection.
In the Mac visual editor, copying across formatting boundaries produces a
complete Markdown fragment. A copied reference link keeps its destination
when the reference definition falls outside the selection. Cutting or
replacing a visual selection preserves the formatting of the text that
remains. Source mode copies the selected Markdown as written.

When nothing is selected, Copy and Cut act line-wise on the caret's line.
Copy places
that whole line (including its trailing newline; a synthesized newline for an
unterminated last line) on the clipboard without changing the selection, and Cut
additionally removes the line, trimming the dangling newline when the line is the
document's last. Line-wise actions apply to the primary caret.

Cut and paste across multiple selections form one undo step. Undo restores the
original text and all original selection ranges; redo restores the edited text
and its final caret or selection.

### Copy as Markdown source

**Status:** Planned.

A "Copy as Markdown" action would place the selection's Markdown source on the
clipboard. It is unbound (⇧⌘C is taken by Copy as Plain Text); plain Copy (⌘C)
already copies the raw Markdown source, so this is a low-priority convenience. A
preference "Copy Markdown source by default" makes plain Copy emit Markdown
source rather than HTML.

### Copy as HTML Code

**Status:** Supported.

A "Copy as HTML Code" action places the rendered HTML markup of the selection on
the clipboard as literal plain text, for pasting into code-aware targets (a code
editor, a CMS field). This differs from "Copy as HTML", which writes the HTML
pasteboard flavor so rich targets receive formatted content; "Copy as HTML Code"
writes the `<h1>…` source itself. Like "Copy as HTML", it acts on the selection
and is a no-op when nothing is selected.

### Copy without theme styling

**Status:** Planned.

A "Copy without Theme Styling" action copies semantic HTML structure while
removing theme-specific presentation (color, font family, line height). It
respects the Markdown-source-by-default preference.

### Copy as plain text

**Status:** Supported.

Copy as Plain Text uses the surrounding document to interpret the selection.
On iPhone and iPad, select text and choose Copy as Plain Text after Paste in the edit menu,
or press Command+Shift+C on a hardware keyboard. Code keeps its literal
characters and indentation. Table rows use tabs between cells, including
empty cells. Copying complete rows also publishes tab-separated spreadsheet
data, with quotes around values that contain a tab, line break, or double
quote. Copying just the contents of a cell yields its ordinary text with any
line breaks intact. On macOS, multiple
selections are copied in document order, separated by a newline.

### Default copy format

**Status:** Supported on macOS.

Command+C copies Markdown source by default. The Editor preference for copying
plain text by default applies to selections and to whole-line copies when the
selection is empty. Copy as HTML is available as a separate command.

### Paste (smart HTML-to-Markdown)

**Status:** Supported.

Pasting clipboard content that carries an HTML payload converts it to Markdown
rather than dropping to flat text. The conversion handles headings, the
emphasis/strong/strike families, inline and fenced code (with language class),
links and images with titles, ordered and unordered nested lists, blockquotes,
thematic breaks, pipe tables with alignment, definition lists, sub/sup
shorthand, allow-listed inline HTML tags (`<kbd>`, `<u>`, `<ins>`, `<samp>`),
`<cite>`/`<var>` as italic and `<q>` as `"quoted"`, and figure/details block
separation, with HTML-entity decoding. Emphasis encoded via inline CSS
(`font-weight:bold`, `font-style:italic`, `text-decoration:line-through` /
`underline`, and `background-color` highlights) is recognized on both inline
`<span>` elements and single-paragraph block containers, so content from rich
web editors keeps its styling.

### Paste a spreadsheet selection

On Mac, iPhone, and iPad, a spreadsheet selection pastes as a Markdown table.
A rich HTML table preserves formatting and alignment. A tab-separated version
preserves spreadsheet values when the HTML contains only unstructured text.
With a plain-text clipboard, recognition requires at least two rows with a tab
between columns on every row. An explicit spreadsheet clipboard format also
supports a single row or column.

Quoted values can contain line breaks, tabs, and doubled quotation marks.
A line break inside a value stays inside its cell when reading, copying, or
editing the grid. On a hardware keyboard, Shift+Return inserts a line break and
Return saves the cell. On iPhone and iPad, the onscreen Return key inserts a
line break and Done saves the cell. The Markdown file stores cell line breaks
as `<br>` so each table row occupies one source line.

### Paste as plain text

**Status:** Supported.

Paste as plain text (⇧⌘V) inserts the clipboard's text flavor and skips
HTML-to-Markdown conversion. The visual editor still preserves the boundaries
of code blocks and inline code.

### Paste as Markdown source

**Status:** Planned.

A "Paste as Markdown source" action (default macOS shortcut ⌥⇧⌘V) treats the
clipboard's text as Markdown source and inserts it without re-escaping.

### Paste sanitization

**Status:** Supported.

During smart paste, inline punctuation and leading block markers in text content
are backslash-escaped so the result re-parses as a paragraph — a pasted "1."
does not become a list item, and a leading `#` does not become a heading.
Invisible C0/C1 control characters and DEL (the stray NUL, form feed, escape,
and C1 bytes that text copied from PDFs and terminals carries) are stripped
from pasted text before insertion, while tab, line feed, carriage return, and
format characters such as the zero-width joiner used in emoji/CJK sequences are
preserved so valid content is never mangled.

### Code-block-aware literal paste

**Status:** Supported.

Inside a fenced code block, the HTML-to-Markdown conversion is skipped and the
clipboard's plain text is pasted verbatim, so an HTML snippet copied for use as
literal code arrives unchanged. In the Mac visual editor, a pasted fence stays
inside the code block. The editor lengthens the surrounding delimiters when
needed and preserves the quote prefix for code in a blockquote or callout.
Undo restores both the pasted text and the delimiters in one step.

In the Mac visual editor, typing or pasting into inline code adjusts the
surrounding backticks when needed to keep the text in the span. Pasted line
breaks that would split the span into separate blocks become spaces. Source
Code Mode allows direct edits to the backticks and line breaks.

## Find and replace

**Status:** Supported

Find and replace within the current document use the native macOS find bar
(`NSTextFinder`, `usesFindBar = true`): Find (⌘F), Find Next (⌘G), Find Previous
(⇧⌘G), Use Selection for Find, and the find bar's Replace / Replace All /
Replace and Find / Select All Matches actions, all wired into the Edit menu's
Find submenu. The find bar keeps the query when switching tabs and searches
the active document. For text searches, Replace checks that the selected text
matches the query and its matching options. Replacements edit the source text
and refresh affected images and math on the next render pass. Undo and Redo
of multiple replacements return to a single caret at the original editing
position, adjusted for the replacements when redoing.

Cross-file search across the loaded folder is provided separately by
`Edit` → `Find` → `Find in Folder…` (⌘⇧F); see the Files/Workspace spec. The cross-file
palette offers its own case-sensitive, whole-word, and regular-expression
toggles alongside the in-document find bar's native options.

On iPhone and iPad, Find & Replace uses the system find panel.

In the visual editor on every platform, Replace All changes only the text the
page shows. Link addresses, image addresses, and Markdown markers stay as they
are. In source-code mode it changes every match in the file.

## Spellcheck

### macOS native spellcheck

**Status:** Supported.

Hi Markdown uses the native system spellcheck: continuous spell checking is on
(misspellings underlined) and the Edit → Spelling and Grammar panel and the
contextual menu work as in other macOS apps, including Learn / Ignore Spelling
and language selection. On the Mac, automatic spelling *correction* is
deliberately off, because words would change without the person's doing, and so
is grammar checking. Content-aware exclusions (below) suppress
checking over non-prose content; a dedicated in-app language/disable setting is
the remaining Planned refinement.

### Languages and auto-detect

**Status:** Partial.

The system spellchecker's multiple languages and "Automatic by Language" option
are reached through the standard contextual menu and the Spelling and Grammar
panel (the editor preserves AppKit's spelling menu items). A dedicated in-app
global setting to pin the default language or disable spellcheck is Planned.
Chinese and Japanese have no system spellcheck; the active checker applies to
the words it recognizes.

### Custom dictionary (learn / unlearn)

**Status:** Supported.

Right-clicking a word the checker flags offers the system "Learn Spelling" and
"Ignore Spelling" actions (the editor's contextual menu is built on AppKit's, so
these appear automatically); learned words are managed through the Spelling and
Grammar panel. This is the macOS-wide user dictionary, shared across apps.

### Spellcheck exclusions

**Status:** Supported.

Spellcheck is suppressed over non-prose content so technical writing isn't
buried under false misspellings. The excluded ranges, recomputed each render and
applied as AppKit temporary attributes, cover: fenced and indented code blocks,
inline code spans, math blocks and inline math, front matter, raw HTML blocks
and HTML comments, reference definitions, image references (URL plus alt
metadata), and bare or angle-bracket URL autolinks. A bracketed `[text](url)`
link keeps its visible prose text checked — only the destination is non-prose,
and it sits outside the text. HTML entities (e.g. `&nbsp;`) and
footnote-definition labels are likewise ignored, and auto-capitalization is
disabled after and inside inline math.

### Spelling, capitals, and correction on iPhone and iPad

**Status:** Supported.

In prose, the software keyboard capitalizes sentences, marks misspelled words,
and suggests words. It also corrects them unless **Correct Spelling
Automatically** in Settings is off or the system's own Auto-Correction is. The
switch is on by default: people expect it from a phone keyboard, a correction is
visible, and one Undo or one press of Delete takes it back.

Nothing changes on its own where the characters are not natural language: fenced and
indented code, inline code, math, link and image addresses, reference
definitions, HTML tags and comments, front matter, a table's delimiter row, wiki
links, tags, `\commands`, and `:shortcodes:`. The text before the caret decides,
so a code span or an address that is still being typed counts already. The same
rules apply in table cells. In literal text, two spaces stay two spaces instead
of becoming a period.

The keyboard loads its settings again only when the caret crosses such a border,
after the keystroke is complete, and never while an input method composes text.
Its row of suggestions stays in literal text, because the bar above it would jump
otherwise; a suggestion there is used only when it is tapped. Behind the marker
of a list item, heading, or quote the keyboard starts with a capital letter.
With Smart Punctuation on, a corrected contraction gets a typographic apostrophe.

## Move line / paragraph up and down

**Status:** Supported.

Move Line Up (⌘⌥↑) and Move Line Down (⌘⌥↓) swap the line block touched by the
selection with the line above or below it, carrying the moved unit as a single
source edit and keeping the selection on the moved text. A partial selection is
expanded to the whole lines it spans; the first line cannot move up and the last
line cannot move down. Line endings are preserved, including the document's final
line when it has no trailing newline.

The Outline sidebar's "Move Section Up" / "Move Section Down" commands carry a
heading's whole subtree as one source-string edit and refuse to cross a parent
boundary.

## Sort lines

**Status:** Supported.

Sort Lines Ascending and Sort Lines Descending expand a partial selection to
whole lines and reorder them with a case-insensitive localized compare;
already-sorted text is a no-op. Within tables, Sort Column Ascending/Descending
reorders by a column, choosing numeric comparison when every cell parses as a
number and case-insensitive lexicographic comparison otherwise.

In Source Code Mode, moving, duplicating, deleting, and sorting lines preserve
the literal numbers on the remaining lines.

## Heading navigation

**Status:** Supported.

Previous Heading (⌃⌘↑) and Next Heading (⌃⌘↓) move the caret to the closest
heading boundary before or after the current position and scroll it into view.

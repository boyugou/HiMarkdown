# Changelog

All notable changes to Hi Markdown are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project aims
to adhere to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- On Mac, switching tabs during an autosave keeps the latest edit or undo. Hi Markdown also checks for line endings changed by other editors before saving.
- A window with many tabs reopens more smoothly. Opening a file again through a different path keeps the version you’re already editing.
- Fixed a Mac freeze when editing a mix of left-to-right and right-to-left text, emoji and inline formatting.
- You can type above or below a table, divider or table of contents at either end of a Mac document. Undo removes the first character and its new line together.
- Split a heading underlined with `===` or `---`, then press Backspace to rejoin it. The underline stays with the title.
- Typing the closing backticks of a code block uses the closing line the editor already added. On Mac, the arrow keys skip hidden backticks and list indentation when moving into code.
- Looking up a note with `[[` is faster in folders with thousands of matching names.
- Find in Folder shows the words around each match, even on a long line. It stops reading files once the results are full.
- On Mac, the first character you type after clicking a table cell goes into that cell. Cancelling a Chinese input candidate brings back the text you selected.
- Starting a new heading or quote keeps the caret aligned with the first letter. Text after a bold or italic phrase starts in the surrounding style.
- Opening a file in the background leaves your current tab and any text you’re still composing in place.
- Reopen with Encoding waits for any save in progress. If another app replaces the file without changing its date, Hi Markdown warns you before saving over it.
- On iPhone and iPad, you can tap the next table cell even if an image finishes loading while you type.
- Pressing Return in code or math inside a list preserves indentation and handles Windows line endings safely.
- Hi Markdown releases cached previews of embedded pictures when you close the last tab that uses them.

## [0.2.0] - 2026-12-27

### Added

- The iPhone and iPad keyboard capitalizes sentences, marks misspelled words, suggests words, and corrects them. Code, formulas, addresses, HTML, and front matter stay as typed. Correct Spelling Automatically in Settings turns the correction off.
- On iPhone and iPad, Insert adds a picture, table, link, code block, formula, footnote, callout, or divider. Underline is available too, also with ⌘U.
- On the Mac, Settings → Themes shows a short page in the selected theme, drawn by the editor. It changes with every color of a theme you edit.
- On the Mac, a window without a document lists recent folders below the recent documents.
- On the Mac, New Window (⌥⌘N) opens another window, and Open in New Window moves a document to a window of its own with its unsaved text, its insertion point, and its scroll position.
- On the Mac, the File menu has Rename…, Move To…, and Duplicate. The open document follows its file, and no other file is ever replaced.
- On the Mac, files and folders can be dragged to another folder of the sidebar. Open documents follow, and no other file is ever replaced. Undo (⌘Z) in the sidebar takes a move or a new name back.
- On the Mac, Undo (⌘Z) in the sidebar brings back what you moved to the Trash there, so Hi Markdown no longer asks first. ⌘⌫ moves the selected file or folder to the Trash.
- On the Mac, a document that you move keeps its pictures and links. Relative addresses in it change with its folder, also when a whole folder is moved.
- On the Mac, links in other documents follow a file or folder that you rename or move in the open folder, with `[[Page]]` links and pictures. Hi Markdown asks first and says how many documents have such links. Settings → General can answer for you, and Undo in the sidebar takes the links back too.
- On iPhone and iPad, links in other notes follow a note, picture, or folder that you rename or move, after a question. Settings can answer it for you. A renamed note keeps its links to itself.
- `[[Page]]` finds its page anywhere in the folder, and `[[Page#Part]]` opens it at that heading. On iPhone and iPad, a tap on such a link opens the page, or makes it when nobody has written it yet. Before, the Mac looked only beside the document and made an empty page there when the real one was in another folder.
- After `[[`, a list offers the documents of the folder and narrows as you type. `[[Page#` offers the headings of that page. Return or Tab writes the name, and Escape closes the list. On iPhone and iPad, **+ → Link to Document** does the same. `【【` from a Chinese or Japanese keyboard becomes `[[`.
- On the Mac, all windows return at the next launch with their documents, insertion points, scroll positions, folder, and sidebar. Files on a disk that is not connected return once it is.
- A new table on iPhone and iPad opens in its first cell. While a cell is edited, a menu adds, moves, and deletes rows and columns, aligns the column, and deletes the table.
- A PDF has the paper size, margins, and page numbers that you choose: in the save panel on Mac, and in the settings on iPhone and iPad. Each Heading 1 can start a new page.
- A PDF has bookmarks for its headings, which Preview and other apps show as a table of contents. Its title, author, subject, and keywords come from the document's front matter.
- Diagrams can be of every type in Mermaid 13, among them Kanban boards, packets, architectures, radar charts, treemaps, Venn and fishbone diagrams, and trees of files.
- `<div style="page-break-after:always"></div>` starts a new page in PDF files and in print.
- A picture that cannot be shown says why, beside its description or file name: the file was not found, the folder needs access, or the web address gave no picture. On the Mac, a click on it leads to the address in the source.

### Changed

- On iPhone, one bar above the keyboard shows all its controls without scrolling, and Text Styles opens Title, Heading, Subheading, Body, quotes, code, and the styles for words in place of the keyboard. On iPad, the commands are in the shortcut bar beside the word suggestions.
- Adding a link on iPhone and iPad asks for its text and address and offers to paste an address from the clipboard.
- Footnotes have numbers, raised in the text and beside each note, in the order in which the text refers to them. Every export uses the same numbers. The name of a note shows while the insertion point is in it.
- Documents have a new, calmer look on every device. The space between two paragraphs, around headings, lists, code, tables, pictures, and formulas follows one set of rules and grows with the text size.
- Bullets, numbers, and checkboxes stand in one column, and the text of all lists starts at the same place. Code, tables, and quotes in a list item start where its text starts.
- Headings stand out by size and space. The lines below the first two levels are gone.
- The text of quotes and callouts has the same color as the rest of the page, and gray text is easier to read.
- On the Mac, the text column has exactly the width you choose in Settings, 680 points at first. Before, it grew with the window.
- On iPad, the text column gets wider with larger text, so that a line holds as many words as before.
- An empty code block shows a small panel. Before, nothing showed that it was there.
- A wide picture is as wide as the text column, like tables and code. Before, it was 80 points narrower.
- Diagrams look like the page around them: they take the colors of the theme and the size of the text, have no background of their own, and are sharp at every size, also in exports. A diagram that names its own Mermaid theme keeps it.
- Exported web pages and PDF files follow the new look. A formula stands on the page without a gray box.
- On the Mac, the sidebar is one list with the open documents above the folder. The arrow keys move through it, Return opens a file, typing a name selects it, and a click on the name of a folder opens it. Two open documents of the same name show their folders.
- On the Mac, the page stays at least 420 points wide. In a narrow window, the outline gives way first and then the sidebar, and both return when there is room. Windows can be as narrow as 480 points.
- On the Mac, the outline is hidden until you show it. Its rows are more compact, it has no title, and only an outline of more than 15 headings has a filter.
- On the Mac, some shortcuts moved because the system uses the old ones, or because a MacBook has no free function keys: Code is Control-Command-C, Math Block is Shift-Command-M, Focus Mode is Control-Command-O, and Typewriter Mode is Control-Command-T.
- On the Mac, the Edit menu has one Find submenu that also holds Find in Folder, and Smart Punctuation is beside Substitutions. The View menu shows or hides the sidebar, also with Control-Command-S.
- On the Mac, Close (⌘W) closes the document, and then the empty window. Close Window (⇧⌘W) closes the window with all its documents. Both also work in Settings and Acknowledgements.
- On the Mac, the context menu offers Heading 4 to Heading 6.
- On the Mac, the notice for a file that another app changed or deleted says what that means for your edits and what each button does with them.
- On the Mac, every setting for code blocks is in Settings → Appearance, including the language of a new block, which was in Markdown.
- On the Mac, a window without a document has one main button and shortens long names in the middle, so that their endings stay visible.
- On the Mac, Acknowledgements lists each library with its license in readable paragraphs.
- A PDF has US Letter pages in the regions that use that paper and A4 pages elsewhere. Before, it was always A4 on Mac and always US Letter on iPhone and iPad.

### Fixed

- On the Mac, a folder that you have moved to the Trash no longer opens from there, at the next launch or from Recent Folders. Before, what you wrote in it was saved in the Trash and lost when you emptied it. New documents no longer go into a folder in the Trash, either.
- On the Mac, Save As brings a file back to the place where it was deleted, and Save asks for a place when the file is gone. Before, nothing happened.
- On the Mac, a saved document keeps the tags, the color, and the creation date of its file. Before, every save removed them. The same is true of text that a shortcut appends on iPhone and iPad.
- A document stays open when the window goes from one column to two: on a large iPhone turned on its side, and on an iPad when a narrow window is made wider. Before, it was saved and closed. Writing goes on where you were, in the text or in a table cell.
- Pasting an address over selected words on iPhone and iPad links them. Before, the words were replaced.
- On iPhone and iPad, Undo above the keyboard is available right after a change in a table cell. Before, the button stayed dimmed.
- On an iPad with a keyboard, ⌘. leaves a table cell without a change, as Escape does.
- On the Mac, a table cell that you edit has the color of its row. When the app was light and the system dark, every second row turned black with black text.
- Exported and shared files contain every Mermaid diagram on a busy device too. When a diagram was not drawn in time, the file had its source instead.
- User journeys show their labels, messages with `$$` in a sequence diagram are no longer missing, and dates on the axis of a Gantt chart no longer run into each other.
- An exported web page with a mistake in a diagram no longer loads a script from the web. The diagram stays code.
- On the Mac, the language list of a code block opens on the language that the block has. Before, Return right after opening it removed the language. A language that the app does not color is in the list too.
- On the Mac, the spelling and substitution items in the Edit menu show a checkmark while they are on, and a choice applies to all documents and is kept. Before, it was lost with the tab.
- The color behind highlighted words sits around the words and has rounded corners. On iPhone and iPad, so does the color behind inline code. Before, it stood too high.
- Indented code in a quote or a callout has a panel like other code.
- The language of a code block no longer covers a long last line of code. It stands in the top corner then, or is left out.
- The title in `<details><summary>Title</summary>` on one line is shown, and so is text behind `</details>`. Before, both disappeared from the editor.
- Links work in a PDF that is made on iPhone or iPad, both web addresses and links to a heading of the same document. In a PDF made on Mac, a link that continues on the next line no longer covers the text around it.
- On iPhone and iPad, a table that continues on the next page of a PDF repeats its column labels, and no row is cut in half.
- In a PDF or a printout, a heading is no longer the last line of a page, and a large picture is no longer missing or blurred.
- When a document has several long tables, the later ones fill their pages in a PDF too.
- In a PDF or a printout, the line above the footnotes stays with the first footnote.
- In PDF files, printouts, and web pages, finished tasks are easy to tell from open ones.
- On the Mac, a folder renamed in the sidebar gets exactly the name you type. Before, a period was added at the end.
- On the Mac, open and recently closed documents follow when their folder is renamed in the sidebar, in every window and also at the next launch. Before, the app said that their files were missing.
- On the Mac, a file or folder that is renamed or put in the Trash while the app saves is changed after the save is over. Before, the text could be written to the old place.
- On the Mac, New, Open, Open Recent, Open Folder, and files from the Finder work when no window is open.
- On the Mac, a file is open only once, also when it is opened through a link or with other capitals. Opening it again shows its window. Save As no longer replaces a file that is open in another tab.
- On the Mac, a folder that was closed can be opened again from Recent Folders.
- On the Mac, closing a document while an input method is composing text no longer brings its tab back, and the text is part of what Save, Rename, and the question about unsaved changes concern.
- On the Mac, a new name with a period, such as "Plan 2.1", keeps a document a Markdown file, so it stays in the sidebar.
- On the Mac, a file can no longer be renamed or saved to the name of an open document whose own file is gone. The text of that document would have been replaced.
- On the Mac, a document that was opened through a symbolic link is saved to the file behind the link. Before, a new file took the place of the link, and the original kept the old text.
- On the Mac, text that an input method is still composing no longer disappears when the window changes in the meantime, for example after an automatic save.
- A code block can start directly behind a list marker, as in `- ```swift`. It is shown and exported as code of that item. Before, the fence was text, and the items below could end up in a code block. Typing, Return, Backspace, pasting, and moving lines keep the code in its item, and Return behind the code starts the next item.
- Code in a list item that has no closing fence ends with the item, so it does not take in the rest of the document.
- Text behind a comment on the same line, as in `<!-- note --> text`, is shown and exported. Before, it disappeared.
- A line that only looks like a link definition, such as `[name]: address "title" and more`, stays visible. The same is true of one directly below other text. Before, these lines disappeared from exports.
- The address and the title of a link definition can be on lines of their own.
- Indented code can contain lines that look like a list. Indented code below a numbered item such as `10.` is code of that item.
- Code between fences that are indented by up to three spaces is no longer shifted to the right.
- Exports no longer move text into the quote above it when the quote ends with an empty `>` line, a heading, a divider, a table, or code.
- A backslash at the end of a text is shown, as in `C:\Users\`. It is a line break only when the text goes on in the next line.
- In exported Word documents, a line break made with two spaces no longer adds an empty line. In Word and RTF, one at the end of a paragraph no longer adds one either.
- In exports, two spaces break the line inside bold, italic, and other formatted text too.
- Raw HTML is kept in RTF exports. Before, it was left out with its text.
- The description of an exported picture, which screen readers read, contains no Markdown. The same is true of VoiceOver in the editor.
- Formats can go across the lines of an underlined heading of several lines.
- A divider, table, formula, code block, or callout that you insert stands between empty lines and never cuts your text. Before, a divider below a paragraph turned that paragraph into a heading.
- A table whose columns line up in the source keeps lining up when you change a cell or add, move, or delete a row or column.
- Code Block around text that contains fences uses a longer fence, and in a quote it stays in the quote.
- `\![text](address)` is an exclamation mark and a link.
- A heading directly behind a list marker, as in `- ## Title`, is shown and exported as a heading.
- Backspace at the start of a heading in a quote removes its `#` characters.
- Indented code in a quote or a callout is shown and exported as code.
- In Word exports, code in a quote keeps its characters, such as `*`, and its fences are left out.

## [0.1.52] - 2026-12-23

### Fixed

- On iPhone and iPad, notes keep their links when you move a folder, or several notes that link to each other, into another folder. Before, a link out of the folder or to another of these notes became a long address that led nowhere, such as `../../var/mobile/…`.
- On the Mac, a click in a tall table cell no longer moves the page. Near the end of a document it could jump to another part of the cell.
- On iOS 18, an email link that you drop into a document gets the address as its text.
- On iPhone and iPad, the export of a long document to PDF no longer gives up after 15 seconds.
- When a document is open in two windows on iPad, a change that one window makes right after the other one was saved shows there at once.
- On older systems, two changes to a document in neighboring paragraphs come together without a question when a blank line between them moved.

## [0.1.51] - 2026-12-22

### Added

- On iPhone and iPad, documents outside the app are edited where they are. A file opened from the Files app, from iCloud Drive, or from another service keeps its place, and changes are saved there. Before, it was copied into My Files, and the original never changed.
- Add Folder in My Files shows a folder from iCloud Drive or another service beside the app's own, with its documents, subfolders, and search.
- When another device, app, or window changes a document that is open on iPhone or iPad, its change and what you typed come together. If both touch the same lines, the app asks what to keep: both versions, this one, or the other one.
- On iPad, a document opens in a window of its own from the menu of its row, or when its row is dragged to the edge of the screen.
- On iPhone and iPad, a new note takes its first line as its name, and a tap on the title renames a document while it is open.

### Changed

- Words, numbers, and dates in a wide table stay whole. Before, narrow columns split them, as in "Coun t" and "349 9", and Chinese could stand in lines of one character. When there is too little room, the table gets a little smaller first.
- My Files on iPhone starts a new note with one tap, with a button beside the search field. Everything else is in one menu at the top. Selecting shows a check circle in every row, the number of selected items, and Select All.
- The Share button on iPhone and iPad offers the Markdown document, a PDF, a web page, and an EPUB book, and shows progress while a file is made.
- The welcome document on iPhone and iPad is something to try out, and it is in the language of the device.
- Text and lists scroll beneath the bars on iPhone and iPad.
- Where an iPad window has no room for the outline beside the text, it opens as a popover and no longer covers the page.
- A heading has its final size as soon as `#` and a space are typed, so that the line no longer jumps with the first letter.
- A new note that is closed without a word in it leaves no empty file behind on iPhone and iPad.
- Deleted documents and folders go to Recently Deleted in the Files app on iPhone and iPad. Before, they were gone after a few seconds.
- My Files lists every kind of file that the app opens, including `.markdown` and `.txt`, and shows which documents are not downloaded yet.
- Sorting by date starts with the latest document, and sorting by size with the largest.

### Fixed

- On iPhone and iPad, a change that another device made while the app was in the background is no longer written over, and typing is no longer lost when the same document changes elsewhere or is open in two windows.
- Typing on iPhone and iPad is saved two seconds after the last key, and every ten seconds while you keep typing. It took fifteen seconds, and typing without a pause was not saved at all.
- If the file of an open document disappears, the text goes into a new file at the same place. If that is impossible, the app says so and offers a copy in My Files.
- On iPhone and iPad, a name with a slash or a dot at the start no longer moves a document to another folder or hides it, and two documents made at the same moment no longer replace each other.
- Opening a document from the Files app while Hi Markdown is not running no longer makes the iPhone and iPad app quit.
- A document that another device or app deletes while it is open is closed and stays deleted. Text that was not saved yet is kept.
- Sharing a document no longer changes its date.
- Going back to My Files after an edit takes effect at once. It took more than half a second.
- A document that is tapped while the list is still sliding back in on iPhone opens. Before, the list stayed.
- Rows in My Files keep their height when the list is refreshed.
- Choosing another type for a line replaces the one it has. Turning a bulleted list into a numbered one, a list item into a heading, or a heading into a list item kept the old marker, so that a second bullet, a `#`, or a `[ ]` was left in the text. What is inside a list item moves along and stays inside.
- In a quote, a list or heading starts inside the quote.
- The heading and paragraph commands change every selected line, not only the first one.
- Text taken out of a list or quote no longer becomes a part of the item above it when the document is exported or opened elsewhere.
- Pressing an arrow key right after a formatting shortcut no longer moves the cursor to the end of the line.

## [0.1.50] - 2026-12-22

### Fixed

- Forward Delete and Control-K at the end of a line join the next line to it as it is displayed. Before, its `-`, `1.`, `>`, or `#` became visible text in the middle of the line. What is inside a joined list item stays with it, and numbered items are numbered again. This also applies to a hardware keyboard on iPhone and iPad.
- Deleting, cutting, typing, or pasting over selected lines leaves no stray `-`, `1.`, `>`, or `#` in front of the next one, and the numbers of the items below follow.
- Backspace at the start of a paragraph joins it to the heading, list item, or quote above in one press.
- Option-Delete and Command-Delete at the start of a list item, quote, or heading remove its marker. Before, Option-Delete took the last word of the line above.
- In exported web pages and EPUB books, text below a numbered item stays in that item. Below `10.`, text indented by three spaces moved into item 9.

## [0.1.49] - 2026-12-22

### Fixed

- Formats work inside each other in every combination. Underlining a word in bold text showed `<u>` and `</u>`; the same happened with keys, subscripts, and superscripts in tags, and with an escaped character such as `\*`. Web and mail addresses in bold text are links, and pictures in bold text are shown.
- Table cells show formats inside each other too, such as italic text or a link in bold text, and the keys, subscripts, superscripts, emoji shortcodes, wiki links, tags, and footnote references that appeared as Markdown before.
- Keys inside a key combination, as in `<kbd><kbd>Ctrl</kbd>+<kbd>S</kbd></kbd>`, are recognized. A long line of unclosed HTML tags no longer makes the app stop responding.
- Text in `<kbd>` and `<samp>` has the rounded background of inline code. With the System theme, it had none that could be seen.
- Highlighted text can contain an equals sign, as in `==x = 1==`, and struck-through text a tilde, as in `~~5~6 days~~`.
- A web address next to Chinese, Japanese, or Korean text is recognized without a space and ends at the punctuation behind it. The same is true of mail addresses.
- The tildes, equals signs, and colons of a web address are shown as part of it.
- An emoji, formula, or ruby text in the text of a link no longer has a stray character under it.
- The word count leaves out markup and addresses inside bold text and links.
- In exported Word documents, text in `<kbd>` keeps its formats. In RTF, it has a monospaced font.
- Deleting a word or a line with Option-Delete, Command-Delete, or Control-K keeps the formatting around it whole. Before, `**` or another marker could stay behind without its partner, and a bold word alone in its line could turn into a divider. This also applies to a hardware keyboard on iPhone and iPad.
- Deleting all of a bold, italic, or otherwise formatted word removes its markers at once. What you type next is formatted like the word you deleted.

## [0.1.48] - 2026-12-22

### Changed

- Typing in a long document is as fast in callouts, code blocks, formulas, footnotes, definition lists, tables, and comments as in ordinary paragraphs. In a document of 500 KB, a key took about a third of a second there on a Mac and now takes a few milliseconds. The same is true of Return, of pasted lines, and of deleted markup, on Mac, iPhone, and iPad.

### Fixed

- A callout ends where a code block or formula interrupts the quote. Before, the callout went on behind it when more quoted lines followed.
- On Mac, changing `root-url` in the front matter updates every picture that uses it.

## [0.1.47] - 2026-12-22

### Fixed

- On Mac, PDFs and printed pages are light with the System theme too, while the system is dark. 0.1.46 did this only for a light and a dark theme that take turns.
- An exported web page keeps its text large on a phone. Before, one wide table, long formula, or long web address made the whole page wide, and the phone showed all of it smaller. A wide table or formula now scrolls on its own.
- On Mac, a web page exported with a theme that follows the system is light or dark like the system of whoever reads it. Before, it kept the appearance of the Mac that made it.
- On Mac, exported code blocks have their outline and inline code its background in every theme, and the lines of tables are as light as in the editor.
- Several Mermaid diagrams in one exported file keep their own colors. Before, diagrams with a style of the same name all took the color of the last one.
- Mermaid diagrams, links, and the titles of callouts are easy to see on dark exported pages.
- On Mac, a change that another app makes in the moment a file opens is no longer missed.

## [0.1.46] - 2026-12-22

### Fixed

- On Mac, a document a little longer than the window no longer freezes the app or draws its lines over each other. This happened when scroll bars were always visible, as they are with many mice.
- PDFs and printed pages show wide tables, long web addresses, and long formulas in full. What is too wide is drawn smaller. Before, columns at the right were missing, and on Mac the rest of the page became smaller.
- On Mac, a document exported as an image shows long lines of code and wide tables to their end.
- Formulas in exported files and on printed pages stand on the line of text around them, and a long numbered formula keeps both its ends.
- On Mac, PDFs and printed pages are light when the theme follows the system, also while the system is dark.
- Files shared from iPhone and iPad contain every Mermaid diagram, also those that you have not scrolled to.
- On Mac, diagrams no longer have an empty strip at the right and below.
- Mermaid diagrams appear on iPhone. Before, each one was a tall empty space. On iPad, tall diagrams are no longer cut off at the bottom.
- Emphasis is visible in Chinese, Japanese, Korean, Thai, Hindi, Arabic, and other text whose fonts have no italic: the letters are slanted.
- A table cell that is open for editing stays on its table when the window changes its width or the device turns. Before, it could move away from the table and stay there.
- A table cell shows all of a long text while you edit it. The editor grows over the rows next to it until you save the cell.

## [0.1.45] - 2026-12-22

### Right-to-left text

- Arabic, Hebrew, and other right-to-left text starts at the right edge. The first letter of each paragraph, heading, list item, quote, and callout decides, so one document can hold text in both directions.
- Bullets, checkboxes, quote bars, callout icons, and pictures stand at the side where their text starts. Code always starts at the left.
- A table whose first letter is right-to-left has its first column at the right. The arrow keys and the commands for columns to the left and right follow what you see.
- Exported HTML, EPUB, Word, and RTF files, printed pages, and PDFs keep these directions.

### Fixed

- On Mac, the app no longer closes when two open documents contain Arabic, Hindi, Thai, or similar text.
- The app no longer closes when a link address is cut in the middle of an emoji.
- Code inside a quote or callout appears exactly as it is written. Before, quote marks showed in it, and asterisks, backticks, links, and formulas in it were formatted or hidden.
- The last row of a table directly above a `---` line, and a row that starts with a colon, appear once, inside the table. Before, they also appeared as text below it.

## [0.1.44] - 2026-12-22

### Editing on iPhone and iPad

- The Link button and Command-K open the address of an existing link for editing, with a separate Remove Link action. Before, they removed the address.
- Bold, Italic, Strikethrough, and Inline Code chosen on an empty line or between words apply to what you type next.
- List, Task List, and Quote work on an empty line at the end of a document.
- Deleting next to a rendered picture, table, formula, or code block first selects it, so a second press removes it whole and never leaves broken Markdown behind.
- Return after inserting a photo starts a new line below it.
- Touch and hold inside a table opens the cell under your finger with that word selected.
- Opening another document while a table cell is open saves the cell and no longer closes the app.
- Undo after moving between table cells keeps the table a grid.
- Undo after Replace All leaves the caret in the right place, so typing continues where you expect.
- Typing after jumping to a heading from the outline brings the page back to the caret first.
- Paste comes before Copy as Plain Text in the selection menu, so it stays on the first page on iPhone.

### Reading and navigation on iPhone and iPad

- Links to other notes open them in Hi Markdown, at the linked heading when there is one.
- Inline formulas sit on the baseline of the text around them.
- My Files shows files added, renamed, or removed by other apps right away.
- A subfolder in My Files has a Back button, and the editor's own Back button is labeled My Files.
- The toolbar above the keyboard fades at an edge with more buttons, shows which formats are active, and dims those that do not apply inside code.
- The open document is marked with a light tint in My Files, so its icon and date stay readable.
- Every outline heading uses the same text color, so subheadings no longer look disabled.
- Sharing a Markdown file includes its local pictures.
- On iPad, the Add and Sort buttons stay in the toolbar of My Files in every language. In German and other languages with longer words, they were hidden in a menu.
- Every text of the app is translated into all 42 languages. Actions in Shortcuts are translated too, and Siri understands their phrases in the languages it speaks.

### On every platform

- Replace All changes the words you can see. Hidden link addresses and other concealed Markdown stay as they are until you reveal them.
- Formatting commands that would write Markdown into a code block are unavailable there.
- The caret is as tall as the text on its line. On iPhone and iPad it sat above the text of a heading and hung below the last line of a paragraph. On Mac it was short on the empty last line of a document.
- Tables, code blocks, callouts, and quote bars line up with the left edge of the text, and tables and callouts have room around them.
- All formulas in a document share one typeface. Before, simple formulas used the system font and others a math font. Formulas stay sharp at every zoom level, and keep their own colors, rules, and table lines, also in exports.
- A wide numbered formula no longer runs into its number, and display formulas have room around them.
- Editing a formula that has a label no longer shows an error in its preview.
- A command that a formula defines, such as with `\newcommand`, applies to its own document only, also in exports. Before, it changed formulas in other open documents. Editing a definition redraws every formula that uses it.
- Long documents open in a fraction of the time: 5 MB of Markdown takes about 3 seconds on Mac instead of more than 10. Documents with hundreds of formulas open faster too.
- On Mac, typing in a paragraph with bold, italic, code, or a formula no longer slows down as the document grows. Each pause in typing styled the whole document again, which took half a second at 1 MB.
- On Mac, Left Arrow and Control-B move from the start of a paragraph, heading, quote, or list item to the end of the line above. Before, the caret stayed where it was, or passed the first letter of the line without stopping.
- On Mac, the arrow keys no longer stop inside a hidden list marker, where typing broke the list, and Up Arrow passes a table instead of stopping below it.
- On Mac, moving the caret no longer closes the app when the text after a list marker or an empty line begins with a mark that joins the character before it, such as a Thai or Hindi vowel sign or the invisible selector left behind by an emoji.
- An inline HTML tag without its closing tag, such as `<kbd>`, affects its own paragraph only. Before, it could hide everything up to the next closing tag, with the paragraphs and code blocks in between.
- Bold Chinese, Japanese, and Korean words stay bold below a formula, diagram, or table that starts with an emoji.
- On Mac, removing or replacing a `$$` or code fence restyles everything it enclosed right away.
- On Mac, an edit that breaks or completes a table inside a quote restyles all of its rows right away.
- On Mac, tables and formula numbers have the right colors when Hi Markdown and the system use different appearances.
- On Mac, moving from a table cell to another control near the end of a long document keeps the page where it was.
- Long titles in a table of contents wrap to the page, and contents and outline titles show names such as `snake_case_name` as written.
- Exported PDFs from iPhone and iPad keep every page of a long document.
- Exported HTML and EPUB files state the language the document is written in. Set `lang` in the front matter to choose it yourself.
- On Mac, titles, fields, and rows line up in the sidebars, the welcome window, Quick Open, and the code language list.

## [0.1.43] - 2026-12-05

- Paste images and screenshots directly into a Markdown document on Mac, iPhone, and iPad.
- Paste a picture into a new Mac document before saving. If an attachment folder is unavailable, the pasted picture stays embedded in the Markdown file.

## [0.1.42] - 2026-12-04

- On Mac, heading links, the outline, and heading shortcuts land with the section visible below the heading. Jumps preserve usable horizontal panning at high zoom, and Previous Heading keeps moving past rendered headings. Typing after an outline jump preserves hidden heading delimiters.

## [0.1.41] - 2026-12-04

- On Mac, changing a code block’s language preserves its fence options and spacing. Accepting a language suggestion with Return moves to the code without splitting the options or adding a blank line before existing code.

## [0.1.40] - 2026-12-04

- Mac Typewriter Mode centers the actual insertion line from the first line to the last, including wrapped and empty lines. It keeps horizontal panning when zoomed and keeps the writing position after Markdown restyles the document.
- Typewriter Mode lets you scroll away to read and waits for input-method composition to finish before centering.

## [0.1.39] - 2026-12-04

- On Mac, right-click a rendered table cell to act on its row or column, including padded cells in short rows. The cell editor adds the same Table actions to its native context menu. Opening the menu keeps the current draft and viewport in place.
- Moving a table column across an empty padded cell carries the value to the displayed destination.

## [0.1.38] - 2026-12-04

- On Mac, a contents title underlines under the pointer, even when scrolling or editing brings it into place. The underline clears when you leave the editor or switch windows.
- Task checkboxes sit at the visual center of the task text across fonts and line spacing.
- The Mac table toolbar keeps column alignment and Insert Row Below at hand. Other actions are in the More menu, which holds every action in especially narrow panes. The toolbar follows the table after a resize and uses the editor's canvas colors.

## [0.1.37] - 2026-12-04

- Table cells keep their inline formatting while you edit, including across line breaks. The caret can sit at either edge of a link label without exposing its destination. A deletion aimed at concealed markup reveals it before editing.
- On Mac, a thin outline marks the active table cell without shifting its text. Inline formulas use editable LaTeX inside the cell editor.

## [0.1.36] - 2026-12-04

- On Mac, a contents title underlines on hover and responds to clicks over the title. Long titles fit the editor width.
- On Mac, task checkboxes share one target for the pointer, click, and VoiceOver. Task checkboxes inside block quotes can be toggled.
- Clicking between visible table cells keeps the document at the same scroll position.

## [0.1.35] - 2026-12-04

- Clicking or tapping formatted table text puts the caret at that text in the Markdown draft. This works across links, code, formulas, and line breaks, even when the draft wraps differently.

## [0.1.34] - 2026-12-04

- Long tables stay rendered as grids, including inside block quotes. The editor draws their visible rows and uses the same geometry for clicking and editing cells.
- On Mac, narrowing the window keeps the active table cell in view with its draft and selection. The editing field covers the saved text across the whole cell.
- On Mac, hovering a table of contents entry underlines it and shows a pointing hand. Task checkboxes align with the body text across fonts and line spacing.

## [0.1.33] - 2026-12-04

- On iPhone and iPad, Tab or the keyboard accessory’s plus button in the last cell saves the draft and adds the next row as one edit. The keyboard stays with the new cell. Undo restores the original cell and Redo returns to the new row.

## [0.1.32] - 2026-12-04

- On Mac, pressing Tab in the last cell of a table saves the draft and adds the next row as one edit. Undo returns focus to the previous cell and Redo restores the new row and puts the caret in its first cell.

## [0.1.31] - 2026-12-04

- On Mac, a structural edit such as continuing an ordered list updates the document and caret together. Undo and Redo restore the source and selection together, so the outline and status bar follow the finished edit.

## [0.1.30] - 2026-12-04

- A numbered list keeps its starting number when its first item is removed or moved. On Mac, deleting a line keeps the caret on the following line at the matching position in the item's text, even when the marker width changes.
- On Mac, line commands in Source Code Mode preserve literal list markers. On iPhone and iPad, a structured list edit updates the document and caret together.

## [0.1.29] - 2026-12-04

- Continuing, moving, indenting, or removing a numbered item updates the affected list and preserves the numbers you wrote in other lists. Editing a nested list keeps its parent numbering. A top-level quoted list separates the lists around it.

## [0.1.28] - 2026-12-04

- Type leading emphasis markers and thematic breaks literally, including spaced asterisk rules. Consecutive inline emphasis keys build one matching pair. Space, Tab, and Return discard the closing markers of an empty auto-pair, and Backspace shortens it by one pair.
- Wrapping a selection preserves its list, quote, or heading prefix. On Mac, typing prose on a rendered rule reveals the new text immediately.

## [0.1.27] - 2026-12-04

- On Mac, ordered lists wait for Space or Tab before changing the indent. Return puts the caret in its final position immediately, whether it continues the list or starts a paragraph. Undo and Redo restore the selection with the text.
- List editing preserves long numeric references and keeps numbered items on opposite sides of a rendered block in separate runs. Exiting an empty list item preserves neighboring line endings in mixed Markdown files.

## [0.1.26] - 2026-12-03

- On Mac, line numbers in Source Code Mode appear immediately on Return. Empty rows keep their numbers aligned before and after typing. Adding another digit to the line count keeps the caret, text column and wrapping steady.

## [0.1.25] - 2026-12-03

- Empty ATX headings keep their Markdown markers visible, including in quotes and after the caret moves away. Adding the first title character or deleting the last one updates the heading and the caret together.

## [0.1.24] - 2026-12-03

- On Mac, Return moves from a table into the next editable text, including quoted code, and preserves its Markdown markers. If only rendered blocks follow, it opens a paragraph below the table. Undo and Redo keep the cell edit and paragraph together.
- Horizontal rules keep their position below newly typed text while the next render updates.

## [0.1.23] - 2026-12-03

- On Mac, Return in a table at the end of a document opens a new paragraph below it. Undo restores the cell and paragraph break together, reopening the cell when there is no surrounding text.
- On iPhone and iPad, Done prepares a new paragraph below the last table, and hardware Return moves the caret there to continue writing. Undo and Redo handle the cell and paragraph break together.
- In iPhone and iPad build 29, Done and hardware Return also find the next editable text in the middle of a document. They leave table rows, quote and list prefixes, and code fences intact.

## [0.1.22] - 2026-12-03

- On Mac, Return after editing a table cell moves the caret to nearby editable text, skipping rendered blocks and keeping code fences intact. Escape discards the draft and uses the same caret destination.
- On Mac, a quoted table cell saves its draft if narrowing the window switches the grid to literal Markdown.

## [0.1.21] - 2026-12-03

- On Mac, Up and Down enter the nearest line of the next table cell and keep the caret aligned through short cells and wrapped lines.
- On Mac, the toolbar for a table at the start of the document sits above its header so every cell remains clickable.

## [0.1.20] - 2026-12-03

- On Mac, clicking blank space beside a rendered table places the caret in the nearby paragraph. If the table has no nearby text, the click opens the table for editing.
- On Mac, edit cells directly in quoted tables, including nested quotes. Tab creates a quoted row at the end, and cell edits keep the original quote markers and line endings.
- On iPhone and iPad, tap to edit cells in quoted tables. Tab adds a quoted row at the end. Cell edits preserve the original Markdown spelling and the document selection.

## [0.1.19] - 2026-12-03

- On Mac, a Find match inside a table is visible before the editor scrolls to it, including literal Markdown at table edges. Replace the match and keep typing in place. Moving the caret out restores the grid.
- Starting Find from a Mac table cell saves its draft and opens document search.

## [0.1.18] - 2026-12-03

- Saving a Mac table cell while composing text with an input method keeps the cell focused. Subsequent typing continues at the caret without replacing the saved characters.
- Extending a Mac selection into a rendered table, contents list, or horizontal rule selects the entire block, so typing replaces exactly what the highlight shows.

## [0.1.17] - 2026-12-03

- On Mac, switching Source Code Mode keeps the visible reading position when the caret is offscreen. Table rows keep their position across both views, including quoted tables and an open cell with a pending draft.
- On Mac, long drafts wrap inside a table cell at its displayed width. The active line stays visible inside the cell while you type, and the table reflows when you save the draft.
- Resizing the Mac editor keeps the insertion line of a rewrapped table draft visible inside its cell.
- A quoted table renders when a preceding line of quoted prose contains a pipe.

## [0.1.16] - 2026-12-03

- On Mac, pressing Tab into a tall cell brings the insertion line into view, even when only the top of the cell is visible.
- Clicking a table cell or moving with Tab reuses the rendered grid’s cell data. The editor refreshes stale tables before opening a cell.
- Clicking a table-of-contents entry immediately after an edit jumps to the heading’s current position.

## [0.1.15] - 2026-12-03

- Editing a table cell keeps neighboring Markdown intact and retains the original spelling of hard breaks during ordinary text edits.
- Clearing the last text in a table header or the first row of a headerless table keeps its grid and cell positions.

## [0.1.14] - 2026-12-03

- The empty line after a Mac display equation uses the document’s body typing style, including when it is the final line.
- On Mac, deleting toward a rendered table, contents list, or horizontal rule selects the block first. A second press removes the block and keeps the surrounding paragraphs separate.
- The Mac arrow keys use the rendered grid’s boundaries to pass over tables, including headerless tables and tables in quotes.

## [0.1.13] - 2026-12-03

- On Mac, typing a standalone closing `$$` or pressing Escape in a finished equation puts the caret on the following line. Clicking a rendered equation focuses its source for editing.
- Switching documents on Mac clears the previous table’s toolbar and command context.

## [0.1.12] - 2026-12-03

- On Mac, Tab nests a list item under the preceding item only when a valid parent exists. Indenting an item moves its children and indented body with it.
- Numbered sublists start at one when created by indenting. Changing the width of a list number keeps the body attached, and renumbering preserves the selection.
- List rendering and exports use the parent item's marker width to determine its children's level.

## [0.1.11] - 2026-12-03

- On Mac, Shift-Return inserts a line break within a paragraph, list item, or quote. Inside fenced code, it inserts a regular newline.
- The caret passes over rendered contents lists and horizontal rules when you move with the arrow keys.
- Word and paragraph selection at the edge of a rendered table now places the caret in adjacent text when available.

## [0.1.10] - 2026-12-02

- On Mac, pasting several screens of text now brings the end of the paste into view in both formatted and source modes.
- Empty lines inside fenced code blocks now keep their indentation and gutter number before you type. On Mac, a wrapped code line shows its number beside its first visual row.

## [0.1.9] - 2026-12-02

- On Mac, switching to source mode while editing a table cell now saves the draft to its own tab. This fixes a case where another open file could be overwritten.
- Undo and Redo stay in the active table cell. Changing a code block’s language and undoing it returns the selection to the code.
- Indenting a list item keeps the caret in that item. Leaving a list or quote creates a separate paragraph in the saved Markdown.
- The table of contents updates when a distant heading changes. Backspace preserves literal Markdown examples inside code, formulas, HTML and front matter.

## [0.1.8] - 2026-12-01

- Mac downloads now target Apple silicon and require macOS 15 Sequoia or later.

- On Mac, an open table cell stays aligned with its grid when the vertical
  scrollbar changes width. Its draft and text selection stay in place.

## [0.1.7] - 2026-12-01

- Mac table cells support the inline formatting menu and its keyboard shortcuts,
  including underline. Formatting accepts the current input-method candidate
  and keeps the edit in the cell until it is saved.

- On iPhone and iPad, the arrows above the keyboard move between table cells
  and save the current edit. A plus button in the last cell appends a row.
  Reloading the document after navigating closes the previous cell editor.

- On Mac, assistive tools can read the current table cell draft. Reopening
  its control keeps the selection, and a control from a previous tab cannot
  open a cell in the new document. Larger tables expose their cells with a
  single table parse per accessibility query.

## [0.1.6] - 2026-12-01

- Keep the insertion point visible while typing empty headings, quotes, code
  fences, and horizontal rules. Closing inline code, quoted text, and underscore
  emphasis preserves the Markdown you typed.
- Tab and arrow navigation between Mac table cells transfers keyboard focus
  immediately. Arrows stop at the outer edges. Return and Escape return focus
  to the document. Undoing a cell edit leaves a caret so the next keystroke
  cannot overwrite the entire row.
- Smart punctuation preserves Markdown table separators and quoted or indented
  horizontal rules. In prose, double hyphens still produce a typographic dash.
- Ordinary typing skips delimiter-matching work in long documents. Switching
  between documents with identical text ends the outgoing input-method composition.

## [0.1.5] - 2026-11-30

- On Mac, clicking repeatedly along a table divider keeps the edit inside the
  grid. Double-click selects a word in the cell. Moving to another cell saves
  the current draft and keeps the viewport in place.
- The native insertion point stays text-sized on a rendered table of contents,
  table grid, equation, or diagram. Long outlines keep their full height and
  each heading remains clickable.
- The Mac source gutter shows line 1 in an empty document and numbers a new
  line immediately on Return, including consecutive blank lines.

## [0.1.4] - 2026-11-30

- A folded Markdown mark is the new app icon on Mac, iPhone, and iPad. Its
  layers adapt to the system’s light, dark, clear, and tinted appearances.
- Pressing Return at the end of a paragraph keeps the insertion point on the
  new line as you start typing.
- In Mac source mode, the empty caret and placeholder start inside the text
  column. Typing the first character keeps the same gutter and line height.

- On iPhone and iPad, opening a My Files body search result brings the matching
  passage into view and briefly highlights it. The editor keeps your insertion
  point. My Files keeps your query and refreshes the results when you leave the
  document. Previews include matches deep in long lines, and body
  search now reads UTF-16 and UTF-32 documents with a byte-order mark.
- On iPhone and iPad, autosave and the document outline wait for the input
  method to confirm a candidate. Closing or sharing a document commits the
  visible text.
- Moving the caret with the outline open now reuses the heading list and
  highlights the current section without rebuilding the sidebar.
- On iPhone and iPad, selecting a heading in the outline or table of contents
  brings the section near the top and keeps your text selection. Scrolling
  the document also highlights the section you are reading.
- The iPad outline switches to a sheet when space is tight. A wide window
  restores the sidebar if you had it open, including after resizing while typing.
- The mobile outline shows formatted heading titles as readable text. Long
  titles wrap at your preferred text size, and the iPad sidebar scrolls above
  the keyboard.
- VoiceOver identifies heading levels and the current section in the outline.
  In the editor, its Headings and Links rotors move in both directions through
  the document, including links inside bold text and multiline headings.
- In My Files, empty-folder and search messages wrap and scroll with the list.
  You can read the last line above the iPad keyboard at the largest text size.
- Pasting a spreadsheet or saving an edited table cell on iOS preserves the
  Markdown delimiter row even when another field has keyboard focus.

## [0.1.3] - 2026-11-29

- Resize a Mac window while editing a table cell and the editor and toolbar
  follow the grid. The cell keeps its draft, selection, and undo history.
- Changing the writing theme updates the active cell's text, background, caret,
  and selection colors, including during Chinese input.

## [0.1.2] - 2026-11-29

- Each untitled Mac document now has its own autosave and recovery draft. You
  can switch between two new tabs and recover both documents independently.
- Pressing Command-S in a table cell saves the visible text to the open file
  and keeps your selection in the cell. Save All also includes pending cell edits.
- Switching or closing a tab commits its edited cell before the document changes.
  A queued cell editor can no longer take focus in the next document.

## [0.1.1] - 2026-11-29

Keep table-cell editing aligned with the rendered grid on standard-density Mac displays. Opening a cell now preserves a word that fits at the end of a line.

## [0.1.0] - 2026-11-29

First notarized macOS disk image for Apple silicon and Intel Macs.

### Editor responsiveness and input

- Full-document restyling updates attributes without replacing unchanged source
  characters, avoiding unnecessary text-edit notifications and layout work.
- On iPhone and iPad, a redraw preserves Redo after undoing a list edit.
  Moving the caret between distant paragraphs restyles the two affected regions.
- On iPhone and iPad, ordinary typing and backspacing in long documents
  reparse the affected paragraphs. Changing text size reuses the document parse.
- Replacing a styled word with the same plain text on iPhone or iPad restores
  the formatting specified by its Markdown markers.
- Text size controls on iPhone and iPad preserve the chosen theme, fonts,
  accessibility scaling, and remote-image preference. The menu reflects the
  current size limits when opened.
- Saving and reloading preserve the exact Unicode characters entered in prose
  and table cells, including visually identical forms of accented letters.
  On Mac, a change of this kind on disk also triggers the file conflict check.
- Text storage keeps attribute fixing local to edits and forwards native
  attribute queries directly, reducing the work per keystroke in long documents.
- Local rendering and reparse planning reuse source-range indexes, reducing
  repeated scans of earlier text when typing or moving the caret in long documents.
- Return, Command-Return, Tab, and Shift-Tab leave active input-method
  compositions to the system instead of continuing lists or indenting code
  while text is being composed.
- Undo and redo restore the exact selection after multi-selection cut and paste.
- Source Code Mode is available directly in the window toolbar, with a selected
  state while raw Markdown editing is active.
- Backspace and forward delete preserve the markers of nonempty formatting,
  including adjacent bold/italic spans and nested spans. Empty-pair deletion
  consults the editor's parse cache only when the surrounding text looks paired.
- On iOS, changing syntax settings invalidates cached nested formatting so
  toolbar state and editing guards immediately follow the selected rules.
- On iOS, table cell editing keeps the grid's font, text color, horizontal
  padding, and column alignment. Dedicated Cancel and Done controls discard or
  commit cell changes, with room for both controls above the screen edge.
- On iOS and iPadOS, table cells wrap while editing, with native caret placement
  and scrolling for long content. The editor fits above the keyboard, preserves
  drafts through rotation, and matches the displayed font size and row shade.
  Return, Tab, and Escape leave active input-method compositions to the system.
- iOS structured edits notify the document once, avoiding duplicate save work.
- On macOS, table cell text keeps the grid's horizontal inset and vertical
  alignment when editing, including short text beside a wrapped cell. Headerless
  cells keep the correct alternating row shade.
- Table grids wrap ordinary words at word boundaries on macOS, iOS, and iPadOS.
  Longer tokens still fold within the column, and the macOS cell editor uses
  the same wrapping policy as the rendered grid.
- Up and Down move within wrapped table cell text before moving between rows.
  Cell navigation, Return, and Escape leave active input-method compositions
  to the system.
- On macOS, the reading column and rendered blocks account for space occupied
  by always-visible scrollbars. Switching scrollbar styles updates the layout
  without an edit. Pinch zoom preserves the original wrap width and margins,
  including when a scrollbar appears during zoom or the window is resized.
  The full magnified canvas remains reachable by panning, and content stays
  under the zoom anchor.

### Markdown syntax and rendering

- Block elements: ATX and setext headings, blockquotes, ordered/unordered/task
  lists with depth-aware bullet glyphs and nested indentation, fenced and
  indented code blocks, thematic breaks, front matter, HTML comments, reference
  definitions, Markdown pipe tables (with column alignment), alert callouts
  (`> [!NOTE]` …), math blocks (`$$`, rendered natively for fraction/symbol/
  script and matrix-family/`cases` bodies and via a bundled JavaScriptCore
  MathJax build for everything else — `\sqrt`, alignment environments,
  arbitrary LaTeX, including multi-line bodies), footnote definitions,
  and the `[toc]` directive.
- Inline elements: strong, emphasis, strong-emphasis, inline code,
  strikethrough, highlight (`==`), links and images with optional titles
  (inline and reference: `[x](url "t")`, `[id]: url "t"`), autolinks, bare
  URLs, hard line breaks, backslash escapes, inline math (`$…$`, rendered with
  native Unicode symbols and super/subscripts, and stacked/radical constructs
  via the bundled MathJax renderer baselined to the text),
  subscript/superscript, `<u>` underline, allow-listed paired inline HTML tags
  (`<kbd>`, `<mark>`, `<sub>`, `<sup>`, `<ins>`, `<samp>`), ruby annotations
  (`<ruby>漢<rt>かん</rt></ruby>`, with the reading drawn above the base text),
  footnote references, wikilinks (`[[…]]`), hashtags, and emoji shortcodes
  (`:smile:`).
- Lists nest to any indentation depth; titles render as hover tooltips. HTML
  export follows CommonMark loose/tight semantics per list element and keeps
  indented continuation paragraphs inside their item — an unindented soft-
  wrap of an item's first paragraph merges into the item text with a soft
  break, not into a separate `<p>` block.
- Emphasis/strong, strike, and highlight delimiters respect CommonMark
  whitespace flanking — `2 * 3 * 4`, `a ~~ b ~~ c`, and `a == b == c` stay
  literal — and a backslash-escaped delimiter inside emphasis (`*a\*b*`)
  binds to the character it escapes, so the surrounding span covers the
  whole run. Asymmetric mixed-marker nesting where the closing run covers
  both delimiters (`**x *y***`, `*x **y***`) renders as nested HTML.
- Adjacent bold and italic text (`**bold***italic*`) renders with separate,
  correctly concealed markers. A delimiter-run parser handles punctuation,
  Unicode whitespace, ambiguous runs, and nesting consistently; markers inside
  inline code or math cannot consume surrounding emphasis. Combined triple
  markers export as emphasis surrounding strong text. This resolves 44
  previously tracked CommonMark examples.
- HTML export correctness: a blank line inside a blockquote opens a new
  paragraph (CommonMark example 207); indented code blocks keep blank
  lines together (example 109); `---\n\n---` renders as two horizontal
  rules instead of being mis-detected as empty YAML frontmatter; fenced
  code uses only the first token of the info string as the language tag;
  alert callouts render embedded tables, lists, math, fenced code,
  thematic breaks, and nested blockquotes as their proper containers; and
  unreferenced footnote definitions are dropped instead of producing a
  stray footnotes section.
- Raw HTML blocks opened by an allow-listed block-level tag (`<details>`,
  `<div>`, `<table>`, …) render as source in the editor and pass through
  verbatim on HTML export; executable/interactive tags stay escaped.
- Source fidelity: the text storage always equals the original `.md` source.
  Rendering hides, dims, or reveals markup via attributes and attachments and
  never substitutes the underlying characters.
- Syntax highlighting for fenced code blocks (Swift, Python, JavaScript /
  TypeScript, Go, C/C++, Java, Kotlin, C#, PHP, Rust, SQL, Ruby, YAML,
  TOML, JSON, Bash, Markdown, HTML, CSS), plus common language aliases (`py3`,
  `node`/`mjs`/`cjs`, `json5`/`jsonc`, `ksh`/`console`/`shell-session`,
  `htm`/`xhtml`, `kt`/`kts`, `cs`/`c#`, `rb`/`gemfile`/`rake`, …) resolving
  case-insensitively to their canonical highlighter.
- Headerless Markdown pipe tables: a delimiter row (`|---|---|---|`) directly followed by
  data rows renders as a table with an empty header band — a lenient extension
  over CommonMark, common in generated Markdown. Works in both the editor grid and
  HTML export.
- Optional LaTeX-style math delimiters `\(…\)` (inline) and `\[…\]` (display)
  in addition to `$`/`$$`, behind a Settings → Markdown toggle. Off by default
  because `\[…\]` collides with the common pattern of escaping a literal
  bracket (`\[draft\]`); on for users pasting from chat assistants or learning
  platforms.
- Each code block draws one rounded panel sized to itself: an empty `` ``` ``
  pair paints nothing while inactive (no stray thin pill), two back-to-back
  blocks stay two panels instead of fusing into one tall box, and adjacent
  panels meet flush rather than overlapping.
- A `` ```mermaid `` fenced block renders its diagram inline in the editor: the
  diagram is drawn by a bundled Mermaid build in an offscreen WebView (no
  network) and shown in place of the source while the cursor is outside the
  block; moving the cursor in reveals the editable Mermaid source.
- Base64 `data:` image URLs (`![alt](data:image/png;base64,…)`) render as
  inline image previews; the embedded source collapses under the image rather
  than spilling tens of kilobytes of text into the document.

### Editing

- Formatting commands (bold, italic, code, strikethrough, link, image,
  blockquote, headings, lists, code block, thematic break, hard line break,
  indent/outdent, task toggle) with paired typing and deletion.
- Alert/callout toggles (Paragraph > Alert): Note, Tip, Important, Warning,
  Caution wrap the selected lines into a `> [!KIND]` callout, remove it when
  the active kind is invoked again, or switch the kind in place.
- Heading shortcuts ⌘0–⌘6 and ⌘=/⌘- promote/demote; clear formatting (⌘\\).
- Table editing: Tab/Shift+Tab cell navigation, Cmd+Enter new row, insert/delete
  row and column (also via a right-click context menu), column alignment
  (left/center/right/clear), Format Table to align source-pipe widths while
  preserving alignment markers, and Sort Column Ascending/Descending with
  numeric vs lexicographic comparison chosen automatically.
- Outline sidebar: Move Section Up / Move Section Down on a heading's row
  context menu, carrying the whole subtree as one source-string edit while
  refusing to cross a parent boundary.
- Inline insertions: Inline Math (⌃⌘M) and Math Block (⌘⌥M), Highlight
  (⇧⌘H, `==…==`), Wikilink wrap, and Toggle Comment (⌘⌥/) that wraps the
  selection in `<!-- … -->` for hiding draft passages. All toggle off when
  invoked on already-wrapped text.
- Heading navigation: Previous Heading (⌃⌘↑) and Next Heading (⌃⌘↓)
  move the caret to the closest heading before / after the current
  position, scrolling it into view.
- Line operations: Sort Lines Ascending / Descending expand a partial
  selection to whole lines and reorder with a case-insensitive localised
  compare; already-sorted text is a no-op.
- Smart paste of HTML clipboard payloads: web content arrives as Markdown
  instead of flat plain text — headings, emphasis/strong/strike, inline and
  fenced code (with language class), links and images with titles, ordered
  / unordered nested lists, blockquotes, thematic breaks, pipe tables with
  alignment, definition lists, sup/sub shorthand, allow-listed inline HTML
  tags (`<kbd>`, `<u>`, `<ins>`, `<samp>`), `<cite>`/`<var>` as italic and
  `<q>` as `"quoted"`, figure/details block separation, and entity
  decoding. Emphasis encoded via inline CSS — `font-weight:bold`,
  `font-style:italic`, `text-decoration:line-through` /`underline`, and
  `background-color` (common word-processor and note-app highlight export) —
  is recognised on both inline `<span>` elements and single-paragraph block
  containers, so pasted rich-text content keeps its styling.
  Inline punctuation and leading block markers in text content are escaped
  so the result re-parses as a paragraph rather than misinterpreting prose
  as Markdown structure. Inside a code block the HTML conversion is skipped
  and the clipboard's plain text is pasted verbatim, so an HTML snippet
  copied for use as literal code arrives unchanged.
- List Return continues the item at its current nesting depth (incrementing
  ordered numbers, resetting task checkboxes); Return on an empty item outdents
  one level and exits at depth 0.
- Copy/Paste as plain text; select line (⌘L) and word (⌘D).
- Line-wise Cut/Copy: with no selection, ⌘C/⌘X act on the caret's whole line
  (including its trailing newline; a synthesized newline for an unterminated
  last line), the behavior of most code editors.
- Tab/Shift+Tab inside a fenced code block indents and outdents the touched
  line(s) by one unit (gated to code-block content; Tab keeps its default
  behavior in prose). Shift+Tab also outdents Markdown list items and
  blockquotes.
- Move Line Up/Down (⌘⌥↑/⌘⌥↓) swaps the line block touched by the selection
  with the line above/below, preserving CRLF and the document's
  terminator-less last line.
- Copy Code Block copies the content of the fenced code block at the caret
  (without the ``` fences). Copy as HTML Code copies the rendered HTML
  markup as literal plain text (for pasting into a code editor / CMS), distinct
  from Copy as HTML which writes the formatted HTML pasteboard flavor for
  rich-paste targets.
- Every structured edit registers as its own named undo step (Bold, Italic,
  Move Line Up/Down, Insert Row Above/Below, Indent, Cut, Paste, Toggle Task,
  Insert Image, Move Section Up/Down, …) and never coalesces into adjacent
  typing; typing-flow helpers (return-continues-list, paired-delimiter
  auto-completion, hard line break) still coalesce naturally with typing.

### Workspace and UX

- Welcome view, outline sidebar with active-section highlighting, tabbed
  Settings (General / Editor / Markdown / Themes / Appearance), focus mode
  (F8), typewriter mode (F9), active-line highlight, source-code mode (⌘/),
  reading-time and document-statistics, and Open Recent.
- User-editable color themes with JSON import/export so themes can be hand-
  or tool-authored. Each theme declares its appearance preference (System /
  Light / Dark) — the whole window (chrome + canvas) re-skins to the chosen
  side, so a fixed-background theme doesn't render near-black headings under
  the wrong system appearance. Built-in themes (System, Sepia, Solstice Light,
  Solstice Dark, High Contrast — black-on-white, every foreground clears
  WCAG AAA) curated with documented palettes. Locked by `BuiltInThemeContrastTests`.
- Match theme to system appearance option: assign separate Light and Dark
  theme slots that auto-switch when macOS (or the manual Appearance Mode)
  flips, driven by SwiftUI's `colorScheme`.
- Editor magnification through the View menu (Zoom In / Out / Actual Size),
  keyboard shortcuts, two-finger trackpad pinch, and Command + scroll-wheel
  — all routes share one clamped font-size preference, so the level persists
  and stays consistent across gestures.

### Export

- HTML, PDF (via WebKit), PNG, Word (.docx), Print, and RTF export.
  HTML export renders math through MathJax and `mermaid` code blocks as
  diagrams through Mermaid, injected only when the document uses them.
- `@media print` rules for PDF/Print: a 0.75 in `@page` margin so content
  isn't cut off at the paper edge, full page width (not the centered on-screen
  column), forced paper-light colors (so a dark-mode session doesn't print a
  dark background), `break-inside: avoid` on code blocks, tables, blockquotes,
  images, math, and diagrams, and `break-after: avoid` on headings so they
  aren't orphaned at the bottom of a page. PNG export (single screen-media
  image) is unaffected.
- Offline math in PDF/PNG: every math span and block is pre-rendered to
  inline SVG via the bundled JavaScriptCore MathJax renderer (the same path
  the editor uses) before the HTML reaches WebKit, so PDF/PNG of math
  documents render correctly with no dependency on a CDN script. The CDN
  script in `<head>` stays as a fallback.
- Math/Mermaid completion-wait in PDF/PNG export: when the document
  contains math or Mermaid, the exporter waits (up to 3 s) for
  `window.__mathReady` / `__mermaidReady` set by the export head's completion
  handlers, so the snapshot captures fully typeset output. Documents without
  math or diagrams add zero delay; failures resolve the flag too so a network
  problem times out promptly rather than hanging.
- Native EPUB export: a valid EPUB 3 package assembled in-process, with no
  external engine — the semantic HTML body normalized to well-formed XHTML,
  a table of contents built from the document's headings, local images
  bundled into the package, and math pre-rendered to inline SVG. Reachable
  from macOS (`Export as EPUB…`) and iOS (`Share as EPUB`).

### iOS / iPadOS app

- My Files uses the native, localized Add control for its creation menu,
  including its accessibility label.
- A document-browser UIKit app (`Apps/iOS`) over the same engine: WYSIWYG
  editing with the shared renderer (headings, emphasis, lists, checkboxes,
  quotes, syntax-highlighted code, table grids, offline MathJax math and
  Mermaid diagrams), structured typing through the shared EditorKit
  calculators (Return continuations and the prose paragraph break, the
  deletion chains, paired delimiters with closing-glide, code/math-gated
  smart punctuation, ordered-list renumbering, per-line multi-line wraps),
  and a parse memo plus a windowed selection-only apply pinned against
  full renders by differential tests.
- Touch interactions: tap to toggle task checkboxes (nearest-box hit with
  finger slop), in-place table cell editing with hardware-keyboard
  Tab/Shift-Tab traversal (Tab past the last cell appends a row), a
  keyboard toolbar with undo/redo and formatting groups, and keyboard
  avoidance with interactive dismiss.
- Documents through `UIDocument` open-in-place (Files, iCloud Drive):
  remote-sync reverts push the new source into the editor, conflicts
  resolve keeping the current version, and save errors surface. Handoff
  between devices; per-scene open routing; two documents side by side in
  Split View on iPad.
- The system find & replace panel; full hardware-keyboard shortcut set on
  iPad (⌘B/I/K, ⌘E, ⌘⇧X, ⌘⌥U/O/T, ⌘', ⌘1–6, ⌘0).
- Share as HTML or PDF, rendered offline through the shared
  MarkdownExport emitters (math pre-rendered via JSCore MathJax; mermaid
  substituted from the editor's rendered diagrams).
- App icon, privacy manifest, and three test layers (unit, controller,
  XCUITest end-to-end including grid cell editing by touch).

### Reliability and packaging

- File open/save/Save As, dirty state, external-change detection,
  security-scoped bookmarks, file coordination, autosave with untitled-draft
  recovery, and native error alerts.
- App Store packaging audit: sandbox/file/bookmark entitlements, privacy
  manifest with no tracking, full icon size set, and a documented submission
  path (`docs/app-store-submission.md`).

### Performance

- Long-document parsing and rendering are linear in document size, scaling
  from 1 MB to 10 MB. Baselines and methodology are tracked in
  `docs/performance.md`. Interactive editing uses an incremental
  reparse-window path so per-keystroke cost stays well within interactive
  latency on large files.
- Setext-heading detection, link-bracket scanning, and top-level export span
  selection all run in linear or near-linear time rather than scanning
  pairwise, so large documents with long lists, wide tables, unwrapped
  prose, or heavy inline-link density stay responsive.
- HTML→Markdown paste and HTML export recursion are both depth-capped, so
  pathologically deep nested HTML (from a paste source or from `.md` input)
  cannot overflow the render/export stack.

### Security

- HTML export sanitizes at the emit site. The exported document is rendered
  in WebKit (for PNG / PDF / Print) and shared as a file, so:
   - URL schemes in Markdown `[](…)` and `![](…)` are checked against an
     allow-list — `javascript:`, `vbscript:`, and non-image `data:` are
     clamped to `#`. Detection mirrors browser normalization — HTML entities
     decoded (`&#106;avascript:`), tab/CR/LF stripped (URL spec rule),
     leading C0/space dropped, scheme matched case-insensitively.
     `data:image/*` is allowed.
   - Raw HTML blocks retain their allow-listed structural tags (`<details>`,
     `<div>`, `<table>`, …), but every event handler (`on*`) and `style`
     attribute is stripped from their attributes, and every `href` / `src`
     value is sanitized through the same URL clamp.
- Wikilink / workspace path containment matches on path-component boundaries
  (`/notes` does not contain `/notesX`), so a wikilink target resolving to a
  sibling folder that merely shares the workspace directory's name prefix is
  rejected rather than treated as inside the workspace.

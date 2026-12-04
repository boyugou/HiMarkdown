# Mac WYSIWYG observations

Manual testing on 2026-12-01 using Hi Markdown 0.1.8 (13) from TestFlight on macOS 27.2.1. The reference editor was tested with its existing user preferences, which include enabled Markdown extensions. Observations use disposable untitled documents.

## Repair verification on the Mac development build

- Indenting the middle bullet reproduced the wrong-item insertion through AppKit. The same typing sequence now stays in the intended item for bullets, task items and outdent.
- The workspace now rejects writes to another document session. A native editor regression test commits a changed cell during a source-mode switch and checks that its new text survives the view update. An isolated sandboxed Mac app kept both tabs during the original two-tab reproduction. Both the shortcut and toolbar switch committed the visible draft to the untitled tab. The named file retained its original bytes.
- Command-Z in the second cell now undoes its typing and keeps focus there. Command-Shift-Z restores its draft. Both shortcuts were exercised in the packaged Mac app with a committed edit in the preceding cell.
- Undoing or redoing a code-language change now restores the code-body selection. An AppKit regression types after each action and verifies the fence and code survive.
- Editing a heading more than 5,000 characters away now updates its rendered contents entry and the jump offset for the following heading. The editor invalidates the contents directive alongside the edited paragraph.
- Leaving a top-level list, task or quote with Return or Backspace now preserves a paragraph boundary in the saved Markdown. Edit tests check the next typed character and caret with LF, CRLF and CR endings. Pandoc’s CommonMark reader verified the following paragraph renders outside the container in all ten LF and CRLF examples.
- AppKit Backspace tests reproduced seven cases where literal text lost a whole Markdown marker or trailing spaces. Code samples, formulas, YAML, raw HTML and HTML comments now retain the other characters. In source mode, deleting a newline after two spaces also preserves those spaces.
- A 35-paragraph paste left the caret below a 480-point viewport in all four native reproductions. The clipboard edit now reveals its final selection after layout in formatted and source modes, both at EOF and in the middle of a document. Changing tabs cancels that pending scroll.
- In a fenced code block, typing the first character on an empty line used to shift it 56 points to the right. Native layout and gutter drawing checks now give empty lines 1 and 2 their number and their final insertion column before typing, with LF and CRLF documents.
- A native Shift-Return event now uses the Writing menu’s hard-line-break edit. Paragraphs, list items and quotes keep their structure, and fenced code receives a plain newline.
- Arrow keys now pass through generated contents and horizontal rules to editable text. A plain click outside a contents link also targets the surrounding text. Tests verify navigation in both directions, consecutive generated blocks and end-of-document positions while preserving the original markers.
- Native word and paragraph selection over the hidden table carrier now lands in the adjoining body text when available. In both tests, typing next preserves every table row and inserts into the following paragraph.
- Tab now nests selected list items under a preceding sibling at its actual content column, starts a new ordered sublist at one, and carries child items and indented continuation lines along. The native event test checks the resulting Markdown, the next typed character, and a second Tab where there is no new parent. Renderer and independent CommonMark checks agree on the tested parent and child levels.
- When ordered numbering crosses a digit boundary, the item’s body moves with the new content column. Tests cover growth and shrinkage with children, continuation lines, a native caret, and a multi-line selection.
- AppKit Return and Delete Line previously renumbered independent lists. The native regression checks that other lists keep their exact numbers through typing, Undo and Redo, including around a top-level quote and when the edited item is in a nested list. Deleting a middle item still updates its siblings in a loose list with CRLF endings.
- Deleting or moving the first item of a list beginning at 9 now keeps the start at 9. Native tests exercise the 9/10 width change, continued typing, child indentation and Undo/Redo. Delete Line also keeps the caret within a short following line, including one containing a composed emoji.
- Typing the final `$` in a standalone closing fence now leaves the caret on the following editable line. AppKit tests type prose immediately afterwards with LF and CRLF, at the end of the file and before existing text. The extra line at the end of the file now uses the body typing font. Reaching the end of an existing fence by navigation keeps the equation editable until the caret leaves that line. Clicking the rendered equation restores keyboard focus from the search field.
- Changing tabs clears the previous table’s toolbar and command context, including when both tabs have the same source. The native test also verifies an empty replacement followed by switching to source mode.
- Deleting toward a rendered table, table of contents, or rule selects the visible block first. Native tests verify that a second press removes the block, preserves the surrounding paragraphs, and behaves the same with LF and CRLF. Replacing a table with prose clears the old grid target before a subsequent delete command can select it.
- A native borderless-table edit preserves the original break tag, neighboring cell text, mixed line endings, and UTF-8 BOM through save and undo. Clearing a header cell with Return keeps the empty header available at the same grid position.
- Cell clicks, Tab and VoiceOver read cell data from the rendered grid. Offscreen AppKit tests verify a click before the scheduled render opens the updated cell, restored source bytes leave the grid interactive, and edits above a table keep its cell targets aligned.
- Clicking an already visible contents entry immediately after inserting a paragraph jumps to the heading’s new offset. The offscreen AppKit test clicks before the scheduled render can run.
- In a short viewport, Tab could open a wrapped cell with the insertion line more than 300 points below the visible area. The Mac now uses the native field’s insertion line to reveal the keyboard destination. The AppKit regression also covers the empty cell in an appended row and a triple-click that selects a wrapped paragraph without leaving the clicked area.
- A cell that started with one line previously scrolled long prose horizontally until commit, when the grid wrapped it. The AppKit editor now wraps at the displayed column width. Native tests verify that draft growth leaves the surrounding grid in place, keeps the insertion line inside the cell, and commits the same Markdown.
- Narrowing the window from 720 to 340 points hid the insertion line in a long table draft. The editor now reveals it inside the cell after rewrapping. The AppKit test verifies the draft, source, caret offset, and first responder.
- Saving with marked text in a Mac table cell left the marked range active, so the next keystroke replaced the text that had just been saved. An offscreen AppKit regression reproduced the loss on typing and Tab. The fix accepts the composition and keeps the field and caret active. Saving a composition equal to the original cell leaves the source version unchanged.
- A range extended with Shift-arrow into a rendered table or contents list could include just one hidden character even while the view suggested the block was selected. AppKit now includes the entire block during user selection and drops it in one step when keyboard selection is reversed. Replacing the highlighted range, dragging across two blocks, selecting in source mode, and setting an exact search range are covered by regression tests.
- A Mac search result could scroll to a concealed table row, and starting Find from a cell removed the field without focusing the document. Native regressions verify focus handoff and exact replacement, including a match after a pending text edit and matches on quoted Markdown syntax.
- Switching Source Code Mode after scrolling away from the caret could leave the current section several screens above the viewport. The native editor now uses the visible reading line and keeps the same row in ordinary, headerless and quoted tables. Offscreen tests cover a dirty cell that changes earlier source offsets, a visible caret at a soft wrap, and switching from the middle of a rendered contents list.
- Right-clicking a rendered body row previously placed the document caret on a hidden separator, so Delete Row did nothing. Offscreen AppKit tests now route that command to the clicked row and exercise a padded cell, a live draft in an earlier table, and a menu left open across a tab change.

## Switching to source mode while a table cell is open overwrites another document

**Data loss, reproduced with disposable files.** An isolated copy of the TestFlight 0.1.8 (13) app was given its own bundle identifier and preferences, so it opened no existing personal documents. The original app and the isolated copy ran simultaneously.

1. Create a disposable file `hi-md-session-a.md` containing `# FILE A` and `Original A content.` Open it in the isolated app.
2. Press Command-N to create an untitled document. Paste a Markdown table with two columns and an `apple` cell.
3. Click `apple`, type `z` so the active cell reads `apzple`, and press Command-/ to switch to source mode while the cell remains active.
4. The untitled document disappears from the sidebar. The window switches to `hi-md-session-a.md`, but its editor displays the untitled table with `apzple`. The existing file on disk is automatically overwritten with those table bytes. Its original contents are lost.

The file's SHA-256 changed from `f898df00f9ce1e11bf6c94d174f39228cca84fc52ae0c85e4a4b203bb9e5377c` to `68c3902fa7c043076c3e3af3dff6e634b17ec0c116003f97b1a7d9770c6d9dc5`. A second unopened temporary file retained its original checksum. This controlled reproduction corroborates the earlier observation in which `Coastal Survey.md` was overwritten. That demo was restored from the iOS demo copy, matching the original text observed before testing.

Clicking the source-mode toolbar button with a changed table cell also switched the window to the first previously opened file and displayed the untitled table under that file’s name. This second run had two existing files and multiple untitled tabs. The first file still contained the prior test’s table bytes when checked after the UI transition, so a new disk write from this particular run was not established. The second file retained its original checksum. On a later interaction, the app displayed a document-conflict alert stating that it had not overwritten the file because it had changed on disk. This alert was observed after the prior test had already altered the same temporary file, so it does not negate the first confirmed overwrite.

Two controls in the same isolated session did not overwrite the second temporary file: switching modes in an untitled ordinary-text document, and opening a table cell without changing its text before switching modes. Both untitled documents remained in the sidebar and the second file retained its original checksum. These single runs narrow the observed trigger to a pending table-cell change in this scenario, but do not establish that other paths are safe.

Code paths to inspect, based on the 0.1.8 source rather than an instrumented trace:

- `ContentView.activeDocumentBinding` reads and writes `workspace.activeDocument`; the workspace setter replaces the current active array slot. `EditorWorkspaceView` passes `$document.text` into the editor.
- `MarkdownEditorCoordinator.textDidChange` writes the text view's whole string through its stored binding. `MarkdownEditorView.updateNSView` installs the document session and applies changed behavior options, including source mode. `ContentView` requests autosave when the active document changes.
- `finishEditingActiveTab()` posts a pending-cell commit before a tab switch. The code paths above are potential points to instrument for session identity and callback ordering. Their presence does not establish which callback caused the observed state transition.

The trigger and overwrite were observed, but the underlying implementation cause remains unverified. Use only disposable files to reproduce, and investigate document ownership and pending cell commits during the view-mode change.

## Undo in a second table cell discards its draft and undoes the first cell

1. Create a formatted table with a body row containing `Apple` and `First`.
2. Click `Apple`, insert `x` within it, and press Tab. The first cell saves as `Apxple` and focus moves to `First`.
3. Type `y` in the second cell. Its active field displays `Firsty`. Press Command-Z before leaving that cell.
4. The cell editor closes. The first cell reverts to `Apple` and the second shows `First`. Command-Shift-Z restores `Apxple`, but the `y` draft remains lost.

Reproduced twice in 0.1.8 (13), including once using single key presses. A user trying to undo the most recent character can lose the active cell's draft and undo an earlier cell instead. The active field's draft is not reflected in the document accessibility value until cell navigation commits it. This is a data-loss issue and warrants priority.

A related first-edit case needs no preceding cell edit. Paste a complete table into a new document, click `apple`, type `x` so the field reads `appxle`, and press Command-Z. The entire pasted table disappears and the active draft is lost. Command-Shift-Z restores the table as originally pasted, with `apple` and no `x`. This was observed once in a separate disposable document. Undo affected the preceding document-level paste rather than the active field edit.

## Table selection extends over the whole rendered grid

1. In source mode, paste the following into an empty document, then switch to the formatted view.

   ```markdown
   | Name | Notes |
   | --- | --- |
   | Alpha | First |
   | Beta | Second |

   End
   ```

2. Click the paragraph below the table, then double-click the blank area just above and to the left of the table's top-left corner.
3. The complete rendered grid becomes blue as if selected. Accessibility reports that the selected text is the single source character `|`. The floating table toolbar also appears. Double-clicking the first row boundary afterwards opens the Alpha cell while the grid remains highlighted.

Repeated once with the same result. The displayed selection gives no indication that it corresponds to a Markdown separator, and competes visually with the active cell's selection and focus ring. On a second disposable table, Backspace removed the selected leading `|` from the header while the rendered table remained visually intact. After undoing, repeating the double-click and typing `x` replaced that separator with `x`, changing the first header cell from `A` to `x A`. The visible whole-table selection therefore does not communicate what an edit will replace.

## Leaving a list produces a paragraph that other Markdown renderers include in the list

1. In a new formatted document, type `- a`, press Return, type `b`, press Return twice, then type `c`.
2. Hi Markdown shows `c` as a separate paragraph outside the list. Switch to source mode. The actual Markdown is:

   ```markdown
   - a
   - b
   c
   ```

3. Rendering that source with `pandoc -f commonmark -t html` places `c` inside the second list item, producing `<li>b c</li>`. The formatted editor view thus differs from the CommonMark interpretation of its own source. A reader using another Markdown renderer may see the paragraph merged into the list item.

The same result occurs with an ordered list: typing `1. a`, Return, `b`, Return twice and `c` leaves `1. a\n2. b\nc` in source mode. Pandoc CommonMark renders `c` inside item 2, while Hi Markdown displays it outside.

Observed on Hi Markdown 0.1.8 (13). The the reference editor comparison is inconclusive because the automated Return events did not consistently create a new list item during the comparison.

Another path reaches the same mismatch: type `- Alpha`, Return, `Beta`, move to the beginning of `Beta` with Command-Left, and press Backspace. Hi Markdown removes the second bullet and shows `Beta` outside the list, but its source is `- Alpha` followed immediately by `Beta`; Pandoc CommonMark renders that as one list item, `Alpha Beta`. A second Backspace merged the text into `- AlphaBeta`; one Command-Z restored both original list items in this fast automated sequence. The grouping of the two deletions may depend on timing and has not been tested with manual typing.

## Repeated Tab can display a nesting level absent from the Markdown structure

1. In a blank formatted document type `- a`, Return, Tab, `b`, Return twice, `c`, Return, Tab twice, `d`.
2. Hi Markdown displays `b` as a hollow-bullet child of `a`, `c` as a top-level item, and `d` as a square-bullet item two levels below `c`.
3. The source is `- a`, `  - b`, `- c`, `    - d` on successive lines. `pandoc -f commonmark -t html` renders `d` as a direct child of `c`, at the same nested depth as `b`; there is no intermediate list item under `c` to create the extra level displayed by Hi Markdown.

Observed in the isolated 0.1.8 (13) test instance. This is an interchange and visual hierarchy mismatch. Whether limiting indentation or changing how the editor represents this case would be preferable remains a product decision.

An ordered-list case requires only one Tab. Create `1. One`, press Return and type `Two`, press Return and type `Three`; then place the caret at the end of `Two` and press Tab. Hi Markdown displays `Two` indented under `One` and renumbers `Three` as `2.`. Source mode shows `1. One`, `  2. Two`, `2. Three` on successive lines. Pandoc CommonMark renders all three as top-level ordered-list items: the two leading spaces do not create the nested list displayed by the editor. This was observed once, then the source and formatted views were toggled to verify the same text and visual hierarchy.

## Leaving a blockquote has the same source/view mismatch

1. In an empty formatted document, type `> a`, press Return twice, and type `b`.
2. Hi Markdown displays `a` in a blockquote and `b` as an ordinary paragraph outside it. Its source is `> a` followed immediately by `b` on the next line, with no blank line between them.
3. `pandoc -f commonmark -t html` renders both lines together inside the blockquote as a single paragraph. The text remains present, but its apparent block structure changes when the file is rendered elsewhere.

## Indenting a task or bullet moves the caret into the next item

1. In a blank formatted document, create three unchecked tasks named `One`, `Two`, and `Three`, using `- [ ] One` and Return to continue the list.
2. Click the second task and press Command-Right to place the caret at the end of `Two`. Press Tab to indent that task.
3. `Two` moves under `One`, but the caret jumps to the beginning of `Three`. Typing `x` changes the third task to `xThree` rather than appending to `Two`. Source mode confirms the resulting text is `- [ ] One`, `  - [ ] Two`, `- [ ] xThree` on successive lines.

Observed in two disposable documents on Hi Markdown 0.1.8 (13), once with the first task checked and once with all three unchecked. The unexpected focus change directs subsequent typing into a different task.

The same sequence with three ordinary bullet items also moved the caret from the end of `Two` to the beginning of `Three`, and typing `x` changed the third item to `xThree`. Clicking within the middle of the second item's text before pressing Tab likewise caused the next typed `x` to appear at the beginning of the third item. In a two-item bullet list, indenting the last item and typing `x` appended it to that item as expected. In one ordered-list check, indenting `Two` and typing `x` also produced `Twox`; the caret stayed in the intended item. These are individual boundary checks, not exhaustive coverage of nesting configurations.

One outdent check showed the same wrong-item input: create a bullet `One` with nested sibling bullets `Two` and `Three`, place the caret at the end of `Two`, and press Shift-Tab. `Two` moves to the top level; typing `x` then inserts it before `Three` rather than after `Two`. This outdent variant was observed once.

## Undoing a code language change leaves the hidden opening fence selected

1. In a blank formatted document, create a fenced Python block by typing three backticks followed by `python`, pressing Return, and typing `data`.
2. Click the `PYTHON` language label, type `swift` in the language picker, and press Return. The label changes to `SWIFT`.
3. Press Command-Z. The label returns to `PYTHON` and the code still appears in the block, but the opening fence and language are selected in the underlying text; no corresponding selection is visible in the rendered block.
4. Type `x` without clicking elsewhere. The hidden opening fence is replaced, leaving `x`, `data`, and the closing backticks on separate lines. The code block disappears visually. Accessibility exposed the selected opening fence after undo, and the resulting text confirmed what the next character replaced.

Repeated in two disposable documents on Hi Markdown 0.1.8 (13), with Python-to-Swift and Swift-to-Python language changes. The code content remained present in these examples, but an apparently harmless continuation after undo removes the block's opening Markdown syntax.

While checking the picker, automated single clicks on visible `swift` and `python` rows did not change the selection in two attempts, whereas typing a language and pressing Return or using Down arrows and Return did. The individual rows were exposed as one accessibility text element, so manual mouse verification is needed before treating this as a general pointer-input defect.

## Caret jumps into an empty fenced code block after the first character

1. In a blank formatted document, type three backticks and press Return. Hi Markdown inserts a closing fence and displays an empty code block.
2. The insertion caret is drawn immediately to the left of the block's border, aligned with the ordinary paragraph margin. Type one character. The character and caret appear inside the code block, after the line-number gutter, significantly to the right of the original caret.
3. Delete that character. The caret returns to the position outside the block. Typing another character moves it inside again.

Repeated using `x` and `a` in Hi Markdown 0.1.8 (13). The source remains a valid fenced block, but the initial caret does not indicate where the next character will appear. The line number also appears only when content is present. The same displacement happens on an empty second line of a nonempty code block: after typing `a` and pressing Return, the caret is outside the block and line 2 has no number. Typing `b` puts the text and caret inside the block and reveals line number 2.

In the reference editor with the user’s line-number setting enabled, creating the same empty fenced block showed line number 1 and the caret inside the block before typing. The first character appeared at that caret without a corresponding horizontal jump.

In one separate Python block, Tab inserted a tab before `pass`; Return preserved that indentation for the next line. Shift-Tab removed the indentation from that next line, and Command-Z restored it. After undo, the restored line was visibly selected. This does not cover multi-line selection, indentation settings, or the distinct hidden-fence selection after undoing a language change described above.

## Typing after moving into the table of contents edits its hidden marker

1. Create a formatted document with `# First`, `[toc]`, and `## Second` as separate blocks, plus another heading such as `## Third`.
2. Click the `Second` heading, press Command-Left to move to its beginning, then press Up. The caret appears at the beginning of the rendered contents, adjacent to its first entry; the `[toc]` marker is not visible.
3. Type `x`. The rendered contents disappears and the document shows `x[toc]` as ordinary text. The headings remain intact. Command-Z restored the rendered contents in this test.

Repeated with two different characters in the isolated 0.1.8 (13) instance. The position suggests an insertion point in or near the displayed contents, but the keystroke edits the hidden marker and disables the generated block. The caret seen in this short example was text-sized; this check does not reproduce or rule out the separately reported giant-caret case in a longer contents block.

In a separate document with `[toc]` followed by 15 headings, switching from source mode at the start of the document showed a text-sized caret beside the first contents entry. Several Right-arrow presses eventually placed a text-sized caret in the first heading below the contents. The reported giant caret did not appear in these captured frames; this does not cover every insertion path, heading mix, or blink frame.

## Table of contents remains stale after editing a heading

1. In a formatted document containing `# First`, `[toc]`, `## Second`, text, and `## Third`, click the table-of-contents entry for `Second`. The caret moves to that heading.
2. Type `x ` at the beginning of `Second`. The heading and the outline sidebar update to `x Second`, but the rendered `[toc]` entry still says `Second`. Click the paragraph below the heading; the entry remains stale.
3. Toggle source mode on and off. The rendered table of contents updates to `x Second`.
4. Click inside that heading and insert `z`, producing `x Seconzd`. The sidebar updates immediately while the rendered contents entry remains `x Second`, including after clicking the following paragraph. Clicking the stale entry still moved the caret to the changed heading in this short example.

Repeated with two distinct heading edits in the isolated 0.1.8 (13) instance. The stale label makes document navigation inconsistent with both the heading and outline until a full view-mode refresh.

In a further check, adding `## n` at the end of the document immediately added `n` to the outline sidebar but did not add it to `[toc]`. Typing another character updated the heading and sidebar to `nw` while the new entry remained absent. Creating the new heading did refresh an earlier stale `x Second` entry to `x Seconzd`, so the invalidation behavior depends on the edit and should not be described as a fixed one-edit delay.

## Closing a display formula hides the insertion position

1. In a new formatted document, type `$$`, press Return, type `a`, press Return, then type `$$` to close the display formula.
2. The source immediately becomes a centered rendered `a`. In the captured frame, no insertion caret or other indication of the active insertion position is visible, even though the editor retains focus. This was observed in two disposable documents. A single captured frame does not establish whether a caret is continuously hidden or merely in its blink-off phase.
3. Without moving the insertion point, type `b`. The editor returns to showing the formula source and inserts the character immediately after the closing delimiter, producing `$$b` on that line. In a separate repetition, pressing Return instead and typing `b` produced a paragraph below the rendered formula.

Observed in the isolated Hi Markdown 0.1.8 (13) instance. The immediate transition to a rendered formula leaves the next insertion position unclear and can make subsequent typing unexpectedly reopen or alter the formula syntax. This is an interaction observation, not a claim that the source text was lost.

The same boundary behavior was observed with `\frac{1}{2}`: after closing the block, the fraction rendered with no visible caret in the captured frames. Pressing Left exposed the source and placed the caret between the two closing dollar signs; pressing Right rendered the fraction again and left no caret visible in the next captured frame. This provides a keyboard-navigation reproduction in addition to the initial typing case; the captured frames alone do not prove the caret is absent throughout its blink cycle.

## Typing at the horizontal rule caret changes hidden syntax

1. In a blank formatted document, type `Top`, press Return, type `---`, press Return, and type `Bottom`.
2. With the caret at the end of `Bottom`, press Up. The caret appears over the rendered horizontal line; the Markdown hyphens are not shown.
3. Type `x`. The horizontal rule disappears and the line becomes the visible text `---x`. The surrounding paragraphs remain present.

Repeated in two disposable documents in Hi Markdown 0.1.8 (13). The text was not lost, but the visible caret on the rendered rule does not explain that typing will edit its hidden Markdown delimiter and turn the rule into text. The same caret-on-line appearance was visible immediately after typing the third hyphen, before pressing Return.

In one follow-up, Command-Z restored the rule after typing `x`. Backspace at the restored caret removed one hidden hyphen and displayed `--`. After undoing again, placing the caret at the beginning of `Bottom` and pressing Backspace joined it to the rule's source, displaying `---Bottom`. Command-Z restored the rule and text, but the resulting selection visually highlighted most of the rule; accessibility identified the selected content as the newline. These deletion and selection observations were each made once.

## Pasting a long document leaves the caret offscreen until the next keystroke

1. In a blank formatted document, paste 35 short numbered paragraphs separated by blank lines, enough to exceed the editor viewport.
2. The viewport remains at the top and shows the first paragraphs, with no caret visible there. The accessibility value contains all 35 paragraphs and the text editor retains focus.
3. Type `x` without clicking or moving the caret. The viewport jumps to the end and `x` appears after paragraph 35, indicating the insertion point was at the end while the view was showing the beginning.

Observed on Hi Markdown 0.1.8 (13). The initial top-of-document view occurred in two separate disposable documents; the follow-up character and jump were checked in the second. In a different check at the end of a 35-paragraph document, pressing Return and typing a new paragraph kept the caret visible without a comparable large jump; that does not rule out the user's reported Return issue in other circumstances.

The same long-paste sequence in source mode also initially showed the top of the document with the insertion point offscreen. Typing `x` appended it to the last line and moved the viewport to the bottom. This source-mode variant was observed once.

The source-mode behavior also occurred when inserting into existing content: in a 35-paragraph document, place the caret after paragraph 5 and paste 25 more paragraphs. The viewport stays around the beginning of the insertion, while typing `x` appends it to the end of the inserted text and scrolls there, above the original paragraph 6. This was observed once and does not depend on the pasted text ending the document.

## Shift-Return creates the same structure as Return

1. In a blank formatted document, type `Alpha`, press Shift-Return, and type `Beta`. The editor shows the two lines in the same way as when using Return. Source mode shows `Alpha`, an empty line, then `Beta`: two Markdown paragraphs, rather than a line break within one paragraph.
2. In a separate formatted document, type `- Alpha` and press Shift-Return. The editor creates a second empty bullet, just as Return does.

Observed on Hi Markdown 0.1.8 (13). The Paragraph menu did not show a line-break command in this check. Users accustomed to Shift-Return for a line break within a paragraph or list item have no visible distinction from the paragraph/list-item action in these examples. Another shortcut was not established.

As a source-mode control, entering `Alpha` followed by two spaces, one newline, and `Beta` displayed the two lines closer together in formatted view. Switching back to source mode preserved the two trailing spaces and single newline. This confirms the existing hard-break syntax can be entered in source mode; it does not establish a formatted-mode shortcut.

## Table toolbar briefly carries over to a new document

1. In formatted view, reveal the floating toolbar by clicking near the top-left of a rendered table.
2. Press Command-N to create a new untitled document, then press Command-/ to switch to source mode.
3. In the next captured frame, the previous table toolbar is still visible over the empty document's placeholder, although the new document contains no table. Typing the first character clears it.

Observed once during the table-selection test. The residual toolbar can obscure the new document and suggests controls still belong to the previous document. Its duration and whether its buttons remain actionable need separate verification.

## Comparison coverage

A heading followed by two list items was entered in each app. Both rendered a heading and continued the list on Return. Hi Markdown's accessibility representation included bold markup for heading text, while source mode visually showed the expected `# h`; the accessibility value should not be treated as proof that extra Markdown was inserted. In the reference editor, double-clicking the corresponding blank area just above and left of the same rendered table showed its table controls without tinting the grid blue. The reference editor exposed individual table rows and cells in its accessibility tree, while Hi Markdown exposed the document as one text area during the same initial view.

## Checks without a reproduced failure

In a fresh formatted document, typing `#` and then a space left a visible insertion point. Pressing Return showed a text-sized caret below the empty heading. In a separate checklist, clicking an unchecked box checked it. Source mode showed `[x] One` without adding strike markers to the file. These observations do not cover all cursor positions or input methods.

In a fresh source-mode document, line number 1 was visible while empty. After typing `a` and pressing Return, line number 2 was visible before typing `b`. Repeated Return presses displayed numbers for empty lines through line 10; the text column did not visibly move when the line-number width changed from one digit to two in the captured frames. This limited check on 0.1.8 (13) does not establish behavior on every document size or display configuration.

In a 35-paragraph text-only document, switching from source mode to formatted mode with the caret at the end kept the last paragraph visible. Clicking within paragraph 27, switching to source mode, typing `x`, switching back, and typing `y` inserted both characters at the selected location and kept that paragraph visible. This check did not include tables or other embedded controls; the separate cross-document table draft issue above remains a serious exception.

In one two-column table check, editing `apple` to `applex` and pressing Tab committed the change and focused `beta`; another Tab moved to `gamma` in the next row. Tabbing past the final cell added an empty row, and Shift-Tab focused the previous `delta` cell. Clicking the following paragraph left the edit and new row visible. This limited navigation check does not mitigate the table undo and cross-document overwrite failures documented above.

In the same disposable table, adding `|z` inside a cell and pressing Tab committed it as `\|z` in Markdown source. After leaving cell editing, switching to source mode and back showed the literal pipe in the same cell and preserved the other column. This checks one pipe insertion, not arbitrary Markdown or escape sequences in tables.

In a separate document initialized with `apple\|z` in source, opening that cell showed `apple|z`; appending `y` and committing produced `apple\|zy` without an extra escape. Another cell was changed to the literal text `a\|b` (one backslash followed by a pipe): after Tab committed it, reopening the cell showed the same literal text and the adjacent `beta` cell remained intact. These were individual UI checks on the isolated 0.1.8 (13) build.

Separately, `swift test --filter MarkdownTablePasteTests` on the local checkout at `d431ac9` passed 19 tests with one benchmark skipped, including model-level pipe and backslash-pipe round trips. Those tests exercise the current checkout's helper/model behavior, not the TestFlight build's full native cell-editing workflow.

`swift test --filter MarkdownTableCellExperienceTests` on checkout `2eecae7` passed 20 tests. This suite exercises AppKit cell-editor behaviors including focus and navigation, but does not establish that the TestFlight binary's reported mode-switch overwrite is fixed.

On the same build, clicking within a Markdown link revealed the full destination inline and shifted the following text. Editing the link label and undoing the edit restored it. The reference editor with the current preferences similarly revealed the destination inline when clicked, shifting the following text. Selecting a word, applying Command-B, typing at the end of the selected text, and undoing twice restored both the original word and its unformatted selection in Hi Markdown. These are limited checks, not exhaustive coverage of links, formatting, or undo.

Typing `Before $x$ after` rendered the inline expression and left a visible caret after the following text; clicking the expression revealed its delimiters for editing. In a separate document, `Before $\frac{1}{2}$ after` rendered a fraction between the surrounding words, and switching to source mode showed the original expression and surrounding text. This is a narrow check of two inline examples, not a general validation of mathematical editing or layout.

Pasting `A👩🏽‍💻B`, moving left once from the end, and pressing Backspace removed the whole combined emoji while preserving `AB`. Command-Z restored the full emoji and selected it. This checks one pasted grapheme cluster and one undo path; it does not test emoji picker input or IME composition.

Pasting `中文测试段落`, selecting `测试`, and applying Command-B produced `中文**测试**段落` as visually verified in source mode. After returning to formatted mode and moving the caret past the closing delimiter, typing `x` placed it before `段落`. This does not exercise Chinese input-method composition or verify a saved file.

In one mixed-block selection containing a heading, a paragraph, and a bullet, Command-A followed by Command-B produced separate bold delimiters around each block's text; source mode retained the heading and bullet markers outside those delimiters. In a separate two-paragraph document, pressing Command-B twice on the selection returned both paragraphs to unformatted text. Selecting `pha` in `Alpha` through `Be` in the following `Beta` paragraph and applying Command-B produced `Al**pha**` and `**Be**ta` in source mode; Command-Z restored the original text and selection after returning to formatted view. These checks cover specific bold selections, not every combination of blocks or inline styles.

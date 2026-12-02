# Mac WYSIWYG observations

Manual testing on 2026-12-01 using Hi Markdown 0.1.8 (13) from TestFlight on macOS 27.2.1. Typora was tested with its existing user preferences, which include enabled Markdown extensions. Observations use disposable untitled documents.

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

Repeated once with the same result. The displayed selection gives no indication that it corresponds to a Markdown separator, and competes visually with the active cell's selection and focus ring. Test whether typing or deleting while this selection is active modifies the source unexpectedly before assigning a data-loss severity.

## Table toolbar briefly carries over to a new document

1. In formatted view, reveal the floating toolbar by clicking near the top-left of a rendered table.
2. Press Command-N to create a new untitled document, then press Command-/ to switch to source mode.
3. In the next captured frame, the previous table toolbar is still visible over the empty document's placeholder, although the new document contains no table. Typing the first character clears it.

Observed once during the table-selection test. The residual toolbar can obscure the new document and suggests controls still belong to the previous document. Its duration and whether its buttons remain actionable need separate verification.

## Comparison coverage

A heading followed by two list items was entered in each app. Both rendered a heading and continued the list on Return. Hi Markdown's accessibility representation included bold markup for heading text, while source mode visually showed the expected `# h`; the accessibility value should not be treated as proof that extra Markdown was inserted. In Typora, double-clicking the corresponding blank area just above and left of the same rendered table showed its table controls without tinting the grid blue. Typora exposed individual table rows and cells in its accessibility tree, while Hi Markdown exposed the document as one text area during the same initial view.

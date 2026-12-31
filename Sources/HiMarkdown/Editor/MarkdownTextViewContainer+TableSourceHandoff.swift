import AppKit

struct TableSourceEditingTarget {
    let cell: TableCellEditContext
    let draft: String
    let selection: NSRange
    let affinity: NSSelectionAffinity
    let originalLength: Int
    let yInViewport: CGFloat?
    let horizontalOrigin: CGFloat
}

struct TableGridEditingTarget {
    let caret: Int
    let column: Int
    let offset: Int
}

extension MarkdownTextViewContainer {
    /// Returning from source should put the next keystroke in the same cell.
    /// Resolve only the visible line here. Wait for rendering to confirm the
    /// grid and its header row, especially after a keystroke pending repaint.
    func captureTableGridEditingTarget(at anchor: ModeViewportAnchor?) -> TableGridEditingTarget? {
        guard !sourceCodeMode, let anchor, let selection = singleSelectedRange(), selection.length == 0,
              textView.isEditable, textView.window?.firstResponder === textView, !textView.hasMarkedText(),
              lastRenderedSnapshot?.sourceCodeMode == true else { return nil }
        let caret = selection.location
        let starts = sourceTextStorage.sourceLineStarts
        guard starts.indices.contains(anchor.sourceLine),
              starts[anchor.sourceLine] + anchor.offsetInLine == caret else { return nil }
        let table = textView.tableBlock(containing: caret, markedBy: .hiMarkdownSourceTable)
        if textView.hasCurrentRenderedSource, table == nil { return nil }

        let source = sourceTextStorage.string as NSString
        let start = starts[anchor.sourceLine]
        let body = NSMaxRange(MarkdownBlockquote.markerRun(atLineStart: start, in: source).range)
        var end = start
        source.getLineStart(nil, end: nil, contentsEnd: &end, for: selection)
        guard body <= end else { return nil }
        let line = source.substring(with: NSRange(location: body, length: end - body))
        let row = MarkdownTableRow(line)
        let column = row.column(at: caret - body)
        guard let range = row.contentRange(column: column), !MarkdownTableModel.isSeparatorCells(row.cells),
              let offset = MarkdownTableModel.editingOffset(
                  forSourceOffset: caret - body - range.location,
                  in: (line as NSString).substring(with: range),
                  syntaxOptions: syntaxOptions
              ) else {
            // A caret in the separator, padding, escape or break tag has no
            // editable position in a cell. Leave that source visible instead.
            if let table, caret > table.location, caret < NSMaxRange(table) {
                tableSourceInput.modeSwitchCaret = caret
            }
            return nil
        }
        return TableGridEditingTarget(caret: caret, column: column, offset: offset)
    }

    func restoreTableGridEditingTarget(_ target: TableGridEditingTarget) {
        guard !sourceCodeMode, textView.window?.firstResponder === textView, !textView.hasMarkedText(),
              singleSelectedRange() == NSRange(location: target.caret, length: 0),
              let table = textView.frozenTableBlock(containing: target.caret),
              let grid = textView.renderedGrid(in: table) else { return }
        let starts = sourceTextStorage.sourceLineStarts
        let physicalRow = MarkdownTextStorage.sourceLineIndex(at: target.caret, in: starts)
            - MarkdownTextStorage.sourceLineIndex(at: table.location, in: starts)
        guard physicalRow != (grid.glyph.isHeaderlessTable ? 0 : 1) else { return }
        textView.moveCellEditor(
            toDisplayRow: max(0, physicalRow - 1),
            displayColumn: target.column,
            carrierLocation: grid.carrierRange.location,
            caretAtStart: false,
            editingOffset: target.offset,
            restoresDocumentHistory: true
        )
    }
}

extension MarkdownTextViewContainer {
    func captureTableSourceEditingTarget() -> TableSourceEditingTarget? {
        guard let field = textView.activeTableCellField, let cell = field.editContext, !field.didCommit,
              let editor = field.currentEditor() as? NSTextView,
              textView.window?.firstResponder === editor else { return nil }
        let version = textVersion
        let draft = field.acceptEditingText(in: editor) as NSString
        guard textVersion == version, textView.activeTableCellField === field, !field.didCommit else { return nil }
        let selection = editor.selectedRange()
        guard selection.location != NSNotFound else { return nil }

        // Commit trims the draft's outer spaces; position the selection
        // within the text that survives that normalization.
        let leading = draft.rangeOfCharacter(from: CharacterSet.whitespaces.inverted).location
        let start = leading == NSNotFound ? draft.length : leading
        let normalizedDraft = (draft as String).trimmingCharacters(in: .whitespaces)
        let length = normalizedDraft.utf16.count
        let lower = min(length, max(0, selection.location - start))
        let upper = min(length, max(0, NSMaxRange(selection) - start))
        let viewport = scrollView.contentView.bounds
        let line = field.insertionLineRect(in: editor)
            .map { textView.convert($0, from: editor).intersection(field.frame) }
        let visibleLine = line.flatMap { viewport.intersects($0) ? $0 : nil }
            ?? (viewport.intersects(field.frame) ? field.frame : nil)
        let y = visibleLine.map { max(0, $0.minY - viewport.minY) }
        return TableSourceEditingTarget(
            cell: cell,
            draft: normalizedDraft,
            selection: NSRange(location: lower, length: upper - lower),
            affinity: editor.selectionAffinity,
            originalLength: sourceTextStorage.length,
            yInViewport: y,
            horizontalOrigin: viewport.minX
        )
    }

    func restoreTableSourceEditingTarget(_ target: TableSourceEditingTarget) -> ModeViewportAnchor? {
        let cell = target.cell
        let version = textVersion
        let session = installedDocumentSessionID
        guard textView.window?.makeFirstResponder(textView) == true,
              textVersion == version, installedDocumentSessionID == session else { return nil }
        let source = sourceTextStorage.string
        guard let rawRange = cell.sourceRange(
            in: source,
            lengthChange: sourceTextStorage.length - target.originalLength
        )
        else { return nil }
        let raw = (source as NSString).substring(with: rawRange)
        func sourceBoundary(_ offset: Int) -> Int {
            let mapped = rawRange.location + MarkdownTableModel.sourceOffset(
                forEditingOffset: offset,
                in: raw,
                draft: target.draft
            )
            guard mapped < sourceTextStorage.length else { return mapped }
            // A combining mark at a compact cell boundary can share a cluster
            // with the delimiter. Never place the caret inside that cluster.
            let cluster = (source as NSString).rangeOfComposedCharacterSequence(at: mapped)
            return cluster.location < mapped ? NSMaxRange(cluster) : mapped
        }
        let lower = sourceBoundary(target.selection.location)
        let upper = target.selection.length == 0 ? lower : sourceBoundary(NSMaxRange(target.selection))
        textView.setSelectedRange(
            NSRange(location: lower, length: upper - lower),
            affinity: target.affinity,
            stillSelecting: false
        )
        cancelTypewriterRecenter()
        preservesTypewriterReadingPosition = typewriterMode

        guard let y = target.yInViewport else { return nil }
        let starts = sourceTextStorage.sourceLineStarts
        let line = MarkdownTextStorage.sourceLineIndex(at: lower, in: starts)
        return ModeViewportAnchor(
            sourceLine: line,
            offsetInLine: lower - starts[line],
            affinity: target.affinity,
            yInViewport: y,
            horizontalOrigin: target.horizontalOrigin
        )
    }
}

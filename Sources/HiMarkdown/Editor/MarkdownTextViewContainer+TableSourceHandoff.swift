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

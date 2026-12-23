import AppKit

extension MarkdownTextView {
    override func setFrameSize(_ newSize: NSSize) {
        guard let container = markdownContainer,
              !container.typewriterMode || container.preservesTypewriterReadingPosition,
              !container.isLiveMagnifying, !container.scrollView.isChangingMagnification,
              let clip = enclosingScrollView?.contentView as? MarkdownWritingClipView else {
            super.setFrameSize(newSize)
            return
        }
        // TextKit reports a shorter document until restyled text is laid out
        // again, also after the editor's own render. AppKit would leave the page
        // at the end of that short document.
        clip.resizeDocumentPreservingReadingOrigin(textVersion: container.textVersion) {
            super.setFrameSize(newSize)
        }
    }

    /// While a table cell is edited or about to open, the caret of the document is somewhere else,
    /// often screens away.
    private var isWorkingInTableCell: Bool {
        activeTableCellField != nil || pendingTableCellOpen != nil || isOpeningTableCell
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        // A render follows the caret of the document.
        if isWorkingInTableCell, markdownContainer?.isApplyingRendering == true { return }
        requestedScrollDepth += 1
        defer { requestedScrollDepth -= 1 }
        super.scrollRangeToVisible(range)
    }

    /// AppKit also calls this for the caret whenever a layout is complete.
    override func scrollToVisible(_ rect: NSRect) -> Bool {
        if isWorkingInTableCell, requestedScrollDepth == 0 { return false }
        return super.scrollToVisible(rect)
    }

    /// The other way in which AppKit follows the caret after a layout: it keeps the distance between
    /// the line of the caret and the top of the page. The line of a table is as tall as its grid.
    override func scroll(_ point: NSPoint) {
        if isWorkingInTableCell, requestedScrollDepth == 0 { return }
        super.scroll(point)
    }
}

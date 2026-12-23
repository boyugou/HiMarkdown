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

    /// Whether a table cell is edited or about to open. The caret of the document is then somewhere
    /// else, often screens away.
    var isWorkingInTableCell: Bool {
        activeTableCellField != nil || pendingTableCellOpen != nil || isOpeningTableCell
    }

    /// When a layout is complete, AppKit puts the text that it found at the top of the page back to its
    /// place: it reveals that text here and then calls `scroll(_:)`. It can have looked while the
    /// document was shorter for a moment, and then the page is a part of a tall table row away. The
    /// editor holds the page of an open cell itself, so the second step goes back to that page.
    override func scrollRangeToVisible(_ range: NSRange) {
        let page = isWorkingInTableCell ? readingClip?.readingOrigin(textVersion: textVersion) : nil
        super.scrollRangeToVisible(range)
        // Revealing the range can complete another layout, which reveals and goes back by itself.
        pageBeforeReveal = page
        if page != nil {
            // The second step follows at once. A later scroll is somebody's own.
            DispatchQueue.main.async { [weak self] in self?.pageBeforeReveal = nil }
        }
    }

    override func scroll(_ point: NSPoint) {
        guard isWorkingInTableCell, let pageBeforeReveal, let readingClip else {
            super.scroll(point)
            return
        }
        self.pageBeforeReveal = nil
        readingClip.scroll(toReadingOrigin: pageBeforeReveal, textVersion: textVersion)
    }

    private var readingClip: MarkdownWritingClipView? { enclosingScrollView?.contentView as? MarkdownWritingClipView }
    private var textVersion: Int { markdownContainer?.textVersion ?? 0 }
}

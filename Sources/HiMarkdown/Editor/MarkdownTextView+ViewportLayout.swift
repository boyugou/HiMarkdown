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
}

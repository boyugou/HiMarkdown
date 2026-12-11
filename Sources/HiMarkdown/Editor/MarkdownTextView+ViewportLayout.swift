import AppKit

extension MarkdownTextView {
    override func setFrameSize(_ newSize: NSSize) {
        guard let container = markdownContainer, container.typewriterMode,
              container.preservesTypewriterReadingPosition,
              !container.isLiveMagnifying, !container.scrollView.isChangingMagnification,
              let clip = enclosingScrollView?.contentView as? MarkdownWritingClipView else {
            super.setFrameSize(newSize)
            return
        }
        // During deferred layout, NSTextView can scroll as a side effect of
        // resizing its document view. Preserve reading through that native
        // resize, even when it runs after the editor's styled render.
        clip.resizeDocumentPreservingReadingOrigin(textVersion: container.textVersion) {
            super.setFrameSize(newSize)
        }
    }
}

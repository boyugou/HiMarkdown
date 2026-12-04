import AppKit

/// Prepares document geometry before AppKit calculates the zoom anchor.
/// A bounds-change notification arrives too late: AppKit may already have
/// constrained the anchor against a document frame that shrank with the clip.
final class MarkdownCanvasScrollView: NSScrollView {
    var onMagnificationWillChange: ((CGFloat) -> Void)?
    var onMagnificationDidChange: (() -> Void)?
    private(set) var isChangingMagnification = false

    func setTypewriterMode(_ enabled: Bool) {
        guard let clip = contentView as? MarkdownWritingClipView,
              clip.centersEditingLine != enabled else { return }
        clip.centersEditingLine = enabled
        let bounds = clip.constrainBoundsRect(clip.bounds)
        if clip.bounds.origin != bounds.origin { clip.scroll(to: bounds.origin) }
        reflectScrolledClipView(clip)
    }

    override var magnification: CGFloat {
        get { super.magnification }
        set {
            changeMagnification(to: newValue) { super.magnification = newValue }
        }
    }

    override func setMagnification(_ magnification: CGFloat, centeredAt point: NSPoint) {
        changeMagnification(to: magnification) {
            super.setMagnification(magnification, centeredAt: point)
        }
    }

    private func changeMagnification(to value: CGFloat, apply: () -> Void) {
        guard !isChangingMagnification else {
            apply()
            return
        }
        isChangingMagnification = true
        defer {
            isChangingMagnification = false
            onMagnificationDidChange?()
        }
        onMagnificationWillChange?(min(maxMagnification, max(minMagnification, value)))
        apply()
    }
}

/// Typewriter scrolling can center the first and last lines without adding
/// height to the text view, changing wrapping, or storing blank content.
final class MarkdownWritingClipView: NSClipView {
    var centersEditingLine = false

    override var documentRect: NSRect {
        let document = super.documentRect
        guard let vertical = verticalScrollExtent(forViewportHeight: bounds.height) else { return document }
        return NSRect(x: document.minX, y: vertical.minY, width: document.width, height: vertical.height)
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let vertical = verticalScrollExtent(forViewportHeight: bounds.height) else { return bounds }
        bounds.origin.y = min(max(proposedBounds.minY, vertical.minY), vertical.maxY - bounds.height)
        return bounds
    }

    private func verticalScrollExtent(forViewportHeight height: CGFloat) -> NSRect? {
        guard centersEditingLine, let documentView, height > 0 else { return nil }
        return documentView.frame.insetBy(dx: 0, dy: -height / 2)
    }
}

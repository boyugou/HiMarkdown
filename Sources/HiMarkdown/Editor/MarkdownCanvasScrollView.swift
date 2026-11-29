import AppKit

/// Prepares document geometry before AppKit calculates the zoom anchor.
/// A bounds-change notification arrives too late: AppKit may already have
/// constrained the anchor against a document frame that shrank with the clip.
final class MarkdownCanvasScrollView: NSScrollView {
    var onMagnificationWillChange: ((CGFloat) -> Void)?
    var onMagnificationDidChange: (() -> Void)?
    private(set) var isChangingMagnification = false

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

import AppKit

/// Prepares document geometry before AppKit calculates the zoom anchor.
/// A bounds-change notification arrives too late: AppKit may already have
/// constrained the anchor against a document frame that shrank with the clip.
final class MarkdownCanvasScrollView: NSScrollView {
    var onMagnificationWillChange: ((CGFloat) -> Void)?
    var onMagnificationDidChange: (() -> Void)?
    private(set) var isChangingMagnification = false

    private var tiledScrollerStyle: NSScroller.Style?
    private struct ScrollerReflow {
        let session: UUID?
        let version: Int
        let sourceMode: Bool
        let selection: [NSValue]
        let anchor: MarkdownTextViewContainer.ModeViewportAnchor
    }

    private var pendingScrollerReflow: ScrollerReflow?

    override func tile() {
        let previousStyle = tiledScrollerStyle
        let style = scrollerStyle
        tiledScrollerStyle = style
        guard let previousStyle, previousStyle != style, !isChangingMagnification,
              let clip = contentView as? MarkdownWritingClipView, !clip.bounds.isEmpty,
              let editor = documentView as? MarkdownTextView, let container = editor.markdownContainer,
              !container.isLiveMagnifying, !container.isUpdatingCanvasLayout else {
            fitScrollerVisibility(to: style)
            super.tile()
            return
        }
        // Switching between overlay and legacy scrollers resizes the document.
        // Hold the native origin during tiling, then preserve the source
        // location if the gutter changes wrapping in the later render.
        let previousWidth = container.currentTextColumnWidth()
        let previousY = clip.bounds.minY
        let reflow = container.captureModeViewportAnchor().map {
            ScrollerReflow(
                session: container.installedDocumentSessionID,
                version: container.textVersion,
                sourceMode: container.sourceCodeMode,
                selection: editor.selectedRanges,
                anchor: $0
            )
        }
        clip.resizeDocumentPreservingReadingOrigin(textVersion: container.textVersion) {
            // This tiles as well, so it belongs to the resize.
            fitScrollerVisibility(to: style)
            super.tile()
        }
        if abs(container.currentTextColumnWidth() - previousWidth) > 0.5 {
            pendingScrollerReflow = reflow
            // TextKit can estimate a shorter prefix as soon as the gutter
            // changes, before the next render. Keep the writing line in
            // place for this frame as well as the final styled layout.
            if let reflow, !container.isApplyingRendering, !container.sourceTextStorage.isProcessingEdit,
               !container.isDeferringWidthTracking, editor.activeTableCellField == nil {
                container.restoreModeViewportAnchor(reflow.anchor, previousOriginY: previousY)
            }
            container.scheduleMarkdownRendering(preservingSelection: true)
        }
    }

    /// A scroll bar that takes space must not come and go with the height of
    /// the text. It changes the width of the column, which discards the
    /// layout, whose estimated height can hide the scroll bar again, so that
    /// layout never ends.
    private func fitScrollerVisibility(to style: NSScroller.Style) {
        if autohidesScrollers != (style == .overlay) { autohidesScrollers = style == .overlay }
    }

    func restoreScrollerReflow(in container: MarkdownTextViewContainer) {
        guard !container.isDeferringWidthTracking, let reflow = pendingScrollerReflow else { return }
        pendingScrollerReflow = nil
        guard reflow.session == container.installedDocumentSessionID, reflow.version == container.textVersion,
              reflow.sourceMode == container.sourceCodeMode,
              reflow.selection == container.textView.selectedRanges else { return }
        container.restoreModeViewportAnchor(reflow.anchor, ensuringLayout: true)
    }

    func discardScrollerReflow() {
        pendingScrollerReflow = nil
    }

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
    var centersEditingLine = false {
        didSet { if !centersEditingLine { discardDeferredReadingOrigin() } }
    }

    private struct DeferredReadingOrigin {
        let textVersion: Int
        let requestedY: CGFloat
        let clampedY: CGFloat
    }

    private var readingOriginDuringResize: CGFloat?
    private var deferredReadingOrigin: DeferredReadingOrigin?

    func discardDeferredReadingOrigin() {
        deferredReadingOrigin = nil
    }

    func resizeDocumentPreservingReadingOrigin(textVersion: Int, _ resize: () -> Void) {
        // TextKit can resize the text view again while updating the scroll
        // view. Keep the position from the outermost resize.
        guard readingOriginDuringResize == nil else {
            resize()
            return
        }
        let requestedY = readingOrigin(textVersion: textVersion).y
        readingOriginDuringResize = requestedY
        defer { readingOriginDuringResize = nil }

        resize()
        let restored = constrainBoundsRect(bounds).origin
        if abs(restored.y - bounds.minY) > 0.5 {
            scroll(to: restored)
            enclosingScrollView?.reflectScrolledClipView(self)
        }
        deferReadingOrigin(requestedY, textVersion: textVersion)
    }

    /// The document can be shorter only until the rest of its layout appears.
    /// A later resize goes back to this position, unless the text has changed
    /// or somebody has scrolled in the meantime.
    private func deferReadingOrigin(_ requestedY: CGFloat, textVersion: Int) {
        let clampedY = bounds.minY
        deferredReadingOrigin = abs(clampedY - requestedY) > 0.5
            ? DeferredReadingOrigin(textVersion: textVersion, requestedY: requestedY, clampedY: clampedY)
            : nil
    }

    /// Where the page is, or where it returns to when the document has its whole layout again.
    func readingOrigin(textVersion: Int) -> NSPoint {
        if let readingOriginDuringResize { return NSPoint(x: bounds.minX, y: readingOriginDuringResize) }
        guard let deferredReadingOrigin, deferredReadingOrigin.textVersion == textVersion else { return bounds.origin }
        let requested = NSPoint(x: bounds.minX, y: deferredReadingOrigin.requestedY)
        // The end of the document can move again and takes the page along.
        let nearest = constrainBoundsRect(NSRect(origin: requested, size: bounds.size)).minY
        let waits = abs(bounds.minY - deferredReadingOrigin.clampedY) <= 0.5 || abs(bounds.minY - nearest) <= 0.5
        return waits ? requested : bounds.origin
    }

    func scroll(toReadingOrigin origin: NSPoint, textVersion: Int) {
        scroll(to: constrainBoundsRect(NSRect(origin: origin, size: bounds.size)).origin)
        enclosingScrollView?.reflectScrolledClipView(self)
        if readingOriginDuringResize == nil { deferReadingOrigin(origin.y, textVersion: textVersion) }
    }

    override func scroll(to newOrigin: NSPoint) {
        if readingOriginDuringResize == nil { discardDeferredReadingOrigin() }
        super.scroll(to: newOrigin)
    }

    override var documentRect: NSRect {
        let document = super.documentRect
        guard let vertical = verticalScrollExtent(forViewportHeight: bounds.height) else { return document }
        return NSRect(x: document.minX, y: vertical.minY, width: document.width, height: vertical.height)
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var request = proposedBounds
        if let readingOriginDuringResize { request.origin.y = readingOriginDuringResize }
        var bounds = super.constrainBoundsRect(request)
        guard let vertical = verticalScrollExtent(forViewportHeight: bounds.height) else { return bounds }
        bounds.origin.y = min(max(request.minY, vertical.minY), vertical.maxY - bounds.height)
        return bounds
    }

    private func verticalScrollExtent(forViewportHeight height: CGFloat) -> NSRect? {
        guard centersEditingLine, let documentView, height > 0 else { return nil }
        return documentView.frame.insetBy(dx: 0, dy: -height / 2)
    }
}

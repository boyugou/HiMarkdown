import AppKit

extension MarkdownTextViewContainer {
    struct CanvasWidthPin {
        let autoresizingMask: NSView.AutoresizingMask
        let horizontallyResizable: Bool
        let minimumWidth: CGFloat
        let maximumWidth: CGFloat
    }

    /// Magnified edits use the full render path; partial applies must not
    /// reconstruct a different layout inside the scaled canvas.
    var isCanvasMagnified: Bool { scrollView.magnification > 1.0 }

    /// Keep both the text's wrap width and its scrollable document width.
    /// Pinning only NSTextContainer leaves the document view shrinking with
    /// the clip bounds, making the magnified right side unreachable by panning.
    func syncTextContainerWidthToMagnification() {
        guard !isUpdatingCanvasLayout, !scrollView.isChangingMagnification else { return }
        guard isCanvasMagnified else {
            restoreTextContainerWidthTrackingIfNotMagnified()
            return
        }
        pinCanvasWidth()
    }

    func pinCanvasWidth() {
        guard !isUpdatingCanvasLayout, canvasWidthPin == nil,
              let textContainer = textView.textContainer else { return }
        isUpdatingCanvasLayout = true
        defer { isUpdatingCanvasLayout = false }
        let columnWidth = currentTextColumnWidth()
        let documentWidth = columnWidth + 2 * textView.textContainerInset.width
        canvasWidthPin = CanvasWidthPin(
            autoresizingMask: textView.autoresizingMask,
            horizontallyResizable: textView.isHorizontallyResizable,
            minimumWidth: textView.minSize.width,
            maximumWidth: textView.maxSize.width
        )
        textContainer.widthTracksTextView = false
        textContainer.size.width = columnWidth
        textView.autoresizingMask.remove(.width)
        textView.isHorizontallyResizable = true
        textView.minSize.width = documentWidth
        textView.maxSize.width = documentWidth
        textView.setFrameSize(NSSize(width: documentWidth, height: textView.frame.height))
    }

    /// Restore ordinary sizing at 1x, after any concurrent resize has settled.
    /// The guard keeps routine scrolling from paying for a viewport relayout.
    func restoreTextContainerWidthTrackingIfNotMagnified(relayout: Bool = true) {
        guard !isUpdatingCanvasLayout, !isCanvasMagnified, !isLiveMagnifying, !isDeferringWidthTracking,
              let textContainer = textView.textContainer,
              canvasWidthPin != nil || !textContainer.widthTracksTextView else { return }
        isUpdatingCanvasLayout = true
        defer {
            isUpdatingCanvasLayout = false
            updateLayoutForViewportWidthChange()
        }
        if let pin = canvasWidthPin {
            canvasWidthPin = nil
            textView.minSize.width = pin.minimumWidth
            textView.maxSize.width = pin.maximumWidth
            textView.isHorizontallyResizable = pin.horizontallyResizable
            textView.autoresizingMask = pin.autoresizingMask
            textView.setFrameSize(NSSize(width: availableViewportWidth(), height: textView.frame.height))
        }
        textContainer.widthTracksTextView = true
        updateTextContainerInset()
        // AppKit tracks the next frame change, but does not necessarily apply
        // the one that already occurred while tracking was disabled.
        if textView.bounds.width > 0 {
            let width = max(0, textView.bounds.width - 2 * textView.textContainerInset.width)
            if textContainer.size.width != width {
                textContainer.size.width = width
            }
        }
        if relayout {
            forceVisibleTextLayout()
            invalidateVisibleEditorDisplay()
        }
    }

    /// Re-rasterize bitmap blocks once a pinch settles, at an integer scale
    /// covering the magnification (capped at 3), without changing their layout.
    func canvasMagnificationDidSettle(_ magnification: CGFloat) {
        let multiplier = min(3, max(1, magnification.rounded(.up)))
        guard abs(multiplier - renderSettings.imageRasterScaleMultiplier) > 0.01 else { return }
        renderSettings = renderSettings.withImageRasterScaleMultiplier(multiplier)
    }
}

import AppKit

extension MarkdownTextViewContainer {
    static let defaultTextInset = NSSize(width: 44, height: 36)
    /// In a narrow window the margins shrink to this before the text does.
    static let minimumTextInset: CGFloat = 24
    private static let minimumTextColumnWidth: CGFloat = 120

    func applyLayoutOptions(_ options: EditorLayoutOptions) {
        layoutOptions = options
        updateTextContainerInset()
    }

    func updateTextContainerInset() {
        guard !isDeferringWidthTracking else { return }
        if (!isCanvasMagnified && canvasWidthPin == nil) || naturalViewportWidth == nil {
            naturalViewportWidth = availableViewportWidth()
        }
        let inset = textContainerInset(for: naturalViewportWidth ?? bounds.width)
        let leading = layoutOptions.usesFullWidth || layoutOptions.centersTextColumn
            ? nil
            : min(inset.width, max(Self.defaultTextInset.width, sourceCodeMode ? inset.width : 0))
        if textView.leadingMargin != leading { textView.leadingMargin = leading }
        if textView.textContainerInset != inset { textView.textContainerInset = inset }
        if isCanvasMagnified || canvasWidthPin != nil, let textContainer = textView.textContainer {
            let width = currentTextColumnWidth()
            if textContainer.size.width != width { textContainer.size.width = width }
        }
    }

    func textColumnWidth(for containerWidth: CGFloat) -> CGFloat {
        let inset = textContainerInset(for: containerWidth)
        return max(0, containerWidth - 2 * inset.width)
    }

    func currentTextColumnWidth() -> CGFloat {
        if isDeferringWidthTracking, let textContainer = textView.textContainer {
            return max(Self.minimumTextColumnWidth, textContainer.size.width)
        }
        let viewportWidth = isCanvasMagnified || canvasWidthPin != nil
            ? naturalViewportWidth ?? availableViewportWidth()
            : availableViewportWidth()
        return max(Self.minimumTextColumnWidth, textColumnWidth(for: viewportWidth))
    }

    /// Use the clip view's actual gutter, including legacy scrollers. During
    /// a parent resize its child frames can still be at the old width, so
    /// subtract the gutter from the parent's new width instead of using a
    /// stale clip-view width. Frame geometry is unscaled during magnification.
    func availableViewportWidth() -> CGFloat {
        let gutter = max(0, scrollView.bounds.width - scrollView.contentView.frame.width)
        return max(0, bounds.width - gutter)
    }

    func updateLayoutForViewportWidthChange() {
        guard !isCanvasMagnified, canvasWidthPin == nil, !isDeferringWidthTracking,
              !isUpdatingCanvasLayout, !scrollView.isChangingMagnification else { return }
        let width = availableViewportWidth()
        guard width > 0, naturalViewportWidth != width else { return }
        let heldCell = tableCellOnPage()
        updateTextContainerInset()
        // The existing raster fits the new column immediately. Move its live
        // input to that same cell while the replacement raster is queued.
        refreshActiveTableCellLayout(previousSettings: renderSettings)
        if let heldCell { putBack(heldCell) }
        scheduleMarkdownRendering(preservingSelection: true)
    }

    private func textContainerInset(for containerWidth: CGFloat) -> NSSize {
        // The source gutter lives inside the view's margin. Reserve space for
        // six digits where there is room, leaving the native wrap column
        // usable when the editor sits between two sidebars.
        let sourceInset = sourceCodeMode
            ? min(
                renderer.sourceLineNumberGutterWidth(lineCount: 999_999),
                (containerWidth - Self.minimumTextColumnWidth) / 2
            )
            : 0
        let margin = layoutOptions.usesFullWidth
            ? Self.defaultTextInset.width
            : (containerWidth - CGFloat(layoutOptions.preferredLineWidth)) / 2
        return NSSize(width: max(Self.minimumTextInset, sourceInset, margin), height: Self.defaultTextInset.height)
    }
}

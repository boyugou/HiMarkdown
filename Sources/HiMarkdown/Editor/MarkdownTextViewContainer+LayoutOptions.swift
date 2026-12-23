import AppKit

extension MarkdownTextViewContainer {
    static let defaultTextInset = NSSize(width: 44, height: 36)
    private static let minimumTextColumnWidth: CGFloat = 120
    static let elasticColumnGrowthFactor: CGFloat = 0.42
    static let maximumElasticColumnExpansion: CGFloat = 520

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
        let minimumInset = max(Self.defaultTextInset.width, sourceInset)
        let horizontalInset: CGFloat
        if layoutOptions.usesFullWidth || !layoutOptions.centersTextColumn {
            horizontalInset = minimumInset
        } else {
            let columnWidth = centeredTextColumnWidth(for: containerWidth, minimumInset: minimumInset)
            horizontalInset = max(minimumInset, (containerWidth - columnWidth) / 2)
        }

        return NSSize(width: horizontalInset, height: Self.defaultTextInset.height)
    }

    private func centeredTextColumnWidth(for containerWidth: CGFloat, minimumInset: CGFloat) -> CGFloat {
        let availableWidth = max(0, containerWidth - 2 * minimumInset)
        let preferredWidth = CGFloat(layoutOptions.preferredLineWidth)
        guard availableWidth > preferredWidth else {
            return availableWidth
        }

        let surplus = availableWidth - preferredWidth
        let expansion = min(Self.maximumElasticColumnExpansion, surplus * Self.elasticColumnGrowthFactor)
        return min(availableWidth, preferredWidth + expansion)
    }
}

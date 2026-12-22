import AppKit
import PlatformKit

extension MarkdownTextView {
    /// Off-screen vertical margin (points) added around the dirty rect when
    /// scanning for code-block panels / line numbers, so a panel straddling the
    /// viewport fold is computed in full (no clipped rounded corner on screen)
    /// while still bounding the layout cost to the viewport, not the document.
    static let codeBlockScanMargin: CGFloat = 2000

    /// Draws one rounded, full-width panel behind each contiguous code block (a
    /// unified code surface), replacing AppKit's ragged per-glyph
    /// background. Runs of the `.hiMarkdownCodeBlock` attribute that are
    /// vertically adjacent (fence delimiters plus content) merge into one panel.
    func drawCodeBlockPanels(in dirtyRect: NSRect) {
        for panel in codeBlockPanels(in: dirtyRect) {
            guard panel.rect.intersects(dirtyRect) else { continue }
            let path = NSBezierPath(roundedRect: panel.rect, xRadius: CornerRadius.panel, yRadius: CornerRadius.panel)
            panel.style.fill.setFill()
            path.fill()
            panel.style.border.setStroke()
            path.lineWidth = 1
            path.stroke()
            drawCodeLanguageLabel(panel.style.language, color: panel.style.labelColor, in: panel.rect)
        }
    }

    /// Draws the fenced block's language as a small chrome label at the
    /// panel's bottom-right edge, outside the code text's working line.
    private func drawCodeLanguageLabel(_ language: String?, color: NSColor, in panelRect: NSRect) {
        let bodyFontSize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 17)
        guard let label = MarkdownCodeLanguageLabelLayout.labelText(for: language),
              let frame = MarkdownCodeLanguageLabelLayout
                  .frame(for: language, in: panelRect, bodyFontSize: bodyFontSize) else { return }
        label.draw(
            at: frame.origin,
            withAttributes: MarkdownCodeLanguageLabelLayout.attributes(color: color, bodyFontSize: bodyFontSize)
        )
    }

    /// The rounded panels behind each contiguous code block, already filtered
    /// and padded. Exposed (rather than inlined into `drawCodeBlockPanels`) so
    /// the grouping and empty-block-skipping rules can be unit-tested without a
    /// live draw pass.
    ///
    /// Runs of the `.hiMarkdownCodeBlock` attribute that are vertically adjacent
    /// (fence delimiters plus content) merge into one panel. A run that
    /// collapses to only its concealed 1pt fence lines — an empty fenced code
    /// block — is dropped so it does not paint a stray thin pill; it returns as
    /// a normal box once it has content or its fences reveal.
    func codeBlockPanels(in dirtyRect: NSRect = .infinite) -> [(rect: NSRect, style: MarkdownCodeBlockBackground)] {
        if drawPassActive,
           let cached = drawPassCodeBlockPanels.first(where: { $0.rect == dirtyRect }) {
            return cached.panels
        }

        guard let textStorage,
              let layoutManager,
              let textContainer,
              textStorage.length > 0 else {
            return []
        }

        // Bound the (layout-forcing) enumeration to the viewport plus an
        // off-screen margin, so a code-heavy document doesn't pay an
        // O(document) `boundingRect` scan on every frame/keystroke (perf
        // invariant). The margin keeps a panel straddling the fold fully
        // computed so its rounded corners never clip on screen. `.infinite`
        // (the test default) scans the whole document.
        let scanRect = dirtyRect.isInfinite ? dirtyRect : dirtyRect.insetBy(dx: 0, dy: -Self.codeBlockScanMargin)
        guard let scanRange = visibleCharacterRange(for: scanRect) else { return [] }

        let origin = textContainerOrigin
        var groups: [(rect: NSRect, style: MarkdownCodeBlockBackground, range: NSRange)] = []

        textStorage.enumerateAttribute(.hiMarkdownCodeBlock, in: scanRange) { value, range, _ in
            guard let style = value as? MarkdownCodeBlockBackground else { return }
            let visibleRun = NSIntersectionRange(range, scanRange)
            guard visibleRun.length > 0,
                  let glyphRange = renderableGlyphRange(forCharacterRange: visibleRun) else { return }
            var blockRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            blockRect.origin.x += origin.x
            blockRect.origin.y += origin.y

            // Merge only runs that belong to the same code block. A fenced
            // block tags every run with its source-location blockOriginID;
            // indented-code lines share one id (-1). Two distinct blocks have
            // distinct ids so adjacency alone never fuses them. The 14pt
            // vertical tolerance bridges the inter-line gap from the code
            // paragraph's line-height multiple (so consecutive indented-code
            // lines merge) while staying under a blank line's full height.
            // Comparing by id rather than class identity keeps the merge intact
            // across a partial re-render that writes a fresh instance into only
            // the touched range, so one block stays a single panel.
            if var last = groups.last,
               last.style.blockOriginID == style.blockOriginID,
               last.rect.maxY + 14 >= blockRect.minY {
                last.rect = last.rect.union(blockRect)
                last.range = NSUnionRange(last.range, visibleRun)
                groups[groups.count - 1] = last
            } else {
                groups.append((blockRect, style, visibleRun))
            }
        }

        let panelLeft = origin.x + MarkdownBlockMetrics.columnMargin
        let panelRight = origin.x + textContainer.size.width - MarkdownBlockMetrics.columnMargin
        guard panelRight > panelLeft else { return [] }

        // Skip collapsed (empty / concealed-fences-only) blocks so they do not
        // paint stray thin pills, then pad each remaining block into a panel.
        let visible = groups.filter { $0.rect.height >= 8 }
        let panels = visible.map { group in
            // Pad up to 7pt above and below for breathing room, but never more
            // than half the gap to the adjacent text line. This keeps two
            // back-to-back code blocks from overlapping (they share only their
            // collapsed fences) and keeps a block's panel from bleeding into a
            // paragraph that follows it with no blank line between.
            let verticalPad = panelVerticalPadding(for: group.style)
            let topPad = paddedClamp(
                aboveCharacter: group.range.location,
                blockTop: group.rect.minY,
                desiredPadding: verticalPad
            )
            let bottomPad = paddedClamp(
                belowCharacter: NSMaxRange(group.range),
                blockBottom: group.rect.maxY,
                desiredPadding: verticalPad
            )
            // A blockquote- / callout-nested code block insets its panel past the
            // quote bar on the left, and mirrors that inset on the right so the
            // panel stays symmetric inside the quote/callout body instead of
            // running its right edge out to the full column width.
            let left = panelLeft + group.style.leadingInset
            let right = panelRight - group.style.leadingInset
            let panel = NSRect(
                x: left,
                y: group.rect.minY - topPad,
                width: max(0, right - left),
                height: group.rect.height + topPad + bottomPad
            )
            return (panel, group.style)
        }
        if drawPassActive {
            drawPassCodeBlockPanels.append((dirtyRect, panels))
        }
        return panels
    }

    /// Top padding for a code panel: its preferred interior padding, but never so
    /// much that the panel overruns the gap to the line above it. The panel may
    /// claim the gap down to a small visible seam (not just half), because each
    /// code block reserves its own fence spacing above its content, so a block can
    /// use most of that spacing for interior padding while still leaving a seam to
    /// the neighbor. A block at the document top keeps the full preferred padding.
    private func panelVerticalPadding(for style: MarkdownCodeBlockBackground) -> CGFloat {
        style.language == "Math" ? 16 : 10
    }

    /// The minimum visible gap kept between a code panel edge and its neighbor.
    private static let panelEdgeSeam: CGFloat = 3

    private func paddedClamp(aboveCharacter location: Int, blockTop: CGFloat, desiredPadding: CGFloat) -> CGFloat {
        guard location > 0, let extent = lineVerticalExtent(forCharacterAt: location - 1) else {
            return desiredPadding
        }
        return min(desiredPadding, max(0, blockTop - extent.maxY - Self.panelEdgeSeam))
    }

    /// Bottom padding for a code panel, mirroring `paddedClamp(aboveCharacter:)`
    /// against the line just below the block.
    private func paddedClamp(belowCharacter location: Int, blockBottom: CGFloat, desiredPadding: CGFloat) -> CGFloat {
        guard let textStorage else { return desiredPadding }
        let probe = firstContentLocationAfterLineBreaks(startingAt: location, in: textStorage.string as NSString)
        guard probe < textStorage.length,
              let extent = lineVerticalExtent(forCharacterAt: probe) else {
            return desiredPadding
        }
        return min(desiredPadding, max(0, extent.minY - blockBottom - Self.panelEdgeSeam))
    }

    private func firstContentLocationAfterLineBreaks(startingAt location: Int, in source: NSString) -> Int {
        var probe = max(0, min(location, source.length))
        while probe < source.length {
            let scalar = source.character(at: probe)
            if scalar == 10 || scalar == 13 {
                probe += 1
            } else {
                break
            }
        }
        return probe
    }

    /// The vertical span (in view coordinates) of the line containing the given
    /// character location.
    private func lineVerticalExtent(forCharacterAt location: Int) -> (minY: CGFloat, maxY: CGFloat)? {
        guard let textStorage, let layoutManager, let textContainer,
              location >= 0, location < textStorage.length else {
            return nil
        }
        let lineRange = (textStorage.string as NSString).lineRange(for: NSRange(location: location, length: 0))
        guard let glyphRange = renderableGlyphRange(forCharacterRange: lineRange) else { return nil }
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.y += textContainerOrigin.y
        return (rect.minY, rect.maxY)
    }

    /// Marks the full panel of any code block overlapping `characterRange` for
    /// redraw.
    ///
    /// A partial render (caret move / active-line restyle) only dirties the
    /// changed line, so AppKit redraws just that strip; the code panel behind it
    /// is then repainted clipped to the strip, leaving a faint seam at the
    /// strip's edges against the lines above and below. Repainting the whole
    /// panel as a unit removes the seam. Cheap: a code-block attribute probe over
    /// the (small) changed range gates the panel computation, so clicks outside
    /// any code block do no extra work.
    func invalidateCodeBlockPanels(intersectingCharacterRange characterRange: NSRange) {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return }
        let clamped = NSIntersectionRange(characterRange, NSRange(location: 0, length: textStorage.length))
        guard clamped.length > 0 else { return }

        var touchesCodeBlock = false
        textStorage.enumerateAttribute(.hiMarkdownCodeBlock, in: clamped) { value, _, stop in
            if value != nil {
                touchesCodeBlock = true
                stop.pointee = true
            }
        }
        guard touchesCodeBlock else { return }

        guard let glyphRange = renderableGlyphRange(forCharacterRange: clamped) else { return }
        var rangeRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rangeRect.origin.x += textContainerOrigin.x
        rangeRect.origin.y += textContainerOrigin.y

        // Only compute panels near the changed range (the margin inside
        // `codeBlockPanels(in:)` covers the whole touched panel) rather than
        // scanning every code block in the document on each keystroke.
        for panel in codeBlockPanels(in: rangeRect) where panel.rect.intersects(rangeRect.insetBy(dx: -2, dy: -4)) {
            setNeedsDisplay(panel.rect.insetBy(dx: -2, dy: -2))
        }
    }
}

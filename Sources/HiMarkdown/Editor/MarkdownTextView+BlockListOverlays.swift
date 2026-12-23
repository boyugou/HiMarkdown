import AppKit
import PlatformKit

/// What the page draws behind the text of quotes and callouts, and horizontal rules.
///
/// Overlays driven by the last rendered block list rather than by transient
/// `NSTextStorage` attribute markers. Decoupling overlay visibility from the
/// attribute lifecycle eliminates the per-keystroke flicker that arises when
/// the partial-render apply path momentarily clears or has not yet written an
/// overlay's attribute key.
extension MarkdownTextView {
    var pageMetrics: MarkdownPageMetrics {
        MarkdownPageMetrics(bodySize: CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 17))
    }

    /// Where the page draws its panels, bars and rules.
    var pageDecorations: MarkdownPageDecorations? {
        guard let layoutManager, let textContainer else { return nil }
        return MarkdownPageDecorations(
            layoutManager: layoutManager, container: textContainer, origin: textContainerOrigin, metrics: pageMetrics
        )
    }

    private var sourceOrderedOverlayBlocks: [MarkdownBlock] {
        markdownContainer?.lastRenderedReparseBlocks
            ?? markdownContainer?.lastRenderedDocument.map {
                MarkdownReparseWindowPlanner.sourceOrderedBlocks($0.blocks)
            } ?? []
    }

    func quoteDecorations(in dirtyRect: NSRect) -> MarkdownPageDecorations.Quotes {
        // The panel of a callout goes beyond its lines.
        visibleCharacterRange(for: dirtyRect.insetBy(dx: 0, dy: -pageMetrics.panelGap)).flatMap {
            pageDecorations?.quotes(in: sourceOrderedOverlayBlocks, touching: $0)
        } ?? MarkdownPageDecorations.Quotes()
    }

    /// Paints the bar of each quote and the panel of each callout, also while they are edited.
    func drawQuotesAndCallouts(in dirtyRect: NSRect) {
        let quotes = quoteDecorations(in: dirtyRect)
        for callout in quotes.callouts where callout.panel.intersects(dirtyRect) {
            let accent = MarkdownAttributeRenderer.alertAccent(
                for: callout.kind, prefersDark: markdownContainer?.renderSettings.palette.theme.prefersDarkAppearance
            )
            let strength = callout.isFaded ? 1 - MarkdownAttributeRenderer.focusFade : 1
            let shape = NSBezierPath(
                roundedRect: callout.panel, xRadius: CornerRadius.control, yRadius: CornerRadius.control
            )
            accent.withAlphaComponent(ThemePalette.calloutFillAlpha * strength).setFill()
            shape.fill()
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            accent.withAlphaComponent(strength).setFill()
            callout.bar.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        for bar in quotes.bars where bar.rect.intersects(dirtyRect) {
            let color = blockquoteBarColor
            (bar.isFaded ? color.faded(by: MarkdownAttributeRenderer.focusFade) : color).setFill()
            NSBezierPath(roundedRect: bar.rect, xRadius: CornerRadius.bar, yRadius: CornerRadius.bar).fill()
        }
    }

    var blockquoteBarColor: NSColor {
        markdownContainer?.renderSettings.palette.quoteBar ?? .tertiaryLabelColor
    }

    // MARK: - Rules

    /// Use the rendered blocks when their offsets are current. Between a
    /// character edit and the next render, text storage has already shifted
    /// the rule's attributes to its live line, while cached offsets still
    /// point at the previous text.
    func thematicBreakRules(in dirtyRect: NSRect) -> [(line: NSRange, rect: NSRect)] {
        guard let textStorage, let decorations = pageDecorations,
              let visible = visibleCharacterRange(for: dirtyRect) else { return [] }
        var lines: [NSRange] = []
        if let container = markdownContainer, container.lastRenderedTextVersion != container.textVersion {
            textStorage.enumerateAttribute(.hiMarkdownThematicBreakLine, in: visible) { value, range, _ in
                if value != nil { lines.append(range) }
            }
        } else {
            let blocks = sourceOrderedOverlayBlocks
            let first = MarkdownPageDecorations.firstIndex(in: blocks, endingAtOrAfter: visible.location)
            lines = blocks[first...].prefix { $0.sourceRange.location <= NSMaxRange(visible) }
                .filter { $0.kind == .thematicBreak }.map(\.sourceRange)
        }
        let policy = MarkupVisibilityPolicy(
            activeRanges: selectedRanges.map(\.rangeValue),
            revealsSimpleBlockMarkupOnFocus: markdownContainer?.renderSettings.revealsSimpleBlockMarkupOnFocus ?? false
        )
        return lines.compactMap { line in
            let block = MarkdownBlock(kind: .thematicBreak, sourceRange: line, markupRange: nil, contentRange: line)
            guard policy.visibility(for: block) == .concealed, let rule = decorations.rule(at: line),
                  rule.intersects(dirtyRect) else { return nil }
            return (line, rule)
        }
    }

    func drawBlockListThematicBreaks(in dirtyRect: NSRect) {
        blockListRuleColor.setFill()
        for rule in thematicBreakRules(in: dirtyRect) {
            withStrength(ofTextAt: rule.line.location) { rule.rect.fill(using: .sourceOver) }
        }
    }

    var blockListRuleColor: NSColor {
        markdownContainer?.renderSettings.palette.pageRule ?? .separatorColor
    }

    // MARK: - Repainting

    /// Marks every bar, callout and rule whose block touches `characterRange` for redraw.
    ///
    /// They are as wide as the column and go beyond the edited line: the bar of a quote and the
    /// panel of a callout span all of its lines. A partial render repaints the changed line only,
    /// and would leave them stale or cut into pieces.
    func invalidateBlockListOverlays(intersectingCharacterRange characterRange: NSRange) {
        guard let layoutManager, let textContainer else { return }
        let blocks = sourceOrderedOverlayBlocks
        func hasOverlay(_ block: MarkdownBlock) -> Bool {
            switch block.kind {
            case .quote, .alert, .thematicBreak: true
            default: false
            }
        }
        var first = MarkdownPageDecorations.firstIndex(in: blocks, endingAtOrAfter: characterRange.location)
        var dirty = NSRect.null
        while first < blocks.count, blocks[first].sourceRange.location <= NSMaxRange(characterRange) {
            defer { first += 1 }
            guard hasOverlay(blocks[first]) else { continue }
            var range = blocks[first].sourceRange
            var above = first
            while above > 0, blocks[above].kind != .thematicBreak, hasOverlay(blocks[above - 1]) { above -= 1 }
            while first + 1 < blocks.count, blocks[first].kind != .thematicBreak, hasOverlay(blocks[first + 1]) {
                first += 1
            }
            range = NSUnionRange(blocks[above].sourceRange, blocks[first].sourceRange)
            guard let glyphs = renderableGlyphRange(forCharacterRange: range) else { continue }
            let lines = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            dirty = dirty.union(NSRect(x: 0, y: lines.minY, width: textContainer.size.width, height: lines.height))
        }
        guard !dirty.isNull else { return }
        setNeedsDisplay(
            dirty.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
                .insetBy(dx: 0, dy: -pageMetrics.panelGap)
        )
    }
}

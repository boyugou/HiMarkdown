import AppKit
import PlatformKit

/// Overlays driven by the last rendered block list rather than by transient
/// `NSTextStorage` attribute markers. Decoupling overlay visibility from the
/// attribute lifecycle eliminates the per-keystroke flicker that arises when
/// the partial-render apply path momentarily clears or has not yet written an
/// overlay's attribute key, or when the layout manager returns a transient
/// zero bounding rect for ranges outside the typed line.
extension MarkdownTextView {
    private struct OverlayContext {
        let layoutManager: NSLayoutManager
        let textContainer: NSTextContainer
        let textStorage: NSTextStorage
        let origin: NSPoint
        let left: CGFloat
        let right: CGFloat
        /// Character range of the glyphs intersecting the current `dirtyRect`.
        /// Blocks outside it are skipped BEFORE any `boundingRect` query, so a
        /// draw pass costs O(visible blocks), not O(document blocks) — the
        /// `boundingRect(forGlyphRange:)` call forces layout and would
        /// otherwise be paid for every off-screen block on every frame.
        let visibleCharacterRange: NSRange
    }

    private func overlayContext(in dirtyRect: NSRect) -> OverlayContext? {
        guard let layoutManager,
              let textContainer,
              let textStorage,
              textStorage.length > 0 else {
            return nil
        }
        let origin = textContainerOrigin
        let left = origin.x + MarkdownBlockMetrics.columnMargin
        let right = origin.x + textContainer.size.width - MarkdownBlockMetrics.columnMargin
        guard right > left else { return nil }
        let containerRect = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        let visibleChars = visibleGlyphs.length > 0
            ? layoutManager.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)
            : NSRange(location: 0, length: 0)
        return OverlayContext(
            layoutManager: layoutManager,
            textContainer: textContainer,
            textStorage: textStorage,
            origin: origin,
            left: left,
            right: right,
            visibleCharacterRange: visibleChars
        )
    }

    /// Bounding rect (in view coordinates) of the glyphs covering `range`, or
    /// nil if the range is out of bounds, the layout manager has no glyphs for
    /// it yet, or the range lies outside the visible viewport (so off-screen
    /// blocks never trigger a forced layout query).
    private func blockBoundingRect(for range: NSRange, in ctx: OverlayContext) -> NSRect? {
        guard NSIntersectionRange(range, ctx.visibleCharacterRange).length > 0
            || range.location == ctx.visibleCharacterRange.location else {
            return nil
        }
        guard let glyphRange = renderableGlyphRange(forCharacterRange: range) else { return nil }
        var rect = ctx.layoutManager.boundingRect(forGlyphRange: glyphRange, in: ctx.textContainer)
        rect.origin.x += ctx.origin.x
        rect.origin.y += ctx.origin.y
        return rect
    }

    private func sourceOrderedOverlayBlocks(in ctx: OverlayContext) -> [MarkdownBlock]? {
        if let blocks = markdownContainer?.lastRenderedReparseBlocks {
            return blocks
        }
        return markdownContainer?.lastRenderedDocument.map {
            MarkdownReparseWindowPlanner.sourceOrderedBlocks($0.blocks)
        }
    }

    private func visibleOverlayBlocks(in ctx: OverlayContext) -> ArraySlice<MarkdownBlock>? {
        guard let blocks = sourceOrderedOverlayBlocks(in: ctx) else { return nil }
        let start = firstOverlayBlockIndex(in: blocks, visibleLocation: ctx.visibleCharacterRange.location)
        return blocks[start...]
    }

    private func firstOverlayBlockIndex(in blocks: [MarkdownBlock], visibleLocation: Int) -> Int {
        var low = blocks.startIndex
        var high = blocks.endIndex
        while low < high {
            let mid = low + (high - low) / 2
            if NSMaxRange(blocks[mid].sourceRange) < visibleLocation {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private func blockCanAffectOverlay(_ block: MarkdownBlock, in ctx: OverlayContext) -> Bool {
        NSIntersectionRange(block.sourceRange, ctx.visibleCharacterRange).length > 0
            || block.sourceRange.location == ctx.visibleCharacterRange.location
    }

    /// Marks the full drawn band of every block-list overlay (blockquote bar,
    /// thematic-break rule, H1/H2 divider, alert background) whose block touches
    /// `characterRange` for redraw. These overlays span the full text column and
    /// extend beyond the edited glyph line (divider under-hang, alert −4 inset,
    /// the whole coalesced quote run), so a partial render that repaints only the
    /// changed line can otherwise leave them stale or half-painted — the same
    /// class as the inline-code pill. Called from the overlay-invalidation path
    /// the partial-render apply already runs.
    func invalidateBlockListOverlays(intersectingCharacterRange characterRange: NSRange) {
        guard let layoutManager, let textContainer,
              let blocks = markdownContainer?.lastRenderedReparseBlocks
              ?? markdownContainer?.lastRenderedDocument.map({
                  MarkdownReparseWindowPlanner.sourceOrderedBlocks($0.blocks)
              }) else {
            return
        }
        let origin = textContainerOrigin
        func matches(_ block: MarkdownBlock) -> Bool {
            NSIntersectionRange(block.sourceRange, characterRange).length > 0
                || block.sourceRange.location == characterRange.location
                || NSMaxRange(block.sourceRange) == characterRange.location
        }
        // The blockquote rail and alert band are coalesced across consecutive
        // quote/alert lines, so a per-line active-state change (the caret
        // revealing one line's marker and shifting its layout) must redraw the
        // WHOLE run — invalidating only the touched line left the rail split with
        // a gap, or the band cut short, until the next full render. Expand every
        // touched quote/alert block to its contiguous run; other overlays
        // (heading divider, thematic break) are single-line and stay as-is.
        func coalesces(_ kind: MarkdownBlock.Kind) -> Bool {
            switch kind { case .quote, .alert: return true; default: return false }
        }
        var indices = Set<Int>()
        for (i, block) in blocks.enumerated() where blockHasListOverlay(block.kind) && matches(block) {
            indices.insert(i)
            guard coalesces(block.kind) else { continue }
            var lo = i, hi = i
            while lo > 0, coalesces(blocks[lo - 1].kind) { lo -= 1 }
            while hi < blocks.count - 1, coalesces(blocks[hi + 1].kind) { hi += 1 }
            for j in lo...hi { indices.insert(j) }
        }
        var union = NSRect.zero
        var found = false
        for j in indices.sorted() {
            guard let glyphRange = renderableGlyphRange(forCharacterRange: blocks[j].sourceRange) else { continue }
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x = origin.x
            rect.size.width = textContainer.size.width
            rect.origin.y += origin.y
            // Pad vertically to cover the H1 divider under-hang (8pt), the alert
            // background's −4 inset, and the thematic-break rule band.
            rect = rect.insetBy(dx: 0, dy: -12)
            union = found ? union.union(rect) : rect
            found = true
        }
        if found { setNeedsDisplay(union) }
    }

    private func blockHasListOverlay(_ kind: MarkdownBlock.Kind) -> Bool {
        switch kind {
        case .quote, .thematicBreak, .alert:
            return true
        case .heading(let level):
            return level <= 2   // only H1/H2 draw a divider
        default:
            return false
        }
    }

    /// Active ranges for the current frame, used to decide which blocks should
    /// reveal their source markup. Pulled from the live selection rather than
    /// the last render snapshot so selection-only moves see immediate overlay
    /// updates without waiting for the next debounced render commit.
    private func currentActiveRanges() -> [NSRange] {
        let ranges = selectedRanges.map(\.rangeValue)
        return ranges.isEmpty ? [] : ranges
    }

    private func currentVisibilityPolicy() -> MarkupVisibilityPolicy {
        MarkupVisibilityPolicy(
            activeRanges: currentActiveRanges(),
            revealsSimpleBlockMarkupOnFocus: markdownContainer?.renderSettings.revealsSimpleBlockMarkupOnFocus ?? false
        )
    }

    /// Use the rendered blocks when their offsets are current. Between a
    /// character edit and the next render, text storage has already shifted
    /// the rule's attributes to its live line, while cached offsets still
    /// point at the previous text.
    func thematicBreakRuleRects(in dirtyRect: NSRect) -> [NSRect] {
        guard let ctx = overlayContext(in: dirtyRect) else { return [] }
        let policy = currentVisibilityPolicy()
        var rules: [NSRect] = []
        func appendRule(for block: MarkdownBlock) {
            guard blockCanAffectOverlay(block, in: ctx), policy.visibility(for: block) == .concealed,
                  let rect = blockBoundingRect(for: block.sourceRange, in: ctx),
                  rect.intersects(dirtyRect) else { return }
            // Keep the rule heavier than a heading's hairline divider.
            let thickness: CGFloat = 2.5
            let y = (rect.midY - thickness / 2).rounded()
            rules.append(NSRect(x: ctx.left, y: y, width: ctx.right - ctx.left, height: thickness))
        }
        if let container = markdownContainer, container.lastRenderedTextVersion != container.textVersion {
            ctx.textStorage
                .enumerateAttribute(.hiMarkdownThematicBreakLine, in: ctx.visibleCharacterRange) { value, range, _ in
                    guard value != nil else { return }
                    appendRule(for: MarkdownBlock(
                        kind: .thematicBreak,
                        sourceRange: range,
                        markupRange: nil,
                        contentRange: range
                    ))
                }
        } else if let blocks = visibleOverlayBlocks(in: ctx) {
            for block in blocks where block.kind == .thematicBreak {
                if block.sourceRange.location > ctx.visibleCharacterRange.upperBound { break }
                appendRule(for: block)
            }
        }
        return rules
    }

    func drawBlockListThematicBreaks(in dirtyRect: NSRect) {
        let rules = thematicBreakRuleRects(in: dirtyRect)
        guard !rules.isEmpty else { return }
        blockListRuleColor.setFill()
        for rule in rules { rule.fill() }
    }

    /// Stroke/fill color for the thematic-break rule. Stronger than the heading
    /// divider so the two are visually distinct.
    var blockListRuleColor: NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else {
            return NSColor.separatorColor
        }
        return palette.color(.secondaryText).withAlphaComponent(0.45)
    }

    /// Paints the tinted rounded background behind each alert callout,
    /// including while editing its header or body. Block-list driven like
    /// `drawBlockListThematicBreaks`.
    func drawBlockListAlertBackgrounds(in dirtyRect: NSRect) {
        guard let ctx = overlayContext(in: dirtyRect),
              let blocks = visibleOverlayBlocks(in: ctx) else { return }
        for block in blocks {
            if block.sourceRange.location > ctx.visibleCharacterRange.upperBound { break }
            guard blockCanAffectOverlay(block, in: ctx) else { continue }
            guard case .alert(let kind) = block.kind else { continue }
            guard let painted = alertBackgroundRect(for: block, in: ctx) else { continue }
            guard painted.intersects(dirtyRect) else { continue }
            let accent = alertAccent(for: kind)
            let path = NSBezierPath(roundedRect: painted, xRadius: CornerRadius.control, yRadius: CornerRadius.control)
            accent.withAlphaComponent(0.10).setFill()
            path.fill()
            // Accent left bar — the callout's primary visual identity.
            let bar = NSRect(
                x: MarkdownBlockMetrics.leadingX(
                    offset: 0, width: 4, left: painted.minX, right: painted.maxX,
                    startsAtRight: ctx.textStorage.lineStartsAtRight(at: block.sourceRange.location)
                ),
                y: painted.minY, width: 4, height: painted.height
            )
            accent.setFill()
            NSBezierPath(roundedRect: bar, xRadius: CornerRadius.bar, yRadius: CornerRadius.bar).fill()
        }
    }

    /// The tinted-background rect for an alert callout: the column width, spanning
    /// the first line's top to the LAST line's text bottom (its used rect, not the
    /// fragment) plus a small inset. Excluding the trailing paragraph spacing keeps
    /// the band tight to the text, so consecutive callouts read as separate cards
    /// with a clear gap between them instead of one continuous block.
    private func alertBackgroundRect(for block: MarkdownBlock, in ctx: OverlayContext) -> NSRect? {
        guard NSIntersectionRange(block.sourceRange, ctx.visibleCharacterRange).length > 0
            || block.sourceRange.location == ctx.visibleCharacterRange.location,
            let glyphRange = renderableGlyphRange(forCharacterRange: block.sourceRange) else { return nil }
        let topFragment = ctx.layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        let lastGlyph = max(glyphRange.location, NSMaxRange(glyphRange) - 1)
        let bottomUsed = ctx.layoutManager.lineFragmentUsedRect(forGlyphAt: lastGlyph, effectiveRange: nil)
        let top = topFragment.minY + ctx.origin.y
        let bottom = bottomUsed.maxY + ctx.origin.y
        guard bottom > top else { return nil }
        return NSRect(x: ctx.left, y: top, width: ctx.right - ctx.left, height: bottom - top).insetBy(dx: 0, dy: -4)
    }

    /// Paints the tinted band + accent bar for an alert nested inside a blockquote
    /// (`> > [!WARNING]`). The alert parser matches a single `>` level, so a nested
    /// alert is a run of `.quote` blocks rather than an `.alert` block; this detects
    /// that run from the block list (a depth >= 2 quote whose stripped content opens
    /// `[!KIND]`, extended over the following depth >= 2 lines) and paints the
    /// callout band over it, indented past the outer quote bar. Drawn after the
    /// quote bars so the accent bar sits over the inner rail. The icon + KIND header
    /// is installed by `applyQuotedAlertStyle`.
    func drawBlockListNestedAlertBackgrounds(in dirtyRect: NSRect) {
        guard let ctx = overlayContext(in: dirtyRect), let blocks = visibleOverlayBlocks(in: ctx) else { return }
        let source = string as NSString
        let blockArray = Array(blocks)
        var i = 0
        while i < blockArray.count {
            let block = blockArray[i]
            if block.sourceRange.location > ctx.visibleCharacterRange.upperBound { break }
            guard block.kind == .quote,
                  let kind = nestedAlertKind(atLineStart: block.sourceRange.location, source: source)
            else { i += 1; continue }
            var runEnd = i
            while runEnd + 1 < blockArray.count {
                let next = blockArray[runEnd + 1]
                guard next.kind == .quote,
                      MarkdownBlockquote.markerRun(atLineStart: next.sourceRange.location, in: source).depth >= 2
                else { break }
                runEnd += 1
            }
            drawNestedAlertBand(
                headerBlock: block,
                lastBlock: blockArray[runEnd],
                kind: kind,
                in: ctx,
                dirtyRect: dirtyRect
            )
            i = runEnd + 1
        }
    }

    /// The alert kind of a `> > [!KIND]` line (depth >= 2 with an opening alert
    /// marker after the quote markers), or nil.
    private func nestedAlertKind(atLineStart location: Int, source ns: NSString) -> MarkdownBlock.AlertKind? {
        let marker = MarkdownBlockquote.markerRun(atLineStart: location, in: ns)
        guard marker.depth >= 2 else { return nil }
        let lineEnd = NSMaxRange(ns.lineRange(for: NSRange(location: location, length: 0)))
        var i = NSMaxRange(marker.range)
        while i < lineEnd, ns.character(at: i) == 0x20 || ns.character(at: i) == 0x09 { i += 1 }
        guard i + 2 < lineEnd, ns.character(at: i) == 0x5B, ns.character(at: i + 1) == 0x21 else { return nil } // [ !
        var j = i + 2
        while j < lineEnd, ns.character(at: j) != 0x5D { j += 1 }
        guard j < lineEnd else { return nil }
        let kindText = ns.substring(with: NSRange(location: i + 2, length: j - (i + 2)))
            .trimmingCharacters(in: .whitespaces).lowercased()
        return MarkdownBlock.AlertKind(rawValue: kindText)
    }

    private func drawNestedAlertBand(
        headerBlock: MarkdownBlock,
        lastBlock: MarkdownBlock,
        kind: MarkdownBlock.AlertKind,
        in ctx: OverlayContext,
        dirtyRect: NSRect
    ) {
        let depth = MarkdownBlockquote.markerRun(atLineStart: headerBlock.sourceRange.location, in: string as NSString)
            .depth
        guard let topGlyphs = renderableGlyphRange(forCharacterRange: headerBlock.sourceRange),
              let bottomGlyphs = renderableGlyphRange(forCharacterRange: lastBlock.sourceRange) else { return }
        let topFragment = ctx.layoutManager.lineFragmentRect(forGlyphAt: topGlyphs.location, effectiveRange: nil)
        let bottomUsed = ctx.layoutManager.lineFragmentUsedRect(
            forGlyphAt: max(bottomGlyphs.location, NSMaxRange(bottomGlyphs) - 1),
            effectiveRange: nil
        )
        let top = topFragment.minY + ctx.origin.y
        let bottom = bottomUsed.maxY + ctx.origin.y
        guard bottom > top else { return }
        let indent = 6 + CGFloat(max(0, depth - 1)) * MarkdownAttributeRenderer.quoteIndentStep
        let startsAtRight = ctx.textStorage.lineStartsAtRight(at: headerBlock.sourceRange.location)
        func x(_ width: CGFloat) -> CGFloat {
            MarkdownBlockMetrics.leadingX(
                offset: indent, width: width, left: ctx.origin.x, right: ctx.right, startsAtRight: startsAtRight
            )
        }
        let width = ctx.right - ctx.origin.x - indent
        let band = NSRect(x: x(width), y: top, width: width, height: bottom - top).insetBy(dx: 0, dy: -4)
        guard band.intersects(dirtyRect) else { return }
        let accent = alertAccent(for: kind)
        accent.withAlphaComponent(0.10).setFill()
        NSBezierPath(roundedRect: band, xRadius: CornerRadius.control, yRadius: CornerRadius.control).fill()
        let bar = NSRect(x: x(4), y: band.minY, width: 4, height: band.height)
        accent.setFill()
        NSBezierPath(roundedRect: bar, xRadius: CornerRadius.bar, yRadius: CornerRadius.bar).fill()
    }

    /// Paints a continuous left-edge bar over each `.quote` block,
    /// independent of the per-line `>` marker attachments. The attachments
    /// alone leave visible gaps where wrapped lines or theme line-height
    /// settings widen the inter-line space, making the quote barely
    /// distinguishable from a plain indent (this was the user-reported
    /// regression across themes).
    func drawBlockListBlockquoteBars(in dirtyRect: NSRect) {
        let color = blockquoteBarColor
        enumerateBlockquoteBarRects(in: dirtyRect) { bar in
            color.setFill()
            NSBezierPath(roundedRect: bar, xRadius: CornerRadius.bar, yRadius: CornerRadius.bar).fill()
        }
    }

    func enumerateBlockquoteBarRects(in dirtyRect: NSRect, _ visit: (NSRect) -> Void) {
        guard let ctx = overlayContext(in: dirtyRect),
              let blocks = visibleOverlayBlocks(in: ctx), let storage = textStorage else { return }
        let barWidth: CGFloat = 4
        let source = string as NSString

        // A multi-line blockquote is parsed as one `.quote` block per source line.
        // Coalesce consecutive quote lines into a run and paint one continuous bar
        // per nesting level (spanning the contiguous lines that reach that depth),
        // so the rail reads as a single bar instead of per-line dashes with gaps.
        // All lines of a quote start at the same side, except for code in it.
        var run: [(rect: NSRect, depth: Int, startsAtRight: Bool)] = []
        func flushRun() {
            guard !run.isEmpty else { return }
            let startsAtRight = run.contains(where: \.startsAtRight)
            let maxDepth = run.map(\.depth).max() ?? 1
            for level in 0..<maxDepth {
                var segment: NSRect?
                func emit() {
                    if let s = segment {
                        let bar = NSRect(
                            x: MarkdownBlockMetrics.leadingX(
                                offset: CGFloat(level) * MarkdownAttributeRenderer.quoteIndentStep, width: barWidth,
                                left: ctx.left, right: ctx.right, startsAtRight: startsAtRight
                            ),
                            y: s.minY + 1, width: barWidth, height: max(0, s.height - 2)
                        )
                        if bar.intersects(dirtyRect) { visit(bar) }
                    }
                    segment = nil
                }
                for line in run {
                    if line.depth > level {
                        segment = segment.map { NSUnionRect($0, line.rect) } ?? line.rect
                    } else {
                        emit()
                    }
                }
                emit()
            }
            run = []
        }

        for block in blocks {
            if block.sourceRange.location > ctx.visibleCharacterRange.upperBound { break }
            let railDepth = MarkdownBlockquote.railDepth(for: block, in: storage, source: source)
            guard railDepth >= 1 else {
                flushRun()
                continue
            }
            // Keep the run OPEN across a quote member with no renderable rect (a
            // collapsed / concealed line — e.g. a quoted table's separator and data
            // rows replaced by the grid image), so the rail stays continuous instead
            // of breaking into segments around those rows.
            if blockCanAffectOverlay(block, in: ctx),
               let rect = blockBoundingRect(for: block.sourceRange, in: ctx) {
                run.append((rect, railDepth, storage.lineStartsAtRight(at: block.sourceRange.location)))
            }
        }
        flushRun()
    }

    var blockquoteBarColor: NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else {
            return NSColor.tertiaryLabelColor
        }
        // Stronger than the quote text but still quiet: the bar must read as a
        // structural affordance without turning every quote into an accent block.
        return palette.color(.secondaryText).withAlphaComponent(0.55)
    }

    /// Paints a subtle bottom divider under each H1 / H2 heading block — the
    /// hairline that separates the page title from its body.
    /// Driven from the cached block list so the divider stays stable across
    /// in-flight edits and never depends on a transient attribute marker.
    func drawBlockListHeadingDividers(in dirtyRect: NSRect) {
        headingDividerColor.setFill()
        for rect in headingDividerRects(in: dirtyRect) { rect.fill() }
    }

    func headingDividerRects(in dirtyRect: NSRect) -> [NSRect] {
        // The divider can be dirty even when its title is just above the clip.
        guard let ctx = overlayContext(in: dirtyRect.insetBy(dx: 0, dy: -12)),
              let blocks = visibleOverlayBlocks(in: ctx) else { return [] }
        let policy = currentVisibilityPolicy()
        var dividers: [NSRect] = []
        for block in blocks {
            if block.sourceRange.location > ctx.visibleCharacterRange.upperBound { break }
            guard blockCanAffectOverlay(block, in: ctx) else { continue }
            guard !block.isEmptyHeading else { continue }
            let underHang: CGFloat
            switch block.kind {
            case .heading(level: 1): underHang = 8
            case .heading(level: 2): underHang = 6
            default: continue
            }
            let isSetext = block.setextUnderlineRange != nil
            // The literal underline supplies its own divider when revealed.
            guard !isSetext || policy.markupVisibility(for: block) == .concealed else { continue }
            let title = isSetext ? block.contentRange : block.sourceRange
            guard let rect = blockBoundingRect(for: title, in: ctx) else { continue }
            let y = (rect.maxY + underHang).rounded() + 0.5
            let line = NSRect(x: ctx.left, y: y, width: ctx.right - ctx.left, height: 1)
            if line.intersects(dirtyRect) { dividers.append(line) }
        }
        return dividers
    }

    var headingDividerColor: NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else {
            return NSColor.separatorColor
        }
        return palette.color(.secondaryText).withAlphaComponent(0.22)
    }

    private func alertAccent(for kind: MarkdownBlock.AlertKind) -> NSColor {
        MarkdownAttributeRenderer.alertAccent(
            for: kind,
            prefersDark: markdownContainer?.renderSettings.palette.theme.prefersDarkAppearance
        )
    }
}

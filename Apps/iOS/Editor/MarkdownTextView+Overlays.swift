import MarkdownCore
import MarkdownRender
import PlatformKit
import UIKit

/// Paints the manually-rendered glyphs that replace concealed source markup —
/// list bullets, task checkboxes, and block / inline rendered images (tables,
/// math, pictures). Positions come from `NSLayoutManager` glyph geometry, the
/// same source the macOS editor uses; drawing is UIKit-native (top-left, y-down,
/// so no vertical flip is needed).
extension MarkdownTextView {
    /// Rect (view/content coordinates) of the glyphs covering `range`, or nil if
    /// the range is out of bounds or unlaid.
    func glyphRect(forCharacterRange range: NSRange) -> CGRect? {
        guard let layoutManager = optionalLayoutManager else { return nil }
        let length = (textStorage.string as NSString).length
        guard range.location >= 0, NSMaxRange(range) <= length, range.length > 0 else { return nil }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return nil }
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textContainerInset.left
        rect.origin.y += textContainerInset.top
        // The layout manager can return a non-finite rect mid-layout; a caller
        // that draws it would pass NaN to CoreGraphics. Skip until layout settles.
        guard rect.hasFiniteComponents else { return nil }
        return rect
    }

    /// Line-fragment rect (view coordinates) for the glyph at `characterIndex`.
    func lineFragmentRect(forCharacterAt characterIndex: Int) -> CGRect? {
        guard let layoutManager = optionalLayoutManager else { return nil }
        let glyphIndex = layoutManager.glyphIndexForCharacter(at: characterIndex)
        var rect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        rect.origin.x += textContainerInset.left
        rect.origin.y += textContainerInset.top
        guard rect.hasFiniteComponents else { return nil }
        return rect
    }

    private var optionalLayoutManager: NSLayoutManager? {
        // UITextView created with a TextKit 1 container exposes its layout
        // manager directly.
        layoutManager
    }

    /// Dirty rectangles are in text-view coordinates. Include neighboring lines
    /// for rounded panel edges, language labels, and glyphs that overhang a line.
    private func overlayCharacterRange(in rect: CGRect) -> NSRange {
        let full = NSRange(location: 0, length: textStorage.length)
        guard full.length > 0, !rect.isInfinite else { return full }
        guard !rect.isNull, rect.height > 0, textContainer.size.width > 0 else { return NSRange() }
        let padding = max(24, bodyFontSize * 2)
        let band = CGRect(
            x: 0,
            y: rect.minY - textContainerInset.top - padding,
            width: textContainer.size.width,
            height: rect.height + 2 * padding
        )
        let glyphs = layoutManager.glyphRange(forBoundingRect: band, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    private func overlayBlocks(in rect: CGRect) -> ArraySlice<MarkdownBlock> {
        guard let renderedIndex else { return [] }
        let scope = overlayCharacterRange(in: rect)
        guard scope.length > 0 else { return [] }
        return renderedIndex.blocks[renderedIndex.blockIndex.candidateIndices(touching: scope)]
    }

    func enumerateOverlay(_ key: NSAttributedString.Key, in rect: CGRect, visit: (Any, NSRange) -> Void) {
        let scope = overlayCharacterRange(in: rect)
        guard scope.length > 0 else { return }
        let full = NSRange(location: 0, length: textStorage.length)
        textStorage.enumerateAttribute(key, in: scope) { value, run, _ in
            guard let value else { return }
            // Enumeration clips its first and last runs. Recover a complete
            // carrier/panel so its geometry stays fixed while scrolling.
            var range = run
            if run.location == scope.location && scope.location > 0
                || NSMaxRange(run) == NSMaxRange(scope) && NSMaxRange(scope) < full.length {
                _ = textStorage.attribute(key, at: run.location, longestEffectiveRange: &range, in: full)
            }
            visit(value, range)
        }
    }

    // MARK: - Bullets

    func drawBulletGlyphs(in rect: CGRect) {
        guard let layoutManager = optionalLayoutManager else { return }
        enumerateOverlay(.hiMarkdownBulletGlyph, in: rect) { value, markerRange in
            guard let glyph = value as? MarkdownBulletGlyph,
                  let box = glyphRect(forCharacterRange: markerRange) else { return }
            // Center the bullet on the text's x-height, not the line-fragment
            // midline (which floats high on a tall-carrier line — one whose line
            // box is enlarged by an inline image / math glyph or added spacing).
            // Baseline = inset + line-fragment top + glyph location.y; x-height
            // center = baseline - xHeight/2. Mirrors the macOS editor.
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: markerRange.location)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let baselineY = self.textContainerInset.top + lineRect.minY + layoutManager.location(forGlyphAt: glyphIndex)
                .y
            let font = (textStorage.attribute(.font, at: markerRange.location, effectiveRange: nil) as? UIFont)
                ?? UIFont.systemFont(ofSize: 16)
            let centerY = baselineY - font.xHeight / 2
            drawBullet(glyph, at: markerRange.location, lineHeight: box.height, centerY: centerY)
        }
    }

    private func drawBullet(_ glyph: MarkdownBulletGlyph, at location: Int, lineHeight: CGFloat, centerY: CGFloat) {
        let diameter = min(lineHeight * 0.30, max(7.0, bodyFontSize * 0.45))
        guard let x = optionalLayoutManager?.leadingX(ofDrawing: diameter + 2, forCharacterAt: location) else { return }
        let cx = textContainerInset.left + x + diameter / 2 + 1
        let cy = centerY
        let frame = CGRect(x: cx - diameter / 2, y: cy - diameter / 2, width: diameter, height: diameter)
        glyph.color.setFill()
        glyph.color.setStroke()
        switch glyph.depth {
        case 0:
            UIBezierPath(ovalIn: frame).fill()
        case 1:
            let ring = UIBezierPath(ovalIn: frame.insetBy(dx: 0.6, dy: 0.6))
            ring.lineWidth = 1.4
            ring.stroke()
        default:
            let side = diameter * 0.92
            UIBezierPath(rect: CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)).fill()
        }
    }

    // MARK: - Table of contents

    /// Paints a rendered `[toc]` table of contents — a nested heading list — in
    /// the height reserved on its carrier line by the renderer. Each row is
    /// indented by heading level and drawn in the accent color. Without this the
    /// `[toc]` carrier reserves a tall blank region and draws nothing, leaving a
    /// gap with the document body pushed below it. Mirrors the Mac editor.
    func drawTableOfContents(in rect: CGRect) {
        for item in tableOfContentsRowDrawItems(in: rect) {
            (item.row.entry.title as NSString).draw(
                in: item.rect, withAttributes: item.row.titleAttributes(color: tocAccentColor)
            )
        }
    }

    typealias ContentsRow = (rect: CGRect, row: MarkdownTableOfContentsGlyph.Row, carrierRange: NSRange)

    /// Row rects (view coordinates) for every rendered `[toc]` row. The carrier
    /// rect anchors to the line fragment, NOT the carrier glyph's bounding box:
    /// the renderer reserves the list height with a tall clear font whose ink
    /// bounds overshoot the clamped line, so `boundingRect` would scatter the
    /// rows outside the reserved region.
    func tableOfContentsRowDrawItems(in rect: CGRect = .infinite) -> [ContentsRow] {
        var items: [ContentsRow] = []
        enumerateOverlay(.hiMarkdownTableOfContents, in: rect) { value, charRange in
            guard let glyph = value as? MarkdownTableOfContentsGlyph,
                  let carrier = self.reservedRect(forCharacterAt: charRange.location) else { return }
            let top = carrier.minY + max(0, carrier.height - glyph.drawSize.height) / 2
            for row in glyph.rows {
                let frame = row.frame.offsetBy(dx: carrier.minX, dy: top)
                if frame.intersects(rect) { items.append((frame, row, charRange)) }
            }
        }
        return items
    }

    func tableOfContentsRow(at point: CGPoint) -> ContentsRow? {
        let probe = CGRect(origin: point, size: CGSize(width: 1, height: 1))
        return tableOfContentsRowDrawItems(in: probe).first { $0.rect.contains(point) }
    }

    /// The band a block reserves in its line, in view coordinates and as wide as
    /// the column.
    private func reservedRect(forCharacterAt characterIndex: Int) -> CGRect? {
        guard let line = lineFragmentRect(forCharacterAt: characterIndex) else { return nil }
        let style = textStorage.attribute(.paragraphStyle, at: characterIndex, effectiveRange: nil)
        return MarkdownBlockMetrics.reservedBand(in: line, style: style as? NSParagraphStyle)
    }

    // MARK: - Checkboxes

    func drawCheckboxGlyphs(in rect: CGRect) {
        enumerateOverlay(.hiMarkdownCheckboxGlyph, in: rect) { value, markerRange in
            guard let glyph = value as? MarkdownCheckboxGlyph,
                  let box = glyphRect(forCharacterRange: markerRange) else { return }
            let pointSize = box.height * 0.72
            guard let image = MarkdownCheckboxImageCache.image(
                isChecked: glyph.isChecked,
                pointSize: pointSize,
                color: glyph.color
            ) else { return }
            let size = image.size
            guard let x = optionalLayoutManager?.leadingX(ofDrawing: size.width, forCharacterAt: markerRange.location)
            else { return }
            let left = textContainerInset.left + x
            image.draw(in: CGRect(x: left, y: box.midY - size.height / 2, width: size.width, height: size.height))
        }
    }

    // MARK: - Block images (tables, math, pictures)

    func drawBlockImageGlyphs(in rect: CGRect) {
        enumerateOverlay(.hiMarkdownBlockImageGlyph, in: rect) { value, carrierRange in
            guard let glyph = value as? MarkdownBlockImageGlyph,
                  let drawRect = blockImageGlyphDrawRect(glyph: glyph, carrierRange: carrierRange) else { return }
            traitCollection.performAsCurrent { glyph.draw(in: drawRect, clippedTo: rect) }
            glyph.drawEquationNumber(rightEdge: blockRightEdge, beside: drawRect)
        }
    }

    private var blockLeftEdge: CGFloat { textContainerInset.left + MarkdownBlockMetrics.columnMargin }

    /// The right edge that blocks and equation numbers end at.
    private var blockRightEdge: CGFloat {
        textContainerInset.left + textContainer.size.width - MarkdownBlockMetrics.columnMargin
    }

    /// Draw rect (view coordinates) for a block-image glyph. Honors the carrier
    /// paragraph's head indent so a table / math nested in a blockquote sits
    /// inside the blockquote rail rather than painting over it (mirroring the
    /// macOS editor). The draw pass and the table hit-test share this geometry so
    /// a tap lands where the image actually drew.
    ///
    /// The width is the glyph's own `drawSize`, which the renderer already fit to
    /// the render-time column. A second live-column clamp is deliberately NOT
    /// applied: the glyph carries no record of the width it was fit to, so a
    /// hit-test-time clamp cannot tell a genuinely-too-wide stale image (a brief
    /// pre-re-render transient) from one that already fits, and scaling
    /// `frame.rect.width` would desynchronize it from the table cell hit-test,
    /// which maps a tap to a cell via `frame.rect.width / layout.totalWidth`.
    func blockImageGlyphDrawRect(glyph: MarkdownBlockImageGlyph, carrierRange: NSRange) -> CGRect? {
        guard let line = reservedRect(forCharacterAt: carrierRange.location) else { return nil }
        let headIndent = (textStorage.attribute(
            .paragraphStyle,
            at: carrierRange.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent ?? 0
        let startsAtRight = textStorage.lineStartsAtRight(at: carrierRange.location)
        let size = glyph.drawSize
        let x = glyph.originX(
            width: size.width,
            left: blockLeftEdge + (startsAtRight ? 0 : headIndent),
            right: blockRightEdge - (startsAtRight ? headIndent : 0),
            startsAtRight: startsAtRight
        )
        return CGRect(x: x, y: line.minY, width: size.width, height: size.height)
    }

    // MARK: - Blockquote bars and thematic-break rules

    /// View-coordinate bounding rect covering a block's source range, or nil if
    /// it is unlaid.
    private func blockBoundingRect(for sourceRange: NSRange) -> CGRect? {
        guard let layoutManager = optionalLayoutManager else { return nil }
        let length = (textStorage.string as NSString).length
        let clamped = NSRange(
            location: min(sourceRange.location, length),
            length: min(sourceRange.length, max(0, length - min(sourceRange.location, length)))
        )
        guard clamped.length > 0 else { return nil }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: clamped, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return nil }
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textContainerInset.left
        rect.origin.y += textContainerInset.top
        return rect
    }

    /// Paints a continuous left-edge bar over each blockquote, one per nesting
    /// level, coalescing the per-line `.quote` blocks into a single rail.
    func drawBlockquoteBars(in rect: CGRect) {
        guard let renderedIndex else { return }
        let source = renderedIndex.source
        let barWidth: CGFloat = 4

        // All lines of a quote start at the same side, except for code in it.
        var run: [(rect: CGRect, depth: Int, startsAtRight: Bool)] = []
        func flush() {
            guard !run.isEmpty else { return }
            let startsAtRight = run.contains(where: \.startsAtRight)
            let maxDepth = run.map(\.depth).max() ?? 1
            for level in 0..<maxDepth {
                var segment: CGRect?
                func emit() {
                    if let s = segment {
                        let bar = CGRect(
                            x: MarkdownBlockMetrics.leadingX(
                                offset: CGFloat(level) * quoteIndentStep, width: barWidth,
                                left: blockLeftEdge, right: blockRightEdge, startsAtRight: startsAtRight
                            ),
                            y: s.minY + 1,
                            width: barWidth,
                            height: max(0, s.height - 2)
                        )
                        quoteBarColor.setFill()
                        UIBezierPath(roundedRect: bar, cornerRadius: CornerRadius.bar).fill()
                    }
                    segment = nil
                }
                for line in run {
                    if line.depth > level {
                        segment = segment.map { $0.union(line.rect) } ?? line.rect
                    } else {
                        emit()
                    }
                }
                emit()
            }
            run = []
        }

        for block in overlayBlocks(in: rect) {
            let railDepth = MarkdownBlockquote.railDepth(for: block, in: textStorage, source: source)
            guard railDepth >= 1 else {
                flush()
                continue
            }
            // Keep the run open across a quote member with no renderable rect (a
            // collapsed/concealed line, e.g. a quoted table's grid-replaced rows)
            // so the rail stays continuous instead of breaking around them.
            if let lineRect = blockBoundingRect(for: block.sourceRange) {
                run.append((lineRect, railDepth, textStorage.lineStartsAtRight(at: block.sourceRange.location)))
            }
        }
        flush()
    }

    /// Paints a full-width horizontal rule for each thematic break (`---`).
    func drawThematicBreaks(in rect: CGRect) {
        guard !renderedBlocks.isEmpty else { return }
        let left = textContainerInset.left
        let right = textContainerInset.left + textContainer.size.width
        let thickness: CGFloat = 2
        for block in overlayBlocks(in: rect) where block.kind == .thematicBreak {
            guard let lineRect = blockBoundingRect(for: block.sourceRange) else { continue }
            let y = lineRect.midY - thickness / 2
            thematicRuleColor.setFill()
            UIBezierPath(rect: CGRect(x: left, y: y, width: right - left, height: thickness)).fill()
        }
    }

    /// The hairline rules drawn under H1 and H2 headings (none for H3-H6 or other
    /// blocks), spanning the text column — the same chrome the macOS editor draws,
    /// so a heading reads as a titled section divider. H1 hangs the rule 8pt below
    /// the heading, H2 6pt. Exposed (rather than inlined into the draw pass) so the
    /// geometry can be unit-tested without a live draw.
    func headingDividerRects(in rect: CGRect = .infinite) -> [CGRect] {
        guard !renderedBlocks.isEmpty else { return [] }
        let left = textContainerInset.left
        let right = textContainerInset.left + textContainer.size.width
        guard right > left else { return [] }
        var rects: [CGRect] = []
        for block in overlayBlocks(in: rect) {
            guard !block.isEmptyHeading else { continue }
            let underHang: CGFloat
            switch block.kind {
            case .heading(level: 1): underHang = 8
            case .heading(level: 2): underHang = 6
            default: continue
            }
            guard let headingRect = blockBoundingRect(for: block.sourceRange) else { continue }
            let y = (headingRect.maxY + underHang).rounded()
            rects.append(CGRect(x: left, y: y, width: right - left, height: 1))
        }
        return rects
    }

    func drawHeadingDividers(in rect: CGRect) {
        let color = headingDividerColor
        for line in headingDividerRects(in: rect) where line.intersects(rect) {
            color.setFill()
            UIBezierPath(rect: line).fill()
        }
    }

    /// Draws the dimmed placeholder prompt at the text origin when the document is
    /// empty, matching the Mac editor. The font tracks the body size so it sits
    /// where typing will begin.
    func drawPlaceholderIfNeeded() {
        guard isEditable, textStorage.length == 0, let placeholderText, !placeholderText.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: bodyFontSize),
            .foregroundColor: UIColor.placeholderText
        ]
        let origin = CGPoint(
            x: textContainerInset.left + textContainer.lineFragmentPadding,
            y: textContainerInset.top
        )
        (placeholderText as NSString).draw(at: origin, withAttributes: attributes)
    }

    // MARK: - Inline-code pills

    /// Appearance-adaptive fill behind inline `code` spans, matching the macOS
    /// editor's fixed badge gray.
    private var inlineCodeFillColor: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 99 / 255, green: 110 / 255, blue: 123 / 255, alpha: 0.38)
                : UIColor(red: 175 / 255, green: 184 / 255, blue: 193 / 255, alpha: 0.24)
        }
    }

    /// Paints a rounded pill behind each inline-code span, one per line fragment
    /// so a wrapped span stays hugging on both lines.
    func drawInlineCodeBackgrounds(in rect: CGRect) {
        guard let layoutManager = optionalLayoutManager else { return }
        let fill = inlineCodeFillColor
        for badge in NSAttributedString.Key.hiMarkdownBadges { enumerateOverlay(badge, in: rect) { _, codeRange in
            let glyphRange = layoutManager.glyphRange(forCharacterRange: codeRange, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            let inset = textContainerInset
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer
            ) { fragmentRect, _ in
                var pill = fragmentRect
                pill.origin.x += inset.left
                pill.origin.y += inset.top
                pill = pill.insetBy(dx: -2, dy: 1.5)
                // The layout manager can return a non-finite enclosing rect while
                // layout is still resolving; feeding a NaN/inf rect to UIBezierPath
                // passes NaN to CoreGraphics (the draw is silently dropped and the
                // console fills with NaN warnings). Skip it — a finite rect arrives
                // on the next draw pass once layout settles.
                guard pill.hasFiniteComponents else { return }
                let path = UIBezierPath(roundedRect: pill, cornerRadius: CornerRadius.mark)
                fill.setFill()
                path.fill()
            }
        } }
    }

    // MARK: - Code-block panels

    /// Draws one rounded full-width panel behind each contiguous code block.
    /// A complete fenced panel shares one style object. Indented code uses
    /// separate line blocks that belong to the same panel when adjacent.
    func drawCodeBlockPanels(in rect: CGRect) {
        guard let layoutManager = optionalLayoutManager else { return }

        var groups: [(rect: CGRect, style: MarkdownCodeBlockBackground)] = []
        enumerateOverlay(.hiMarkdownCodeBlock, in: rect) { value, range in
            guard let style = value as? MarkdownCodeBlockBackground, range.length > 0 else { return }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            // Union the line fragments' USED rects (the tight glyph box), not the
            // full fragment rects: a fragment rect bakes in the line-height leading
            // and the opening/closing fence's paragraph spacing, so the panel would
            // overshoot into the inter-block gap and bleed over the neighbouring
            // block, reading as a second outline / drop shadow. The used rect hugs
            // the code. (Math/diagram carriers, whose huge reserving font would
            // balloon a bounding rect, never carry `.hiMarkdownCodeBlock` — the
            // renderer strips it off block-image fences — so they cannot appear here.)
            var blockRect = CGRect.null
            layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, usedRect, _, _, _ in
                blockRect = blockRect.union(usedRect)
            }
            guard !blockRect.isNull else { return }
            blockRect.origin.x += textContainerInset.left
            blockRect.origin.y += textContainerInset.top
            // An untouched panel's original source offset can now belong to
            // a neighboring panel after typing above it. Compare the styles
            // applied to each complete fence, independent of its old offset.
            if var last = groups.last,
               last.style === style || (last.style.blockOriginID == -1 && style.blockOriginID == -1),
               last.rect.maxY + 14 >= blockRect.minY {
                last.rect = last.rect.union(blockRect)
                groups[groups.count - 1] = last
            } else {
                groups.append((blockRect, style))
            }
        }

        let margin = MarkdownBlockMetrics.columnMargin
        let baseLeft = textContainerInset.left + margin
        let baseRight = textContainerInset.left + textContainer.size.width - margin
        guard baseRight > baseLeft else { return }

        for group in groups where group.rect.height >= 8 {
            // A blockquote- / callout-nested code block insets its panel past the
            // quote bar on the left and mirrors that inset on the right, matching
            // the macOS editor, so the panel stays symmetric inside the quote body.
            let left = baseLeft + group.style.leadingInset
            let right = baseRight - group.style.leadingInset
            let panel = CGRect(
                x: left,
                y: group.rect.minY - 6,
                width: max(0, right - left),
                height: group.rect.height + 12
            )
            let path = UIBezierPath(roundedRect: panel, cornerRadius: CornerRadius.panel)
            group.style.fill.setFill()
            path.fill()
            group.style.border.setStroke()
            path.lineWidth = 1
            path.stroke()
            drawCodeLanguageLabel(group.style.language, color: group.style.labelColor, in: panel)
        }
    }

    /// Draws the fenced block's language as a small chrome label at the panel's
    /// bottom-right edge (e.g. "SWIFT"), matching the macOS editor. Shares the
    /// placement math with macOS via `MarkdownCodeLanguageLabelLayout`, so a
    /// label too wide for a narrow panel is dropped rather than overrunning code.
    private func drawCodeLanguageLabel(_ language: String?, color: UIColor, in panel: CGRect) {
        guard let label = MarkdownCodeLanguageLabelLayout.labelText(for: language),
              let frame = MarkdownCodeLanguageLabelLayout.frame(for: language, in: panel, bodyFontSize: bodyFontSize)
        else { return }
        (label as NSString).draw(
            at: frame.origin,
            withAttributes: MarkdownCodeLanguageLabelLayout.attributes(color: color, bodyFontSize: bodyFontSize)
        )
    }

    // MARK: - Alert callouts

    /// Paints the tinted rounded background + accent left bar behind each
    /// alert callout (`> [!NOTE]` … `> [!CAUTION]`), mirroring the Mac
    /// editor. The renderer supplies only the icon and the colored `[!KIND]`
    /// title as text attributes; without this pass the callout has no card or bar
    /// on iOS. The band spans the column from the first line's top to the LAST
    /// line's text bottom — the used rect, so trailing paragraph spacing is
    /// excluded and consecutive callouts read as separate cards.
    func drawAlertBackgrounds(in rect: CGRect) {
        guard let layoutManager = optionalLayoutManager else { return }
        let length = (textStorage.string as NSString).length
        guard length > 0 else { return }
        let left = textContainerInset.left + MarkdownBlockMetrics.columnMargin
        let right = textContainerInset.left + textContainer.size.width - MarkdownBlockMetrics.columnMargin
        guard right > left else { return }
        for block in overlayBlocks(in: rect) {
            guard case .alert(let kind) = block.kind else { continue }
            let charRange = block.sourceRange
            guard charRange.length > 0, NSMaxRange(charRange) <= length else { continue }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }
            let topFragment = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let lastGlyph = max(glyphRange.location, NSMaxRange(glyphRange) - 1)
            let bottomUsed = layoutManager.lineFragmentUsedRect(forGlyphAt: lastGlyph, effectiveRange: nil)
            let top = topFragment.minY + textContainerInset.top
            let bottom = bottomUsed.maxY + textContainerInset.top
            guard bottom > top else { continue }
            let band = CGRect(x: left, y: top, width: right - left, height: bottom - top).insetBy(dx: 0, dy: -4)
            guard band.intersects(rect) else { continue }
            let accent = MarkdownAttributeRenderer.alertAccent(for: kind, prefersDark: alertPrefersDark)
            accent.withAlphaComponent(0.10).setFill()
            UIBezierPath(roundedRect: band, cornerRadius: CornerRadius.control).fill()
            accent.setFill()
            let barX = MarkdownBlockMetrics.leadingX(
                offset: 0, width: 4, left: band.minX, right: band.maxX,
                startsAtRight: textStorage.lineStartsAtRight(at: charRange.location)
            )
            UIBezierPath(
                roundedRect: CGRect(x: barX, y: band.minY, width: 4, height: band.height),
                cornerRadius: CornerRadius.bar
            ).fill()
        }
    }

    /// Paints the tinted card + accent bar for an alert nested inside a blockquote
    /// (`> > [!WARNING]`). The alert parser matches a single `>` level, so a nested
    /// alert is a run of depth >= 2 `.quote` blocks rather than an `.alert` block;
    /// detect that run and paint the callout band over it, indented past the outer
    /// quote rail. Mirrors the Mac editor; drawn after the quote bars so the accent
    /// bar sits over the inner rail.
    func drawNestedAlertBackgrounds(in rect: CGRect) {
        guard let layoutManager = optionalLayoutManager else { return }
        let source = textStorage.string as NSString
        let length = source.length
        guard length > 0 else { return }
        let columnRight = textContainerInset.left + textContainer.size.width - MarkdownBlockMetrics.columnMargin
        var i = 0
        while i < renderedBlocks.count {
            let block = renderedBlocks[i]
            guard block.kind == .quote,
                  NSMaxRange(block.sourceRange) <= length,
                  let kind = nestedAlertKind(atLineStart: block.sourceRange.location, source: source)
            else { i += 1; continue }
            var runEnd = i
            while runEnd + 1 < renderedBlocks.count {
                let next = renderedBlocks[runEnd + 1]
                guard next.kind == .quote,
                      NSMaxRange(next.sourceRange) <= length,
                      MarkdownBlockquote.markerRun(atLineStart: next.sourceRange.location, in: source).depth >= 2
                else { break }
                runEnd += 1
            }
            drawNestedAlertBand(
                headerBlock: block,
                lastBlock: renderedBlocks[runEnd],
                kind: kind,
                source: source,
                layoutManager: layoutManager,
                columnRight: columnRight,
                rect: rect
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
        source ns: NSString,
        layoutManager: NSLayoutManager,
        columnRight: CGFloat,
        rect: CGRect
    ) {
        let depth = MarkdownBlockquote.markerRun(atLineStart: headerBlock.sourceRange.location, in: ns).depth
        let topGlyph = layoutManager.glyphIndexForCharacter(at: headerBlock.sourceRange.location)
        let topFragment = layoutManager.lineFragmentRect(forGlyphAt: topGlyph, effectiveRange: nil)
        let lastChar = max(lastBlock.sourceRange.location, NSMaxRange(lastBlock.sourceRange) - 1)
        let bottomGlyph = layoutManager.glyphIndexForCharacter(at: lastChar)
        let bottomUsed = layoutManager.lineFragmentUsedRect(forGlyphAt: bottomGlyph, effectiveRange: nil)
        let top = topFragment.minY + textContainerInset.top
        let bottom = bottomUsed.maxY + textContainerInset.top
        guard bottom > top else { return }
        let indent = 6 + CGFloat(max(0, depth - 1)) * quoteIndentStep
        let startsAtRight = textStorage.lineStartsAtRight(at: headerBlock.sourceRange.location)
        func x(_ width: CGFloat) -> CGFloat {
            MarkdownBlockMetrics.leadingX(
                offset: indent, width: width, left: textContainerInset.left, right: columnRight,
                startsAtRight: startsAtRight
            )
        }
        let width = columnRight - textContainerInset.left - indent
        let band = CGRect(x: x(width), y: top, width: width, height: bottom - top).insetBy(dx: 0, dy: -4)
        guard band.width > 0, band.intersects(rect) else { return }
        let accent = MarkdownAttributeRenderer.alertAccent(for: kind, prefersDark: alertPrefersDark)
        accent.withAlphaComponent(0.10).setFill()
        UIBezierPath(roundedRect: band, cornerRadius: CornerRadius.control).fill()
        accent.setFill()
        UIBezierPath(
            roundedRect: CGRect(x: x(4), y: band.minY, width: 4, height: band.height),
            cornerRadius: CornerRadius.bar
        )
        .fill()
    }

    // MARK: - Inline images (inline math, emoji, alert icons)

    /// Positions a CALayer per linked-image preview (`![alt](url)` spans resolved
    /// to a local or cached image) over the box its carrier reserves via a tall
    /// clear font. The previews are composited as layers rather than painted in
    /// `draw(_:)` (see `imagePreviewLayers`) so the carrier line's narrow
    /// incremental-redraw region cannot clip the image to a sliver.
    func drawImagePreviews(in rect: CGRect) {
        let length = (textStorage.string as NSString).length
        var index = 0
        if length > 0 {
            textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: NSRange(
                location: 0,
                length: length
            )) { value, carrierRange, _ in
                guard let preview = value as? MarkdownImagePreview else { return }
                // Anchor to the carrier's LINE FRAGMENT, not its glyph bounding
                // box: the carrier's clear font is sized to the image height and
                // its typographic bounds balloon past the line (the same failure
                // the block-glyph and code-panel passes work around). Center the
                // image within the image-height-tall fragment, as macOS does.
                let glyphRange = layoutManager.glyphRange(forCharacterRange: carrierRange, actualCharacterRange: nil)
                guard glyphRange.length > 0 else { return }
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
                let glyphLocation = layoutManager.location(forGlyphAt: glyphRange.location)
                let size = preview.bounds.size
                let x = lineRect.minX + glyphLocation.x + textContainerInset.left + preview.bounds.origin.x
                let y = lineRect.minY + textContainerInset.top + max(0, (lineRect.height - size.height) / 2)
                positionImagePreviewLayer(
                    at: index,
                    image: preview.image,
                    frame: CGRect(x: x, y: y, width: size.width, height: size.height)
                )
                index += 1
            }
        }
        // Drop layers left over from a previous render with more previews.
        while imagePreviewLayers.count > index {
            imagePreviewLayers.removeLast().removeFromSuperlayer()
        }
    }

    /// Reuses (or creates) the preview layer at `slot`, seating it at `frame`
    /// with `image` as its contents. Implicit animations are disabled so the
    /// layer tracks scrolling and re-layout without lagging or fading.
    private func positionImagePreviewLayer(at slot: Int, image: UIImage, frame: CGRect) {
        let layer: CALayer
        if slot < imagePreviewLayers.count {
            layer = imagePreviewLayers[slot]
        } else {
            layer = CALayer()
            layer.contentsGravity = .resize
            self.layer.addSublayer(layer)
            imagePreviewLayers.append(layer)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image.cgImage
        // Back the layer at the display scale (not the image's own scale) so a
        // high-resolution source downsamples crisply, matching the screen-scale
        // context the former `UIImage.draw(in:)` rendered into.
        layer.contentsScale = contentScaleFactor > 0 ? contentScaleFactor : (window?.screen.scale ?? 2)
        layer.frame = frame
        CATransaction.commit()
    }

    func drawInlineImageGlyphs(in rect: CGRect) {
        enumerateOverlay(.hiMarkdownInlineImageGlyph, in: rect) { value, carrierRange in
            guard let glyph = value as? MarkdownInlineImageGlyph,
                  let frame = inlineImageFrame(for: glyph, at: carrierRange.location) else { return }
            glyph.draw(in: frame)
        }
    }

    /// Where an inline image is drawn, in view coordinates. The part of the image
    /// below its own baseline hangs below the baseline of the surrounding text.
    func inlineImageFrame(for glyph: MarkdownInlineImageGlyph, at characterIndex: Int) -> CGRect? {
        guard let layoutManager = optionalLayoutManager,
              let line = lineFragmentRect(forCharacterAt: characterIndex),
              let x = layoutManager.leadingX(ofDrawing: glyph.drawSize.width, forCharacterAt: characterIndex)
        else { return nil }
        let origin = layoutManager.location(forGlyphAt: layoutManager.glyphIndexForCharacter(at: characterIndex))
        let size = glyph.drawSize
        return CGRect(
            x: textContainerInset.left + x,
            y: line.minY + origin.y - size.height - glyph.baselineOffset,
            width: size.width,
            height: size.height
        )
    }
}

extension MarkdownTextView {
    /// The character index of the checkbox glyph whose drawn box contains
    /// `point` (view coordinates), or nil. Hit-tests the same rect the draw
    /// pass uses — the marker characters themselves render near-zero-width,
    /// so a character-index hit test cannot find them. A small touch slop
    /// keeps the 44pt-ish target finger-friendly.
    func checkboxGlyphIndex(at point: CGPoint) -> Int? {
        let length = (textStorage.string as NSString).length
        guard length > 0 else { return nil }
        // The finger slop can overlap adjacent task lines' boxes; pick the
        // NEAREST box center rather than the first within range, so a tap on
        // a checkbox's upper edge never toggles the line above.
        var best: (index: Int, distance: CGFloat)?
        textStorage.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: NSRange(
            location: 0,
            length: length
        )) { value, markerRange, _ in
            guard value is MarkdownCheckboxGlyph, var box = glyphRect(forCharacterRange: markerRange),
                  let span = optionalLayoutManager?.reservedSpan(forCharacterAt: markerRange.location) else { return }
            box.origin.x = textContainerInset.left + span.minX
            box.size.width = span.width
            guard box.insetBy(dx: -10, dy: -8).contains(point) else { return }
            let center = CGPoint(x: box.midX, y: box.midY)
            let distance = hypot(center.x - point.x, center.y - point.y)
            if distance < (best?.distance ?? .infinity) {
                best = (markerRange.location, distance)
            }
        }
        return best?.index
    }
}

private extension CGRect {
    /// True only when every component is finite. The TextKit layout manager can
    /// hand back a rect with NaN/inf components while layout is mid-update;
    /// drawing one passes NaN to CoreGraphics, which drops the draw and logs a
    /// warning. Overlay drawing skips such rects until layout settles.
    var hasFiniteComponents: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
    }
}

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
    func overlayCharacterRange(in rect: CGRect) -> NSRange {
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
                in: item.rect, withAttributes: item.row.titleAttributes(color: palette.color(.accent))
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

    // MARK: - Inline-code pills

    /// Paints a rounded pill behind each inline-code span, one per line fragment
    /// so a wrapped span stays hugging on both lines.
    func drawInlineCodeBackgrounds(in rect: CGRect) {
        guard let layoutManager = optionalLayoutManager else { return }
        let fill = palette.inlineCodeFill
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

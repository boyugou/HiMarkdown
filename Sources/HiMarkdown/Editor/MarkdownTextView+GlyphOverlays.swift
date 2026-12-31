import AppKit

/// Draws small manually-rendered glyphs (bullets, checkboxes, inline-code
/// backgrounds) that replace concealed source markup. See
/// `MarkdownGlyphOverlay` for why these are painted by hand rather than via
/// `NSTextAttachment`.
extension MarkdownTextView {
    /// Bounding rect (view coordinates) of the glyphs covering `range`, or nil
    /// if the range is out of bounds or unlaid.
    func glyphRect(forCharacterRange range: NSRange) -> NSRect? {
        guard let layoutManager, let textContainer,
              let glyphRange = renderableGlyphRange(forCharacterRange: range) else { return nil }
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let origin = textContainerOrigin
        rect.origin.x += origin.x
        rect.origin.y += origin.y
        return rect
    }

    /// The character range visible in `dirtyRect`, used to bound enumeration so
    /// drawing scales with the viewport, not the document. `NSRect.infinite`
    /// yields the whole document (used by tests that want every panel).
    /// The character range laid out within `dirtyRect`. Every overlay drawer in
    /// `draw(_:)` asks for this with the same `dirtyRect`, so during a draw pass
    /// the result is memoized (`drawPassVisibleRanges`) to collapse repeated
    /// TextKit bounding-rect queries into one. Some drawers intentionally ask
    /// for an expanded scan rect while others use the dirty rect, so the cache
    /// keeps one entry per rect within the same pass. It is consulted only while
    /// a draw pass is active, so a non-draw caller (e.g. cursor affordance) after
    /// a layout change always recomputes rather than seeing a stale range.
    func visibleCharacterRange(for dirtyRect: NSRect) -> NSRange? {
        if drawPassActive, let cached = drawPassVisibleRanges.first(where: { $0.rect == dirtyRect }) {
            return cached.range
        }
        let result = computeVisibleCharacterRange(for: dirtyRect)
        if drawPassActive { drawPassVisibleRanges.append((dirtyRect, result)) }
        return result
    }

    private func computeVisibleCharacterRange(for dirtyRect: NSRect) -> NSRange? {
        guard let textStorage, let layoutManager, let textContainer, textStorage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let containerRect = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        guard glyphRange.location != NSNotFound, glyphRange.length > 0 else { return nil }
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard charRange.location != NSNotFound, charRange.length > 0 else { return nil }
        let clampedLocation = min(charRange.location, textStorage.length)
        let clampedLength = min(charRange.length, textStorage.length - clampedLocation)
        guard clampedLength > 0 else { return nil }
        return NSRange(location: clampedLocation, length: clampedLength)
    }

    /// Focus mode fades text. This draws something that stands in place of text as faintly as that.
    func withStrength(ofTextAt location: Int, draw: () -> Void) {
        guard let textStorage, location < textStorage.length,
              textStorage.attribute(.hiMarkdownFaded, at: location, effectiveRange: nil) != nil,
              let context = NSGraphicsContext.current?.cgContext else { return draw() }
        context.saveGState()
        context.setAlpha(1 - MarkdownAttributeRenderer.focusFade)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        context.endTransparencyLayer()
        context.restoreGState()
    }

    func drawBulletGlyphs(in dirtyRect: NSRect) {
        guard let textStorage, let layoutManager, let range = visibleCharacterRange(for: dirtyRect) else { return }
        textStorage.enumerateAttribute(.hiMarkdownBulletGlyph, in: range) { value, markerRange, _ in
            guard let glyph = value as? MarkdownBulletGlyph,
                  let rect = glyphRect(forCharacterRange: markerRange),
                  let glyphRange = renderableGlyphRange(forCharacterRange: markerRange) else { return }
            // Center the bullet on the text's x-height, not the line-fragment
            // midline (which sits high when line spacing is added). Baseline =
            // line top + glyph location.y; x-height center = baseline - xHeight/2.
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let baselineY = self.textContainerOrigin.y + lineRect.minY + layoutManager
                .location(forGlyphAt: glyphRange.location).y
            let font = (textStorage.attribute(.font, at: markerRange.location, effectiveRange: nil) as? NSFont)
                ?? NSFont.systemFont(ofSize: 16)
            let centerY = baselineY - font.xHeight / 2
            self.withStrength(ofTextAt: markerRange.location) {
                self.drawBullet(glyph, at: markerRange.location, centerY: centerY, lineHeight: rect.height)
            }
        }
    }

    /// Draws the list bullet as a vector shape (filled circle / hollow circle
    /// / filled square by depth) rather than a font glyph — a glyph like `•`
    /// only fills a small fraction of its em, reading as a tiny dot. A drawn
    /// shape gives a substantial, clearly legible marker at a controlled size.
    private func drawBullet(_ glyph: MarkdownBulletGlyph, at location: Int, centerY: CGFloat, lineHeight: CGFloat) {
        // Cap scales with the body size so the dot stays proportional when the
        // user zooms up (a fixed 7pt cap left a tiny bullet lost in the wide
        // reserved box at large body sizes).
        let bodyFontSize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 15)
        let diameter = min(lineHeight * 0.30, max(7.0, bodyFontSize * 0.45))
        // The bullet takes the start of its reserved box (the renderer kerns the
        // marker to box width = diameter + gap), so the body text clears it.
        guard let x = layoutManager?.leadingX(ofDrawing: diameter + 2, forCharacterAt: location) else { return }
        let cx = textContainerOrigin.x + x + diameter / 2 + 1
        let cy = centerY
        let box = NSRect(x: cx - diameter / 2, y: cy - diameter / 2, width: diameter, height: diameter)
        glyph.color.setFill()
        glyph.color.setStroke()
        switch glyph.depth {
        case 0:
            NSBezierPath(ovalIn: box).fill()
        case 1:
            let ring = NSBezierPath(ovalIn: box.insetBy(dx: 0.6, dy: 0.6))
            ring.lineWidth = 1.4
            ring.stroke()
        default:
            let side = diameter * 0.92
            NSBezierPath(rect: NSRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)).fill()
        }
    }

    /// Marks custom-rendered glyph overlays that intersect `characterRange` for
    /// redraw after a partial attribute-only render. TextKit invalidates the
    /// edited text runs, but the block images are painted manually after
    /// `super.draw`; without this, a selection-only render can leave the prior
    /// raw math/source pixels visible until the next scroll or resize.
    @discardableResult
    func invalidateRenderedGlyphOverlays(
        intersectingCharacterRange characterRange: NSRange,
        activeMathPreviewCandidateRanges: [NSRange]? = nil
    ) -> Bool {
        guard let textStorage, textStorage.length > 0 else { return false }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let clamped = NSIntersectionRange(characterRange, fullRange)
        guard clamped.length > 0 else { return false }

        if let invalidationRect = partialRenderInvalidationRect(
            forCharacterRange: clamped,
            activeMathPreviewCandidateRanges: activeMathPreviewCandidateRanges
        ) {
            setNeedsDisplay(invalidationRect)
        }

        var overlayInvalidation = OverlayInvalidation()
        overlayInvalidation.merge(invalidateOverlayRects(
            attribute: .hiMarkdownBlockImageGlyph,
            in: clamped,
            textStorage: textStorage
        ))
        overlayInvalidation.merge(invalidateOverlayRects(
            attribute: .hiMarkdownMathPreview,
            in: clamped,
            textStorage: textStorage
        ))
        overlayInvalidation.merge(invalidateOverlayRects(
            attribute: .hiMarkdownMathFenceGlyph,
            in: clamped,
            textStorage: textStorage
        ))

        // The padded glyph bounds above include inline fills. Enumerating
        // each fill's line fragments while TextKit is filling a layout hole
        // can reenter insertion-point layout and stall a distant edit.
        // Block decorations can span paragraphs outside that rectangle.
        invalidateBlockListOverlays(intersectingCharacterRange: clamped)

        if overlayInvalidation.needsFullViewFallback {
            needsDisplay = true
        }
        return overlayInvalidation.foundOverlay
    }

    func partialRenderInvalidationRect(
        forCharacterRange characterRange: NSRange,
        activeMathPreviewCandidateRanges: [NSRange]? = nil
    ) -> NSRect? {
        guard let layoutManager, let textContainer,
              let glyphRange = renderableGlyphRange(forCharacterRange: characterRange) else {
            return nil
        }
        var changedRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        changedRect.origin.x += textContainerOrigin.x
        changedRect.origin.y += textContainerOrigin.y

        var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        lineRect.origin.x = textContainerOrigin.x
        lineRect.origin.y += textContainerOrigin.y
        lineRect.size.width = textContainer.size.width
        var invalidation = changedRect.union(lineRect)
        if let previewRect = activeMathPreviewInvalidationRect(
            forCharacterRange: characterRange,
            candidatePreviewRanges: activeMathPreviewCandidateRanges
        ) {
            invalidation = invalidation.union(previewRect)
        }
        return invalidation.insetBy(dx: -8, dy: -8)
    }

    private func invalidateOverlayRects(
        attribute: NSAttributedString.Key,
        in range: NSRange,
        textStorage: NSTextStorage
    ) -> OverlayInvalidation {
        var result = OverlayInvalidation()
        textStorage.enumerateAttribute(attribute, in: range) { value, carrierRange, _ in
            guard value != nil else { return }
            result.foundOverlay = true
            guard let rect = glyphRect(forCharacterRange: carrierRange) else {
                result.needsFullViewFallback = true
                return
            }
            setNeedsDisplay(rect.insetBy(dx: -24, dy: -24))
        }
        return result
    }
}

private struct OverlayInvalidation {
    var foundOverlay = false
    var needsFullViewFallback = false

    mutating func merge(_ other: OverlayInvalidation) {
        foundOverlay = foundOverlay || other.foundOverlay
        needsFullViewFallback = needsFullViewFallback || other.needsFullViewFallback
    }
}

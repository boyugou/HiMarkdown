import AppKit

extension MarkdownTextView {
    func drawBlockImageGlyphs(in dirtyRect: NSRect) {
        guard let textStorage, let textContainer, let range = visibleCharacterRange(for: dirtyRect) else { return }
        textStorage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: range) { value, carrierRange, _ in
            guard let glyph = value as? MarkdownBlockImageGlyph,
                  let drawRect = blockImageGlyphDrawRect(glyph: glyph, carrierRange: carrierRange) else { return }
            withStrength(ofTextAt: carrierRange.location) {
                glyph.draw(in: drawRect, clippedTo: dirtyRect)
                glyph.drawEquationNumber(
                    rightEdge: textContainerOrigin.x + textContainer.size.width - MarkdownBlockMetrics.columnMargin,
                    beside: drawRect
                )
            }
        }
    }

    func blockImageGlyphCarrierRange(containing point: NSPoint) -> NSRange? {
        blockImageGlyphDrawRects(in: NSRect(x: point.x, y: point.y, width: 1, height: 1))
            .first { $0.rect.contains(point) }?
            .carrierRange
    }

    func blockImageGlyphDrawRects(in dirtyRect: NSRect = .infinite) -> [(carrierRange: NSRange, rect: NSRect)] {
        guard let textStorage, textStorage.length > 0 else { return [] }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let scanRange = dirtyRect.isInfinite
            ? fullRange
            : visibleCharacterRange(for: dirtyRect).map {
                NSIntersectionRange($0, fullRange)
            }
        guard let scanRange else { return [] }

        var rects: [(carrierRange: NSRange, rect: NSRect)] = []
        textStorage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: scanRange) { value, carrierRange, _ in
            guard let glyph = value as? MarkdownBlockImageGlyph,
                  let rect = blockImageGlyphDrawRect(glyph: glyph, carrierRange: carrierRange) else { return }
            rects.append((carrierRange, rect))
        }
        return rects
    }

    func blockImageGlyphDrawRect(forCarrierAt carrierLocation: Int) -> (carrierRange: NSRange, rect: NSRect)? {
        guard let textStorage, carrierLocation >= 0, carrierLocation < textStorage.length else { return nil }
        var effectiveRange = NSRange(location: 0, length: 0)
        guard let glyph = textStorage.attribute(
                  .hiMarkdownBlockImageGlyph,
                  at: carrierLocation,
                  effectiveRange: &effectiveRange
              ) as? MarkdownBlockImageGlyph,
              effectiveRange.location == carrierLocation,
              let rect = blockImageGlyphDrawRect(glyph: glyph, carrierRange: effectiveRange) else {
            return nil
        }
        return (effectiveRange, rect)
    }

    private func blockImageGlyphDrawRect(glyph: MarkdownBlockImageGlyph, carrierRange: NSRange) -> NSRect? {
        guard let layoutManager, let textContainer,
              let glyphRange = renderableGlyphRange(forCharacterRange: NSRange(
                  location: carrierRange.location,
                  length: 1
              )) else { return nil }
        let style = textStorage?.attribute(
            .paragraphStyle, at: carrierRange.location, effectiveRange: nil
        ) as? NSParagraphStyle
        // Anchor to the height reserved in the line, not to the bounds of the
        // hidden carrier glyph, so tables after headings stay below the divider.
        let carrierRect = MarkdownBlockMetrics.reservedBand(
            in: layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil), style: style
        ).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        // Honor the carrier paragraph's head indent so a block image nested in a
        // blockquote (a quoted table) sits inside the quote — indented past the
        // bar — instead of drawing from the column edge and covering the rail.
        let headIndent = style?.firstLineHeadIndent ?? 0
        let startsAtRight = style?.baseWritingDirection == .rightToLeft
        let leftEdge = textContainerOrigin.x + MarkdownBlockMetrics.columnMargin + (startsAtRight ? 0 : headIndent)
        let rightEdge = textContainerOrigin.x + textContainer.size.width - MarkdownBlockMetrics.columnMargin
            - (startsAtRight ? headIndent : 0)
        // Clamp to the CURRENT text column at draw time, not the render-time
        // width baked into `drawSize`. The renderer sizes the image to the column
        // it last rendered for, but the live container can be narrower (a resize
        // the carrier's render did not rebuild for, or a render-width/inset
        // desync), and an unclamped draw would spill past the right edge and clip
        // the trailing columns. Scale uniformly so the image only ever shrinks to
        // fit; a fitting image (the common case) is untouched.
        let available = max(1, rightEdge - leftEdge)
        let fitScale = min(1, available / max(1, glyph.drawSize.width))
        let drawWidth = glyph.drawSize.width * fitScale
        let drawHeight = glyph.drawSize.height * fitScale
        let x = glyph.originX(width: drawWidth, left: leftEdge, right: rightEdge, startsAtRight: startsAtRight)
        let y = carrierRect.minY + (carrierRect.height - drawHeight) / 2
        return NSRect(x: x, y: y, width: drawWidth, height: drawHeight)
    }
}

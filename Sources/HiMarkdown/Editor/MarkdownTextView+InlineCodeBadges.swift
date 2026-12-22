import AppKit

extension MarkdownTextView {
    /// Paints a rounded, padded badge behind each inline-code span.
    ///
    /// TextKit's enclosing rects include line-height slack, which makes inline
    /// code look top-heavy and turns wrapped spans into thick slabs. Compute
    /// each wrapped segment from its glyph bounds plus the line's baseline and
    /// font metrics instead, so the badge hugs the text while preserving source
    /// fidelity.
    func drawInlineCodeBackgrounds(in dirtyRect: NSRect) {
        guard let textStorage, let textContainer,
              let range = visibleCharacterRange(for: dirtyRect) else { return }
        for badge in NSAttributedString.Key.hiMarkdownBadges {
            textStorage.enumerateAttribute(badge, in: range) { value, codeRange, _ in
                let visibleCodeRange = NSIntersectionRange(codeRange, range)
                guard value != nil,
                      visibleCodeRange.length > 0,
                      let glyphRange = renderableGlyphRange(forCharacterRange: visibleCodeRange) else { return }
                let badges = inlineCodeBadgeRects(forGlyphRange: glyphRange, textContainer: textContainer)
                for (index, badge) in badges.enumerated() {
                    guard badge.intersects(dirtyRect) else { continue }
                    NSColor.inlineCodeBadge.setFill()
                    MarkdownInlineCodeBadgeLayout.badgePath(
                        for: badge,
                        cornerStyle: MarkdownInlineCodeBadgeLayout.cornerStyle(
                            fragmentIndex: index,
                            fragmentCount: badges.count
                        )
                    ).fill()
                }
            }
        }
    }

    /// Marks every inline-code pill intersecting `characterRange` for redraw,
    /// covering each badge's full bounds. A partial restyle (e.g. a bold toggle
    /// over a code span) invalidates only the edited glyph line, but the pill
    /// extends above and below that line by the font's ascender/descender plus
    /// vertical padding, so without this the pill repaints only where it
    /// overlaps the line rect — leaving a partially-painted sliver until a later
    /// full redraw.
    @discardableResult
    func invalidateInlineCodeBadges(intersectingCharacterRange characterRange: NSRange) -> Bool {
        guard let textStorage, let textContainer, textStorage.length > 0 else { return false }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let clamped = NSIntersectionRange(characterRange, fullRange)
        guard clamped.length > 0 else { return false }

        var found = false
        for badge in NSAttributedString.Key.hiMarkdownBadges {
            textStorage.enumerateAttribute(badge, in: clamped) { value, codeRange, _ in
                let invalidatedCodeRange = NSIntersectionRange(codeRange, clamped)
                guard value != nil,
                      invalidatedCodeRange.length > 0,
                      let glyphRange = renderableGlyphRange(forCharacterRange: invalidatedCodeRange) else { return }
                found = true
                for badge in inlineCodeBadgeRects(forGlyphRange: glyphRange, textContainer: textContainer) {
                    setNeedsDisplay(badge.insetBy(dx: -2, dy: -2))
                }
            }
        }
        return found
    }

    private func inlineCodeBadgeRects(
        forGlyphRange glyphRange: NSRange,
        textContainer: NSTextContainer
    ) -> [NSRect] {
        guard let layoutManager, let textStorage else { return [] }
        var badges: [NSRect] = []
        let origin = textContainerOrigin
        var location = glyphRange.location
        let end = NSMaxRange(glyphRange)

        while location < end {
            var lineGlyphRange = NSRange(location: 0, length: 0)
            let lineRect = layoutManager.lineFragmentRect(
                forGlyphAt: location,
                effectiveRange: &lineGlyphRange
            )
            let segment = NSIntersectionRange(glyphRange, lineGlyphRange)
            guard segment.length > 0 else {
                location = max(location + 1, NSMaxRange(lineGlyphRange))
                continue
            }

            // A concealed table row (and any fully-collapsed run) reserves a
            // line fragment of ~0.01pt clear text. The inline-code attribute may
            // still ride along on that row's source, so skip negligible-height
            // lines to avoid painting a stray pill in the gap below the grid.
            guard lineRect.height > 1 else {
                location = max(location + 1, NSMaxRange(segment))
                continue
            }

            let glyphRect = layoutManager.boundingRect(forGlyphRange: segment, in: textContainer)
            let characterRange = layoutManager.characterRange(forGlyphRange: segment, actualGlyphRange: nil)
            let fontLocation = min(characterRange.location, max(0, textStorage.length - 1))
            let font = (textStorage.attribute(.font, at: fontLocation, effectiveRange: nil) as? NSFont)
                ?? NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            let baselineY = origin.y + lineRect.minY + layoutManager.location(forGlyphAt: segment.location).y
            badges.append(MarkdownInlineCodeBadgeLayout.badgeRect(
                forGlyphRect: glyphRect,
                baselineY: baselineY,
                font: font,
                textContainerOrigin: origin
            ))

            location = max(location + 1, NSMaxRange(segment))
        }
        return badges
    }
}

extension NSColor {
    /// The background of inline code, also in exports.
    static let inlineCodeBadge = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 99 / 255, green: 110 / 255, blue: 123 / 255, alpha: 0.38)
            : NSColor(srgbRed: 175 / 255, green: 184 / 255, blue: 193 / 255, alpha: 0.24)
    }
}

import AppKit
import MarkdownRender

extension MarkdownTextView {
    /// Paints a rendered `[toc]` table of contents — a nested heading list — in the
    /// height reserved on its carrier line by `applyTableOfContents`. Each row is
    /// indented by heading level and drawn in the accent color; a click on a row
    /// scrolls to that heading (see `tableOfContentsHeadingLocation`).
    func drawTableOfContents(in dirtyRect: NSRect) {
        let titleColor = tableOfContentsPalette()?.color(.accent) ?? NSColor.linkColor
        let bodySize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 16)
        for item in tableOfContentsRowDrawItems(in: dirtyRect) {
            // Slightly smaller, lighter for deeper levels so the hierarchy reads.
            // The floor scales with the body size so deep rows shrink with zoom.
            let levelDepth = CGFloat(min(3, max(0, item.entry.level - 1)))
            let size = max(bodySize - 1 - levelDepth, bodySize * 0.65)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: item.entry.level <= 1 ? .semibold : .regular),
                .foregroundColor: titleColor
            ]
            (item.entry.title as NSString).draw(at: item.rect.origin, withAttributes: attributes)
        }
    }

    /// Row rects (view coordinates) for every rendered `[toc]` row whose carrier is
    /// within `dirtyRect` (`.infinite` scans the whole document). Each row's height
    /// is `glyph.rowHeight`; the title draws at the rect's origin and a click
    /// anywhere in the rect resolves to that heading.
    ///
    /// The carrier rect is anchored to the line fragment, NOT the carrier glyph's
    /// bounding box: `applyTableOfContents` reserves the list height with a tall
    /// clear font, whose ink bounds overshoot the clamped line (and the overshoot
    /// scales with the font size), so `boundingRect` would scatter the rows far
    /// outside the reserved region. Mirrors `blockImageGlyphDrawRect`.
    func tableOfContentsRowDrawItems(in dirtyRect: NSRect = .infinite) -> [(rect: NSRect, entry: MarkdownTOCEntry)] {
        guard let textStorage, textStorage.length > 0 else { return [] }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let scanRange = dirtyRect.isInfinite ? fullRange : visibleCharacterRange(for: dirtyRect).map {
            NSIntersectionRange($0, fullRange)
        }
        guard let scanRange, scanRange.length > 0 else { return [] }

        var items: [(rect: NSRect, entry: MarkdownTOCEntry)] = []
        textStorage.enumerateAttribute(.hiMarkdownTableOfContents, in: scanRange) { value, charRange, _ in
            guard let glyph = value as? MarkdownTableOfContentsGlyph,
                  let carrierRect = tableOfContentsCarrierRect(carrierRange: charRange) else { return }
            let pad = max(0, carrierRect.height - glyph.rowHeight * CGFloat(glyph.entries.count)) / 2
            let baseX = carrierRect.minX + 2
            for (index, entry) in glyph.entries.enumerated() {
                let x = baseX + CGFloat(max(0, entry.level - 1)) * glyph.indentPerLevel
                let y = carrierRect.minY + pad + CGFloat(index) * glyph.rowHeight
                items.append((NSRect(x: x, y: y, width: max(0, carrierRect.maxX - x), height: glyph.rowHeight), entry))
            }
        }
        return items
    }

    /// The heading source location for a click at `point` (view coordinates) inside
    /// a rendered table of contents, or `nil` when the click is not on a TOC row.
    func tableOfContentsHeadingLocation(forClickAt point: NSPoint) -> Int? {
        tableOfContentsRowDrawItems()
            .first { $0.rect.contains(point) }?
            .entry.sourceLocation
    }

    /// The reserved carrier-line rect (view coordinates) for a `[toc]` glyph,
    /// anchored to the line fragment so its height equals the reserved list height.
    private func tableOfContentsCarrierRect(carrierRange: NSRange) -> NSRect? {
        guard let layoutManager,
              let glyphRange = renderableGlyphRange(forCharacterRange: NSRange(location: carrierRange.location, length: 1)) else { return nil }
        var rect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        return rect
    }

    private func tableOfContentsPalette() -> ThemePalette? {
        markdownContainer?.renderSettings.palette
    }
}

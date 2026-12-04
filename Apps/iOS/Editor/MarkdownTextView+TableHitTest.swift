import UIKit
import MarkdownCore
import MarkdownRender

extension MarkdownTextView {
    /// The source interval that produced this grid, including the quote markers.
    func quotedTableRange(forCarrierAt carrier: Int) -> NSRange? {
        let full = NSRange(location: 0, length: textStorage.length)
        guard NSLocationInRange(carrier, full) else { return nil }
        var table = NSRange()
        guard textStorage.attribute(.hiMarkdownRenderedTable, at: carrier, longestEffectiveRange: &table, in: full) != nil,
              MarkdownBlockquote.markerRun(atLineStart: table.location, in: textStorage.string as NSString).depth > 0 else {
            return nil
        }
        return table
    }

    /// The frozen table grid glyph whose drawn rect contains `point`, with
    /// that rect in view coordinates — the same math the draw pass uses.
    /// Math/mermaid glyphs (caret-enterable) are excluded; only
    /// caret-skipping blocks (table grids) hit.
    func tableGlyphFrame(at point: CGPoint) -> (carrierLocation: Int, rect: CGRect)? {
        guard let hit = tableGlyph(at: point) else { return nil }
        return (hit.carrierLocation, hit.rect)
    }

    private func tableGlyph(at point: CGPoint) -> (carrierLocation: Int, rect: CGRect, layout: MarkdownTableGridLayout)? {
        let band = CGRect(origin: point, size: CGSize(width: 1, height: 1))
        var hit: (Int, CGRect, MarkdownTableGridLayout)?
        enumerateOverlay(.hiMarkdownBlockImageGlyph, in: band) { value, carrier in
            guard hit == nil, let glyph = value as? MarkdownBlockImageGlyph, glyph.tableCells != nil,
                  let layout = glyph.tableLayout,
                  let rect = blockImageGlyphDrawRect(glyph: glyph, carrierRange: carrier), rect.contains(point) else { return }
            hit = (carrier.location, rect, layout)
        }
        return hit
    }

    func tableCellHit(at point: CGPoint) -> (carrierLocation: Int, row: Int, column: Int)? {
        guard let hit = tableGlyph(at: point), hit.rect.width > 0 else { return nil }
        let scale = hit.rect.width / max(1, hit.layout.totalWidth)
        let nativePoint = CGPoint(
            x: min(max(0, (point.x - hit.rect.minX) / scale), max(0, hit.layout.totalWidth - 1)),
            y: min(max(0, (point.y - hit.rect.minY) / scale), max(0, hit.layout.totalHeight - 1))
        )
        guard let cell = hit.layout.cell(at: nativePoint) else { return nil }
        return (hit.carrierLocation, cell.row, cell.column)
    }

    /// Width of the drawn grid before scaling to the text column, in points.
    func tableGlyphNativeWidth(forCarrierAt carrierLocation: Int) -> CGFloat? {
        guard carrierLocation >= 0, carrierLocation < textStorage.length,
              let glyph = textStorage.attribute(.hiMarkdownBlockImageGlyph, at: carrierLocation, effectiveRange: nil) as? MarkdownBlockImageGlyph else {
            return nil
        }
        return glyph.image.size.width
    }
}

extension MarkdownTextView {
    /// The drawn rect of the table grid whose carrier sits at
    /// `carrierLocation`, in view coordinates — for reopening a cell editor
    /// on a known cell rather than from a touch point.
    func tableGlyphFrame(forCarrierAt carrierLocation: Int) -> CGRect? {
        guard carrierLocation >= 0, carrierLocation < textStorage.length,
              let glyph = textStorage.attribute(.hiMarkdownBlockImageGlyph, at: carrierLocation, effectiveRange: nil) as? MarkdownBlockImageGlyph,
              glyph.tableCells != nil, glyph.tableLayout != nil else {
            return nil
        }
        return blockImageGlyphDrawRect(glyph: glyph, carrierRange: NSRange(location: carrierLocation, length: 0))
    }
}

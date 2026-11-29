import PlatformKit
import MarkdownCore

/// Renders a Markdown table's rows into a single grid `PlatformImage` for in-editor
/// display, mirroring how math/diagram blocks render to an image placed via an
/// attachment. On macOS the image is drawn into a CGContext at the requested scale
/// with a top-left (flipped) coordinate system; on iOS via `UIGraphicsImageRenderer`.
///
/// A table image is a pure function of the table's own rows + alignments, so it
/// never goes stale relative to the rest of the document.
public enum MarkdownTableImageRenderer {
    public struct Style {
        var gridColor: PlatformColor
        var headerFill: PlatformColor
        /// Fill for alternating body rows (zebra striping). Defaults to `.clear`
        /// (no striping) so callers that don't set it render flat rows.
        var zebraFill: PlatformColor = .clear
    }

    /// `rows[0]` is the header when `hasHeader` (the default); otherwise every
    /// row is a data row and no header band is drawn. Each cell is already laid
    /// out as a styled `NSAttributedString` (inline markdown rendered).
    /// `alignments` may be shorter than the column count (missing columns
    /// default to left).
    public static func image(
        rows: [[NSAttributedString]],
        alignments: [MarkdownColumnAlignment],
        style: Style,
        targetWidth: CGFloat = 0,
        scale: CGFloat = PlatformScreen.mainScale,
        hasHeader: Bool = true
    ) -> PlatformImage? {
        raster(rows: rows, alignments: alignments, style: style, targetWidth: targetWidth, scale: scale, hasHeader: hasHeader)?.image
    }

    static func raster(
        rows: [[NSAttributedString]],
        alignments: [MarkdownColumnAlignment],
        style: Style,
        targetWidth: CGFloat = 0,
        scale: CGFloat = PlatformScreen.mainScale,
        hasHeader: Bool = true
    ) -> (image: PlatformImage, layout: MarkdownTableGridLayout)? {
        guard let header = rows.first, !header.isEmpty else { return nil }
        let columnCount = rows.map(\.count).max() ?? header.count
        guard columnCount > 0,
              let layout = MarkdownTableGridLayout.measure(rows: rows, targetWidth: targetWidth) else {
            return nil
        }

        let cellPadX = layout.cellPadX
        let border = layout.border
        let blank = NSAttributedString(string: "")
        let columnWidths = layout.columnWidths
        let rowHeights = layout.rowHeights
        let totalWidth = layout.totalWidth
        let totalHeight = layout.totalHeight

        // Pad short rows to the full column count so the draw loop matches the
        // measured geometry.
        let cellStrings: [[NSAttributedString]] = rows.map { row in
            (0..<columnCount).map { c in c < row.count ? row[c] : blank }
        }

        // Pin the rasterization to the requested backing scale: the grid image's
        // pixel dimensions are the point size times that scale, giving a 1:1 blit
        // on a display of that scale instead of a resample.
        let pixelScale = max(1, scale)

        // Snap stroked grid lines to the device pixel grid: a 1pt line centered
        // on an integer point boundary straddles two device columns and renders
        // as a soft 2px smear. Offsetting by half a device pixel lands the line
        // on a single column. The outer right/bottom edges are inset by the same
        // half-pixel so the final line is not clipped at the image bound.
        let halfPixel = 0.5 / pixelScale
        func snap(_ value: CGFloat) -> CGFloat {
            (value * pixelScale).rounded() / pixelScale + halfPixel
        }

        // The grid is drawn in a top-left, y-down context on both platforms
        // (macOS `lockFocusFlipped(true)`, iOS `UIGraphicsImageRenderer`), so the
        // fill/text/grid geometry below is identical across them.
        let drawContents = {
            // Header row fill. A headerless grid has no header band — its
            // `rows[0]` is already the first data row.
            if hasHeader {
                style.headerFill.setFill()
                PlatformBezierPath(rect: CGRect(x: 0, y: 0, width: totalWidth, height: rowHeights[0])).fill()
            }

            // Zebra striping: tint every other DATA row (the 2nd, 4th, … data
            // row) so wide tables stay easy to scan. `dataIndex` counts data rows
            // from 0; the header row (when present) is `dataIndex -1` and is never
            // tinted. A `.clear` zebraFill is a no-op.
            var stripeY: CGFloat = 0
            for r in 0..<rows.count {
                let dataIndex = hasHeader ? r - 1 : r
                if dataIndex % 2 == 1 {
                    style.zebraFill.setFill()
                    PlatformBezierPath(rect: CGRect(x: 0, y: stripeY, width: totalWidth, height: rowHeights[r])).fill()
                }
                stripeY += rowHeights[r]
            }

            // Cell text. Each cell wraps at word boundaries within its column's
            // content width and is vertically centered in its row, so a column the
            // layout shrank shows multi-line text instead of overflowing or clipping.
            var y: CGFloat = border / 2
            for (r, row) in cellStrings.enumerated() {
                var x: CGFloat = border / 2
                for c in 0..<columnCount {
                    let cellWidth = columnWidths[c]
                    let contentWidth = max(1, cellWidth - cellPadX * 2)
                    let align = c < alignments.count ? alignments[c] : .none
                    let wrapped = MarkdownTableGridLayout.wrappedCell(row[c], alignment: textAlignment(for: align))
                    drawCell(
                        wrapped,
                        in: CGRect(x: x + cellPadX, y: y, width: contentWidth, height: rowHeights[r])
                    )
                    x += cellWidth
                }
                y += rowHeights[r]
            }

            // Grid lines. Each boundary is snapped to a device-pixel center, and the
            // final right/bottom edge is pulled half a pixel inward so its stroke
            // stays within the image rather than being clipped at the bound.
            style.gridColor.setStroke()
            let path = PlatformBezierPath()
            path.lineWidth = border
            let maxX = totalWidth - halfPixel
            let maxY = totalHeight - halfPixel
            // Horizontal lines.
            var ly: CGFloat = 0
            for height in rowHeights + [0] {
                let snapped = min(snap(ly), maxY)
                path.move(to: CGPoint(x: 0, y: snapped))
                path.line(to: CGPoint(x: totalWidth, y: snapped))
                ly += CGFloat(height)
            }
            // Vertical lines.
            var lx: CGFloat = 0
            for width in columnWidths + [0] {
                let snapped = min(snap(lx), maxX)
                path.move(to: CGPoint(x: snapped, y: 0))
                path.line(to: CGPoint(x: snapped, y: totalHeight))
                lx += CGFloat(width)
            }
            path.stroke()
        }

        let size = CGSize(width: totalWidth, height: totalHeight)
        #if canImport(AppKit)
        // Render into a CGContext at the requested `scale` (display backing scale ×
        // canvas magnification), NOT via `NSImage.lockFocus`, which pins drawing to
        // the deepest screen's backing scale and ignores `scale` — so a pinch-zoomed
        // grid could only upscale a stale raster. The CTM flips to a top-left, y-down
        // system and the `NSGraphicsContext` is marked `flipped: true`, so the shared
        // `drawContents` geometry and text render upright, matching the iOS
        // `UIGraphicsImageRenderer` path.
        let pixelWidth = Int((totalWidth * pixelScale).rounded())
        let pixelHeight = Int((totalHeight * pixelScale).rounded())
        guard pixelWidth > 0, pixelHeight > 0,
              let cgContext = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        cgContext.translateBy(x: 0, y: CGFloat(pixelHeight))
        cgContext.scaleBy(x: pixelScale, y: -pixelScale)
        let graphicsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        drawContents()
        NSGraphicsContext.restoreGraphicsState()
        guard let cgImage = cgContext.makeImage() else { return nil }
        let image = NSImage(cgImage: cgImage, size: size)
        #else
        let format = UIGraphicsImageRendererFormat()
        format.scale = pixelScale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in drawContents() }
        #endif
        return (image, layout)
    }

    /// Draws one cell's wrapped attributed string, vertically centered in its
    /// row box, through a TextKit 1 `NSLayoutManager`.
    ///
    /// This deliberately does NOT use `NSAttributedString.draw(with:)`: the
    /// NSStringDrawing path renders text, backgrounds (highlight), and
    /// strikethrough/underline, but silently drops an image-only
    /// `NSTextAttachment` — so an inline-math cell (whose `$…$` is replaced by a
    /// typeset math attachment in `styledTableCell`) came out blank. An
    /// `NSLayoutManager` renders the attachment's image while still drawing every
    /// other styled run, and its `usedRect` gives the centering height the old
    /// `boundingRect` path supplied. The horizontal alignment is carried by the
    /// cell's paragraph style against the container width.
    private static func drawCell(_ attributed: NSAttributedString, in cellRect: CGRect) {
        guard attributed.length > 0 else { return }
        let storage = NSTextStorage(attributedString: attributed)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: cellRect.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        let glyphRange = layoutManager.glyphRange(for: container)
        let used = layoutManager.usedRect(for: container)
        let originY = cellRect.minY + max(0, (cellRect.height - used.height) / 2)
        let origin = CGPoint(x: cellRect.minX, y: originY)
        layoutManager.drawBackground(forGlyphRange: glyphRange, at: origin)
        layoutManager.drawGlyphs(forGlyphRange: glyphRange, at: origin)
    }

    private static func textAlignment(for alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .right: return .right
        case .center: return .center
        case .left, .none: return .left
        }
    }
}

import MarkdownCore
import PlatformKit

/// Rasterizes compact grids for reuse across editor draws. On macOS the image is drawn into a CGContext at the requested scale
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
        raster(
            rows: rows,
            alignments: alignments,
            style: style,
            targetWidth: targetWidth,
            scale: scale,
            hasHeader: hasHeader
        )?.image
    }

    static func raster(
        rows: [[NSAttributedString]],
        alignments: [MarkdownColumnAlignment],
        style: Style,
        targetWidth: CGFloat = 0,
        scale: CGFloat = PlatformScreen.mainScale,
        hasHeader: Bool = true
    ) -> (image: PlatformImage, layout: MarkdownTableGridLayout)? {
        let presentations = rows.map { $0.map { MarkdownTableCellPresentation(text: $0) } }
        guard let drawing = MarkdownTableDrawing(
                  rows: presentations,
                  alignments: alignments,
                  style: style,
                  targetWidth: targetWidth,
                  hasHeader: hasHeader,
                  allowsTallGrid: false
              ),
              let image = image(of: drawing, scale: scale) else { return nil }
        return (image, drawing.layout)
    }

    static func image(of drawing: MarkdownTableDrawing, scale: CGFloat) -> PlatformImage? {
        guard drawing.layout.fitsRaster else { return nil }
        let size = drawing.size
        let pixelScale = scale > 0 ? scale : 1
        #if canImport(AppKit)
        // Render into a CGContext at the requested `scale` (display backing scale ×
        // canvas magnification), NOT via `NSImage.lockFocus`, which pins drawing to
        // the deepest screen's backing scale and ignores `scale` — so a pinch-zoomed
        // grid could only upscale a stale raster. The CTM flips to a top-left, y-down
        // system and the `NSGraphicsContext` is marked `flipped: true`, so the shared
        // drawing geometry and text render upright, matching the iOS
        // `UIGraphicsImageRenderer` path.
        let pixelWidth = Int((size.width * pixelScale).rounded())
        let pixelHeight = Int((size.height * pixelScale).rounded())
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
        drawing.draw(clip: CGRect(origin: .zero, size: size), pixelScale: pixelScale)
        NSGraphicsContext.restoreGraphicsState()
        guard let cgImage = cgContext.makeImage() else { return nil }
        let image = NSImage(cgImage: cgImage, size: size)
        #else
        let format = UIGraphicsImageRendererFormat()
        format.scale = pixelScale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            drawing.draw(clip: CGRect(origin: .zero, size: size), pixelScale: pixelScale)
        }
        #endif
        return image
    }
}

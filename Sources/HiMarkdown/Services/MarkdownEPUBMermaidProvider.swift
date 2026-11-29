import AppKit

/// Renders a Mermaid diagram to PNG bytes for the EPUB exporter, which bundles
/// each diagram as an image file inside the archive (an EPUB reader runs no
/// Mermaid script).
///
/// The diagram is rendered to a self-contained `<svg>` through the shared
/// `MermaidDiagramRenderer` — the same offscreen-WebKit path the macOS HTML/PDF
/// export already drives (`MarkdownExportMermaidPreRenderer`) — at the light
/// theme, since an EPUB carries no live app appearance and the other export
/// paths default to light. The SVG is then rasterized to PNG.
///
/// `MermaidDiagramRenderer`'s point-size-keyed *image* cache can't serve export
/// (an export-time size lookup misses), but its `svg(for:theme:)` cache is size
/// independent, so this reuses it.
@MainActor
enum MarkdownEPUBMermaidProvider {
    /// Renders `diagram` to PNG bytes, or `nil` when Mermaid can't render it
    /// (invalid syntax, JS error, timeout) or the SVG won't rasterize. The
    /// returned closure is what `MarkdownEPUBExporter.epubData`'s
    /// `mermaidImageProvider` expects.
    static func provider() -> (String) async -> Data? {
        { diagram in await pngData(forDiagram: diagram) }
    }

    static func pngData(forDiagram diagram: String) async -> Data? {
        guard let svg = await MermaidDiagramRenderer.shared.svg(for: diagram, theme: .light) else { return nil }
        return pngData(fromSVG: svg)
    }

    /// Rasterizes a self-contained `<svg>` to PNG bytes. `NSImage(data:)` decodes
    /// SVG on macOS; a Mermaid root `<svg>` sizes itself with `max-width` and a
    /// percentage width, which decodes to a zero- or mis-sized image, so the root
    /// width/height are first rewritten to the `viewBox`'s pixel extent, oversampled
    /// so the raster stays crisp when a reader scales it up. Returns `nil` if the
    /// SVG lacks a usable `viewBox` or the decode/encode fails.
    static func pngData(fromSVG svg: String) -> Data? {
        guard let sized = pixelSizedSVG(from: svg) else { return nil }
        guard let image = NSImage(data: Data(sized.svg.utf8)),
              image.size.width > 0, image.size.height > 0 else { return nil }
        // Rasterize the (vector) image into a bitmap at its baked pixel size, then
        // PNG-encode that. `NSImage.tiffRepresentation` would round-trip through
        // TIFF first; drawing into an explicit bitmap rep keeps it to one step and
        // pins the pixel dimensions to the oversampled size.
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(sized.pixelSize.width.rounded()),
            pixelsHigh: Int(sized.pixelSize.height.rounded()),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )
        guard let rep else { return nil }
        rep.size = sized.pixelSize
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: sized.pixelSize))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// Extracts the root `<svg>`'s `viewBox` and returns the SVG with explicit
    /// pixel `width`/`height` (oversampled by `renderScale`) plus the raster pixel
    /// size. Returns `nil` when no usable `viewBox` is present.
    private static func pixelSizedSVG(from svg: String) -> (svg: String, pixelSize: NSSize)? {
        guard let open = svg.range(of: "<svg") else { return nil }
        // The dimension attributes to rewrite live in the opening tag only.
        guard let tagEnd = svg.range(of: ">", range: open.upperBound..<svg.endIndex) else { return nil }
        let openTag = String(svg[open.lowerBound..<tagEnd.upperBound])

        guard let viewBoxStart = openTag.range(of: "viewBox=\"") else { return nil }
        let dimensions = openTag[viewBoxStart.upperBound...]
            .prefix { $0 != "\"" }
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .compactMap { Double($0) }
        guard dimensions.count == 4, dimensions[2] > 0, dimensions[3] > 0 else { return nil }

        let renderScale = 2.0
        let width = dimensions[2] * renderScale
        let height = dimensions[3] * renderScale
        // Rewrite any existing width/height (Mermaid emits a percentage width),
        // then insert explicit pixel dimensions.
        var rewrittenTag = openTag
            .replacingOccurrences(of: "width=\"[^\"]*\"", with: "", options: .regularExpression)
            .replacingOccurrences(of: "height=\"[^\"]*\"", with: "", options: .regularExpression)
        // Drop a max-width style cap that would otherwise clamp the decode size.
        rewrittenTag = rewrittenTag.replacingOccurrences(
            of: "max-width:\\s*[0-9.]+px;?", with: "", options: .regularExpression
        )
        guard let insertionPoint = rewrittenTag.range(of: "<svg") else { return nil }
        rewrittenTag.insert(
            contentsOf: " width=\"\(width)\" height=\"\(height)\"",
            at: insertionPoint.upperBound
        )
        let result = svg.replacingCharacters(in: open.lowerBound..<tagEnd.upperBound, with: rewrittenTag)
        return (result, NSSize(width: width, height: height))
    }
}

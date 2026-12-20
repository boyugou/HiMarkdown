import MarkdownCore
import PlatformKit

/// Turns a MathJax SVG string (from `MathJaxSVGRenderer`) into a tinted
/// `PlatformImage` sized to the surrounding text.
///
/// Two adaptations are needed because `PlatformImage`'s SVG decoder is limited:
///   - MathJax sizes its root `<svg>` in `ex` units the decoder cannot resolve,
///     leaving the image zero-sized. The width/height are rewritten to pixels by
///     resolving each `ex` against the surrounding font's x-height — the same
///     mapping a browser uses — so the math matches the body text size rather
///     than coming out ~15% small (which a plain `viewBox`/1000·pointSize scale
///     produces, since MathJax's em is taller than one ex).
///   - The decoder renders glyph paths black (it ignores `currentColor`), so the
///     rasterized image is tinted to `color` with a `sourceAtop` fill, the
///     standard monochrome-template approach.
///
/// Returns `nil` if the string has no usable `<svg>`/`viewBox` or the decoder
/// cannot parse it, letting callers fall back.
public enum MathJaxSVGImage {
    /// A rendered math image plus the depth of its content below the math
    /// baseline, in points. Inline math uses `baselineDepth` to sit on the
    /// surrounding text baseline; block math ignores it.
    public struct Rendering {
        let image: PlatformImage
        let baselineDepth: CGFloat
    }

    /// Block-math image (centered placement; baseline depth not needed).
    public static func image(fromSVG svg: String, pointSize: CGFloat, color: PlatformColor) -> PlatformImage? {
        rendering(fromSVG: svg, pointSize: pointSize, color: color)?.image
    }

    /// Rasterizes a self-contained `<svg>` string (already pixel-sized) into an
    /// untinted `PlatformImage`. `NSImage(data:)` handles SVG on macOS; iOS has no
    /// SVG decoder, so the app registers a WKWebView-backed rasterizer here. A
    /// nil return (no rasterizer, or the iOS render hasn't completed) makes
    /// MathJax-path math fall back to its source text until the image lands.
    /// Set once at app launch on the main thread and read on the main thread
    /// during rendering, so unsynchronized access is safe.
    nonisolated(unsafe) public static var svgRasterizer: (@MainActor (String) -> PlatformImage?)?

    /// Tinted image plus baseline depth, or `nil` if the SVG has no usable
    /// `<svg>`/`viewBox` or the rasterizer cannot (yet) produce an image.
    public static func rendering(fromSVG svg: String, pointSize: CGFloat, color: PlatformColor) -> Rendering? {
        #if canImport(AppKit)
        // Bake the SVG dimensions larger than the point size so `NSImage`'s SVG
        // decoder rasterizes more source pixels; the image is then displayed at
        // the point size (a downscale), which stays crisp on 2x/3x Retina instead
        // of upscaling a point-sized raster. iOS keeps 1x and lets its WKWebView
        // rasterizer render at the display scale.
        let renderScale: CGFloat = 3
        #else
        let renderScale: CGFloat = 1
        #endif
        guard let sized = pixelSizedSVG(from: svg, pointSize: pointSize, renderScale: renderScale) else { return nil }
        #if canImport(AppKit)
        guard let base = PlatformImage(data: Data(sized.svg.utf8)),
              base.size.width > 0, base.size.height > 0 else { return nil }
        return Rendering(
            image: tinted(base, displaySize: sized.pointSize, with: color),
            baselineDepth: sized.baselineDepth
        )
        #else
        guard Thread.isMainThread else { return nil }
        let base = MainActor.assumeIsolated { svgRasterizer?(sized.svg) }
        guard let base, base.size.width > 0, base.size.height > 0 else { return nil }
        return Rendering(image: base.tintedToTextColor(color), baselineDepth: sized.baselineDepth)
        #endif
    }

    /// Extracts the inner `<svg>…</svg>` and rewrites its `ex`-unit width/height
    /// to pixels by resolving one `ex` against the surrounding font's x-height
    /// (`exPx`), matching how a browser sizes MathJax output. The `viewBox`
    /// (1000 user units per em) is used only for the aspect ratio and the
    /// below-baseline depth: MathJax places the baseline at y=0, so the box spans
    /// from `minY` (negative, above) to `minY + height` (below) and the positive
    /// part below the baseline is the depth, scaled by the same pixels-per-unit
    /// the height resolves to. Falls back to the em scale if the `ex` attributes
    /// are missing. Returns `nil` if the `<svg>` or its `viewBox` is missing.
    private static func pixelSizedSVG(
        from svg: String,
        pointSize: CGFloat,
        renderScale: CGFloat
    ) -> (svg: String, pointSize: CGSize, baselineDepth: CGFloat)? {
        guard let open = svg.range(of: "<svg"),
              let close = svg.range(of: "</svg>") else { return nil }
        let element = String(svg[open.lowerBound..<close.upperBound])

        guard let viewBoxStart = element.range(of: "viewBox=\"") else { return nil }
        let dimensions = element[viewBoxStart.upperBound...]
            .prefix { $0 != "\"" }
            .split(separator: " ")
            .compactMap { Double($0) }
        guard dimensions.count == 4, dimensions[2] > 0, dimensions[3] > 0 else { return nil }

        let unitsPerEm = 1000.0
        let minY = dimensions[1]
        let height = dimensions[3]

        // Resolve the `ex` dimensions against the font x-height when present, so
        // the math is sized like the surrounding text. `ex` heights below the
        // baseline are folded into MathJax's `vertical-align`, not the height, so
        // the viewBox aspect ratio still governs the depth.
        let exPx = Double(PlatformFont.systemFont(ofSize: pointSize).xHeight)
        let widthEx = exValue(of: "width", in: element)
        let heightEx = exValue(of: "height", in: element)
        let widthPx: Double
        let heightPx: Double
        if let widthEx, let heightEx, exPx > 0 {
            widthPx = widthEx * exPx
            heightPx = heightEx * exPx
        } else {
            widthPx = dimensions[2] / unitsPerEm * Double(pointSize)
            heightPx = height / unitsPerEm * Double(pointSize)
        }
        let pixelsPerUnit = heightPx / height
        let depthPx = max(0, (minY + height) * pixelsPerUnit)
        // Bake the rasterized dimensions at `renderScale`× the point size so the
        // SVG decoder produces extra source pixels; callers display the image at
        // the point size, so the downscale stays sharp on Retina.
        let sized = element
            .replacingOccurrences(
                of: "width=\"[0-9.]+ex\"",
                with: "width=\"\(widthPx * Double(renderScale))\"",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: "height=\"[0-9.]+ex\"",
                with: "height=\"\(heightPx * Double(renderScale))\"",
                options: .regularExpression
            )
        return (sized, CGSize(width: widthPx, height: heightPx), CGFloat(depthPx))
    }

    /// Parses the numeric value of an `name="<number>ex"` attribute, or `nil`
    /// when the attribute is absent or not expressed in `ex`.
    private static func exValue(of name: String, in element: String) -> Double? {
        guard let start = element.range(of: "\(name)=\"") else { return nil }
        let rest = element[start.upperBound...].prefix { $0 != "\"" }
        guard rest.hasSuffix("ex") else { return nil }
        return Double(rest.dropLast(2))
    }

    #if canImport(AppKit)
    /// Tints the opaque (glyph) pixels of a monochrome image to `color`.
    ///
    /// Uses a flipped drawing-handler image rather than baking the tint into a
    /// `lockFocus` bitmap: `lockFocus` on an offscreen `NSImage` rasterizes at 1x,
    /// so on a Retina display the math was upscaled from a 1x bitmap and looked
    /// soft. A drawing-handler image re-runs the closure at whatever backing scale
    /// it is drawn into, keeping the underlying (vector) SVG crisp at 2x/3x. The
    /// closure draws into a flipped context to match the native block-math path
    /// (`BlockMathRenderer` draws flipped) and the block-math glyph overlay, which
    /// draw every math image the same way; a non-flipped tint left MathJax-path
    /// math (`\sqrt`, matrices, `align`, `\lim`, …) upside-down.
    private static func tinted(
        _ image: PlatformImage,
        displaySize: CGSize,
        with color: PlatformColor
    ) -> PlatformImage {
        return PlatformImage(size: displaySize, flipped: true) { _ in
            image.draw(in: CGRect(origin: .zero, size: displaySize), from: .zero, operation: .sourceOver, fraction: 1.0)
            color.set()
            CGRect(origin: .zero, size: displaySize).fill(using: .sourceAtop)
            return true
        }
    }
    #endif
}

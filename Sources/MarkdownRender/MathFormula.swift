import MarkdownCore
import PlatformKit

/// A formula laid out for one text size and color. It is drawn from outlines,
/// so it stays sharp at any scale and holds no bitmap.
public struct MathFormula {
    private let drawing: MathJaxSVGDrawing
    private let scale: CGFloat
    /// Resolved when it is drawn, so it follows the appearance of the view.
    private let color: PlatformColor
    public let size: CGSize
    /// The distance from the bottom edge up to the baseline.
    public let baselineDepth: CGFloat

    /// Nil for an empty body, for LaTeX that MathJax returns nothing for, and
    /// off the main thread, where the shared MathJax context cannot be used.
    public init?(
        latex: String,
        display: Bool,
        definitions: [String] = [],
        pointSize: CGFloat,
        color: PlatformColor
    ) {
        guard Thread.isMainThread, latex.contains(where: { !$0.isWhitespace }) else { return nil }
        let drawing = MainActor.assumeIsolated {
            MathJaxSVGRenderer.shared.drawing(for: .init(latex: latex, display: display, definitions: definitions))
        }
        guard let drawing else { return nil }
        self.init(drawing: drawing, pointSize: pointSize, color: color)
    }

    /// One `ex` in the SVG is the x-height of the surrounding font, as in a
    /// browser, so the letters of a formula are as tall as the text's.
    init(drawing: MathJaxSVGDrawing, pointSize: CGFloat, color: PlatformColor) {
        self.drawing = drawing
        scale = PlatformFont.systemFont(ofSize: pointSize).xHeight / drawing.unitsPerEx
        self.color = color
        size = CGSize(width: ceil(drawing.bounds.width * scale), height: ceil(drawing.bounds.height * scale))
        baselineDepth = (drawing.bounds.maxY - drawing.baseline) * scale
    }

    /// Draws into a context whose y axis points down.
    func draw(in rect: CGRect, context: CGContext) {
        guard size.width > 0, size.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / size.width, y: rect.height / size.height)
        // Rounding the size up adds its space at the top, so the baseline
        // stays exact.
        context.translateBy(x: -drawing.bounds.minX * scale, y: size.height - drawing.bounds.maxY * scale)
        drawing.draw(in: context, scale: scale, textColor: color.cgColor)
    }

    /// For text attachments, which can only hold an image.
    var image: PlatformImage {
        let bounds = CGRect(origin: .zero, size: size)
        #if canImport(AppKit)
        return PlatformImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: bounds, context: context)
            return true
        }
        #else
        return PlatformGraphics.image(size: size) { draw(in: bounds, context: $0) }
        #endif
    }
}

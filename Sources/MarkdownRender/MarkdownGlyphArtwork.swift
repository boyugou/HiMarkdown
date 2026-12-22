import PlatformKit

/// What a glyph drawn over concealed source shows.
public enum MarkdownGlyphArtwork {
    case image(PlatformImage)
    case formula(MathFormula)

    /// Draws upright into the current context, whose y axis points down in
    /// both editors.
    func draw(in rect: CGRect) {
        switch self {
        case let .image(image):
            #if canImport(AppKit)
            image.draw(
                in: rect,
                from: CGRect(origin: .zero, size: image.size),
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: nil
            )
            #else
            image.draw(in: rect)
            #endif
        case let .formula(formula):
            #if canImport(AppKit)
            let context = NSGraphicsContext.current?.cgContext
            #else
            let context = UIGraphicsGetCurrentContext()
            #endif
            if let context { formula.draw(in: rect, context: context) }
        }
    }
}

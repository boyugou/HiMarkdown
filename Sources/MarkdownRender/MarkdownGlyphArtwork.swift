import PlatformKit

/// What a glyph drawn over concealed source shows.
public enum MarkdownGlyphArtwork {
    case image(PlatformImage)
    case formula(MathFormula)
    case diagram(DiagramPicture)
    case text(NSAttributedString)
    case missingPicture(MissingPicture)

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
            if let context = Self.currentContext { formula.draw(in: rect, context: context) }
        case let .diagram(picture):
            if let context = Self.currentContext { picture.draw(in: rect, context: context) }
        case let .text(text):
            text.draw(in: rect)
        case let .missingPicture(notice):
            notice.draw(in: rect)
        }
    }

    static var currentContext: CGContext? {
        #if canImport(AppKit)
        NSGraphicsContext.current?.cgContext
        #else
        UIGraphicsGetCurrentContext()
        #endif
    }
}

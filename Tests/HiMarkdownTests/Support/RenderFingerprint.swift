import AppKit
@testable import MarkdownRender

/// A comparable summary of how one character is styled: the conceal/reveal state a windowed
/// render must reproduce exactly. Dynamic colors are fresh objects per render, so colors are
/// compared resolved.
enum RenderFingerprint {
    static func rgba(_ color: NSColor?) -> [Double] {
        guard let color else { return [] }
        var components: [Double] = []
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            if let converted = color.usingColorSpace(.deviceRGB) {
                components = [
                    Double(converted.redComponent),
                    Double(converted.greenComponent),
                    Double(converted.blueComponent),
                    Double(converted.alphaComponent)
                ]
            }
        }
        return components
    }

    /// AppKit swaps in a fallback font for glyphs the styled font lacks (CJK text in a monospaced
    /// font) once text is laid out, and records the font it replaced under this key. It is
    /// layout state, not styling, so the fingerprint reads the original font and drops the key.
    private static let originalFontKey = NSAttributedString.Key("NSOriginalFont")

    /// Attribute keys, font, color, paragraph geometry, and block-image size of one character.
    static func of(_ attributes: [NSAttributedString.Key: Any]) -> String {
        let keys = attributes.keys.filter { $0 != originalFontKey }.map(\.rawValue).sorted().joined(separator: ",")
        let styledFont = (attributes[originalFontKey] as? NSFont) ?? (attributes[.font] as? NSFont)
        let font = styledFont.map { "\($0.fontName)/\($0.pointSize)" } ?? "-"
        let color = rgba(attributes[.foregroundColor] as? NSColor).map { String(format: "%.3f", $0) }
            .joined(separator: ",")
        let paragraph = (attributes[.paragraphStyle] as? NSParagraphStyle).map {
            "\($0.paragraphSpacing)/\($0.paragraphSpacingBefore)/\($0.headIndent)/\($0.firstLineHeadIndent)/\($0.minimumLineHeight)/\($0.maximumLineHeight)"
        } ?? "-"
        let glyph = (attributes[.hiMarkdownBlockImageGlyph] as? MarkdownBlockImageGlyph).map { "\($0.drawSize)" } ?? "-"
        return "\(keys)|\(font)|\(color)|\(paragraph)|\(glyph)"
    }

    /// The first character at which `live` and `full` are styled differently, if any.
    static func firstDivergence(
        _ live: NSAttributedString,
        _ full: NSAttributedString
    ) -> (index: Int, live: String, full: String)? {
        var index = 0
        let length = min(live.length, full.length)
        while index < length {
            var liveRun = NSRange()
            var fullRun = NSRange()
            let livePrint = of(live.attributes(at: index, effectiveRange: &liveRun))
            let fullPrint = of(full.attributes(at: index, effectiveRange: &fullRun))
            // A surrogate pair draws one glyph, styled by its first half. AppKit gives
            // both halves the same font when it substitutes one, so the second can differ.
            let isSecondHalf = NSMaxRange(liveRun) - index == 1 || NSMaxRange(fullRun) - index == 1
                ? UTF16.isTrailSurrogate((live.string as NSString).character(at: index))
                : false
            if livePrint != fullPrint, !isSecondHalf { return (index, livePrint, fullPrint) }
            index = max(index + 1, min(NSMaxRange(liveRun), NSMaxRange(fullRun)))
        }
        return nil
    }
}

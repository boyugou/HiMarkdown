@testable import MarkdownRender
#if canImport(AppKit)
import AppKit

private typealias Color = NSColor
private typealias Font = NSFont
#else
import UIKit

private typealias Color = UIColor
private typealias Font = UIFont
#endif

/// A comparable summary of how one character is styled: the conceal/reveal state a windowed
/// render must reproduce exactly. Dynamic colors are fresh objects per render, so colors are
/// compared resolved.
enum RenderFingerprint {
    private static func rgba(_ color: Color?) -> [Double] {
        guard let color else { return [] }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #if canImport(AppKit)
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            color.usingColorSpace(.deviceRGB)?.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        }
        #else
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            .getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif
        return [red, green, blue, alpha].map(Double.init)
    }

    /// The system swaps in a fallback font for glyphs the styled font lacks (CJK text in a monospaced
    /// font) once text is laid out, and records the font it replaced under this key. It is
    /// layout state, not styling, so the fingerprint reads the original font and drops the key.
    private static let originalFontKey = NSAttributedString.Key("NSOriginalFont")

    private static func isBold(_ font: Font) -> Bool {
        #if canImport(AppKit)
        font.fontDescriptor.symbolicTraits.contains(.bold)
        #else
        font.fontDescriptor.symbolicTraits.contains(.traitBold)
        #endif
    }

    /// Attribute keys, font, color, paragraph geometry, drawn glyphs, picture and tooltip of one character.
    static func of(_ attributes: [NSAttributedString.Key: Any]) -> String {
        let keys = attributes.keys.filter { $0 != originalFontKey }.map(\.rawValue).sorted().joined(separator: ",")
        let styledFont = (attributes[originalFontKey] as? Font) ?? (attributes[.font] as? Font)
        // A letter without an italic form is slanted, and a substitute font draws it. The font it
        // replaced may be the upright or the italic one, which looks the same.
        let isSlanted = attributes[.obliqueness] != nil
        let font = styledFont.map { font in
            "\(isSlanted ? "slanted, bold \(isBold(font))" : font.fontName)/\(font.pointSize)"
        } ?? "-"
        let color = rgba(attributes[.foregroundColor] as? Color).map { String(format: "%.3f", $0) }
            .joined(separator: ",")
        let paragraph = (attributes[.paragraphStyle] as? NSParagraphStyle).map {
            "\($0.paragraphSpacing)/\($0.paragraphSpacingBefore)/\($0.headIndent)/\($0.firstLineHeadIndent)/\($0.minimumLineHeight)/\($0.maximumLineHeight)/\($0.baseWritingDirection.rawValue)/\($0.alignment.rawValue)"
        } ?? "-"
        let glyph = (attributes[.hiMarkdownBlockImageGlyph] as? MarkdownBlockImageGlyph).map { "\($0.drawSize)" } ?? "-"
        let inlineGlyph = (attributes[.hiMarkdownInlineImageGlyph] as? MarkdownInlineImageGlyph).map { glyph in
            if case .text(let text) = glyph.artwork { text.string } else { "\(glyph.drawSize)" }
        } ?? "-"
        let picture = (attributes[.hiMarkdownImagePreview] as? MarkdownImagePreview).map {
            "\($0.bounds) \($0.missingPicture.map { "\($0.title) \($0.reason)" } ?? "shown")"
        } ?? "-"
        let toolTip = attributes[.hiMarkdownToolTip] as? String ?? "-"
        return "\(keys)|\(font)|\(color)|\(paragraph)|\(glyph)|\(inlineGlyph)|\(picture)|\(toolTip)"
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

    /// The first place where a style begins in the middle of a character, if any. The system's
    /// choice of fonts goes wrong for all text after it: Chinese words lose their bold style.
    static func splitCharacter(in text: NSAttributedString) -> Int? {
        let source = text.string as NSString
        var index = 0
        while index < text.length {
            if index > 0, UTF16.isTrailSurrogate(source.character(at: index)),
               UTF16.isLeadSurrogate(source.character(at: index - 1)) { return index }
            var run = NSRange()
            _ = text.attributes(at: index, effectiveRange: &run)
            index = NSMaxRange(run)
        }
        return nil
    }
}

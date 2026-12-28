import MarkdownCore
import PlatformKit

/// Why the page does not show a picture.
public enum MissingPictureReason: Hashable, Sendable {
    /// The path as the document names it, without percent signs.
    case notFound(path: String)
    case notAPicture
    case needsFolderAccess
    /// A relative path in a document that is in no folder yet.
    case needsSavedDocument
    case noAddress
    case notLoaded(host: String)
    case remotePicturesOff
    /// It can still come.
    case loading
}

/// What the page shows in place of a picture it does not have: a panel for one
/// on a line of its own, a label for one within a sentence.
public struct MissingPicture {
    public struct Style {
        let text: PlatformColor
        let secondaryText: PlatformColor
        let fill: PlatformColor
        let border: PlatformColor
        let titleFont: PlatformFont
        let detailFont: PlatformFont
    }

    public let reason: MissingPictureReason
    /// The description of the picture, or the name of its file.
    public let title: String
    /// Says why, in the language of the app. Nil while the picture can still come.
    public let detail: String?
    let isLabel: Bool
    let style: Style

    /// What VoiceOver says. Nil while the picture can still come.
    public var spokenText: String? {
        guard let detail else { return nil }
        return title.isEmpty ? detail : "\(title), \(detail)"
    }

    private static let panelInset = CGSize(width: 16, height: 12)
    private static let labelInset = CGSize(width: 5, height: 1)
    private static let lineGap: CGFloat = 2

    private var symbolSize: CGFloat { isLabel ? style.titleFont.pointSize : style.titleFont.pointSize * 1.6 }
    private var symbolWidth: CGFloat { symbolSize * 1.35 }
    private var symbolGap: CGFloat { isLabel ? 4 : 12 }
    private var titleHeight: CGFloat { Self.height(of: style.titleFont) }
    private var detailHeight: CGFloat { Self.height(of: style.detailFont) }

    /// A panel fills the column and is as high with a reason as without one, so
    /// that the text below it stays where it is when the reason is known.
    func size(fitting width: CGFloat) -> CGSize {
        guard isLabel else {
            let height = 2 * Self.panelInset.height + titleHeight + Self.lineGap + detailHeight
            return CGSize(width: width, height: height.rounded(.up))
        }
        let text = ceil(Self.string(title, style.titleFont, style.text, .byTruncatingTail).size().width)
        let room = 2 * Self.labelInset.width + symbolWidth + symbolGap
        return CGSize(
            width: min(width, room + text), height: (titleHeight + 2 * Self.labelInset.height).rounded(.up)
        )
    }

    /// From the lower edge of a label up to the line its text stands on.
    var labelDepth: CGFloat { Self.labelInset.height - style.titleFont.descender }

    /// Draws into the current context, whose y axis points down.
    func draw(in rect: CGRect) {
        guard let context = MarkdownGlyphArtwork.currentContext else { return }
        let radius = isLabel ? CornerRadius.mark : CornerRadius.panel
        context.addPath(CGPath(
            roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        context.setFillColor(style.fill.cgColor)
        context.setStrokeColor(style.border.cgColor)
        context.setLineWidth(1)
        context.drawPath(using: isLabel ? .fill : .fillStroke)

        let inset = isLabel ? Self.labelInset : Self.panelInset
        let content = rect.insetBy(dx: inset.width, dy: inset.height)
        drawSymbol(in: CGRect(x: content.minX, y: content.minY, width: symbolWidth, height: content.height))
        let start = content.minX + symbolWidth + symbolGap
        let textWidth = max(0, content.maxX - start)
        let detail = isLabel ? nil : detail
        let lines = titleHeight + (detail == nil ? 0 : Self.lineGap + detailHeight)
        let top = content.minY + (content.height - lines) / 2
        Self.string(title, style.titleFont, isLabel ? style.secondaryText : style.text, .byTruncatingTail)
            .draw(in: CGRect(x: start, y: top, width: textWidth, height: titleHeight))
        guard let detail else { return }
        // A long path keeps its beginning and the name of the file.
        Self.string(detail, style.detailFont, style.secondaryText, .byTruncatingMiddle)
            .draw(in: CGRect(x: start, y: top + titleHeight + Self.lineGap, width: textWidth, height: detailHeight))
    }

    private func drawSymbol(in slot: CGRect) {
        guard let symbol = PlatformImage.systemSymbol("photo", pointSize: symbolSize) else { return }
        let size = symbol.size
        let place = CGRect(
            x: slot.midX - size.width / 2, y: slot.midY - size.height / 2, width: size.width, height: size.height
        )
        MarkdownGlyphArtwork.image(symbol.tintedToTextColor(style.secondaryText)).draw(in: place)
    }

    private static func string(
        _ text: String, _ font: PlatformFont, _ color: PlatformColor, _ lineBreak: NSLineBreakMode
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = lineBreak
        return NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ])
    }

    private static func height(of font: PlatformFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }
}

public extension MarkdownAttributeRenderer {
    /// - Parameter altText: As the source spells it.
    func missingPicture(
        _ reason: MissingPictureReason, altText: String, destination: String, isLabel: Bool
    ) -> MissingPicture {
        let description = MarkdownInlineText.visible(in: altText).trimmingCharacters(in: .whitespacesAndNewlines)
        return MissingPicture(
            reason: reason,
            title: description.isEmpty ? Self.fileName(of: destination) : description,
            detail: missingPictureText(reason),
            isLabel: isLabel,
            style: MissingPicture.Style(
                text: settings.palette.color(.text),
                secondaryText: settings.palette.color(.secondaryText),
                fill: isLabel ? settings.palette.inlineCodeFill : settings.palette.color(.codeBackground),
                border: themedCodeBlockBorderColor(),
                titleFont: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 1), weight: .medium),
                detailFont: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 3), weight: .regular)
            )
        )
    }

    /// The last part of a path or an address, as a person reads it.
    private static func fileName(of destination: String) -> String {
        guard !destination.hasPrefix("data:") else { return "" }
        let path = destination.prefix { $0 != "?" && $0 != "#" }
        let name = path.split(separator: "/").last.map(String.init) ?? destination
        return name.removingPercentEncoding ?? name
    }
}

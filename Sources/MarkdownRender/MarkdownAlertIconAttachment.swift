import MarkdownCore
import PlatformKit

/// Renders an alert-callout icon in place of the concealed `[` of a
/// `[!KIND]` alert marker. Image-based for TextKit 2.
public final class MarkdownAlertIconAttachment: NSTextAttachment {
    private let cachedImage: PlatformImage
    private let attachmentRect: CGRect
    /// The room between the icon and the label, so that every label starts at the same distance.
    let trailingGap: CGFloat

    public init(kind: MarkdownBlock.AlertKind, color: PlatformColor, pointSize: CGFloat) {
        self.cachedImage = MarkdownAlertIconAttachment.renderImage(
            height: pointSize,
            symbolName: Self.symbolName(for: kind),
            color: color,
            pointSize: pointSize
        )
        // The middle of the icon is the middle of the capital letters beside it.
        self.attachmentRect = CGRect(x: 0, y: -pointSize * 0.145, width: cachedImage.size.width, height: pointSize)
        self.trailingGap = pointSize * 1.5 - cachedImage.size.width
        super.init(data: nil, ofType: nil)
        self.image = cachedImage
        self.bounds = attachmentRect
    }

    required init?(coder: NSCoder) {
        cachedImage = PlatformImage()
        attachmentRect = .zero
        trailingGap = 0
        super.init(coder: coder)
    }

    // `NSTextAttachment` decodes through `init(data:ofType:)`, so this designated
    // initializer must exist (with safe defaults) or archiving a text storage
    // containing this attachment traps on an unimplemented initializer.
    public override init(data contentData: Data?, ofType uti: String?) {
        cachedImage = PlatformImage()
        attachmentRect = .zero
        trailingGap = 0
        super.init(data: contentData, ofType: uti)
    }

    public override var image: PlatformImage? {
        get { cachedImage }
        set {}
    }

    public override func attachmentBounds(
        for textContainer: NSTextContainer?,
        proposedLineFragment lineFrag: CGRect,
        glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        attachmentRect
    }

    public static func symbolName(for kind: MarkdownBlock.AlertKind) -> String {
        switch kind {
        case .note: return "info.circle.fill"
        case .tip: return "lightbulb.fill"
        case .important: return "exclamationmark.bubble.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .caution: return "exclamationmark.octagon.fill"
        }
    }

    /// A narrow symbol stands in the middle of the same room that a round one fills.
    private static func slot(for symbolWidth: CGFloat?, height: CGFloat) -> CGSize {
        CGSize(width: max(symbolWidth ?? height, height), height: height)
    }

    private static func renderImage(
        height: CGFloat,
        symbolName: String,
        color: PlatformColor,
        pointSize: CGFloat
    ) -> PlatformImage {
        #if canImport(AppKit)
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        let size = slot(for: symbol?.size.width, height: height)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.clear.setFill()
        CGRect(origin: .zero, size: size).fill()
        if let symbol {
            let tinted = symbol.tintedToTextColor(color)
            let imageSize = tinted.size
            let drawY = (size.height - imageSize.height) / 2
            tinted.draw(
                in: CGRect(
                    x: (size.width - imageSize.width) / 2, y: drawY, width: imageSize.width, height: imageSize.height
                ),
                from: CGRect(origin: .zero, size: imageSize),
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: nil
            )
        }
        image.unlockFocus()
        return image
        #else
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        let symbol = UIImage(systemName: symbolName)?.applyingSymbolConfiguration(config)
        let size = slot(for: symbol?.size.width, height: height)
        return PlatformGraphics.image(size: size) { _ in
            guard let symbol else { return }
            let tinted = symbol.tintedToTextColor(color)
            let imageSize = tinted.size
            let drawY = (size.height - imageSize.height) / 2
            tinted.draw(in: CGRect(
                x: (size.width - imageSize.width) / 2, y: drawY, width: imageSize.width, height: imageSize.height
            ))
        }
        #endif
    }
}

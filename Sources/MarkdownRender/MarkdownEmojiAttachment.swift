import MarkdownCore
import PlatformKit

/// Renders an emoji glyph in place of a concealed `:name:` shortcode.
/// Image-based for TextKit 2.
public final class MarkdownEmojiAttachment: NSTextAttachment {
    public let emoji: String
    public let pointSize: CGFloat
    private let cachedImage: PlatformImage
    private let attachmentRect: CGRect

    public init(emoji: String, pointSize: CGFloat) {
        self.emoji = emoji
        self.pointSize = pointSize
        let size = CGSize(width: pointSize * 1.2, height: pointSize * 1.2)
        self.cachedImage = MarkdownEmojiAttachment.renderImage(size: size, emoji: emoji, pointSize: pointSize)
        self.attachmentRect = CGRect(x: 0, y: -pointSize * 0.1, width: size.width, height: size.height)
        super.init(data: nil, ofType: nil)
        self.image = cachedImage
        self.bounds = attachmentRect
    }

    required init?(coder: NSCoder) {
        emoji = ""
        pointSize = PlatformFont.systemFontSize
        cachedImage = PlatformImage()
        attachmentRect = .zero
        super.init(coder: coder)
    }

    // `NSTextAttachment` decodes through `init(data:ofType:)`, so this designated
    // initializer must exist (with safe defaults) or archiving a text storage
    // containing this attachment traps on an unimplemented initializer.
    public override init(data contentData: Data?, ofType uti: String?) {
        emoji = ""
        pointSize = PlatformFont.systemFontSize
        cachedImage = PlatformImage()
        attachmentRect = .zero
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

    private static func renderImage(size: CGSize, emoji: String, pointSize: CGFloat) -> PlatformImage {
        PlatformGraphics.image(size: size) { _ in
            let attrs: [NSAttributedString.Key: Any] = [.font: PlatformFont.systemFont(ofSize: pointSize)]
            let string = NSAttributedString(string: emoji, attributes: attrs)
            let stringSize = string.size()
            let drawY = (size.height - stringSize.height) / 2
            let drawX = (size.width - stringSize.width) / 2
            string.draw(at: CGPoint(x: drawX, y: drawY))
        }
    }
}

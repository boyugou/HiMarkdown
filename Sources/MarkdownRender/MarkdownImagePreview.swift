import PlatformKit
import MarkdownCore

public final class MarkdownImagePreview: NSObject {
    public let image: PlatformImage
    public let bounds: CGRect
    /// The image's alt text, surfaced as the accessibility label when the
    /// preview is opened in the full-window lightbox. Empty when the source
    /// carries no alt text.
    public let altText: String

    public init(image: PlatformImage, bounds: CGRect, altText: String = "") {
        self.image = image
        self.bounds = bounds
        self.altText = altText
    }
}

public extension NSAttributedString.Key {
    static let hiMarkdownImagePreview = NSAttributedString.Key("HiMarkdownImagePreview")
}

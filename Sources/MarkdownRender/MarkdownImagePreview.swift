import MarkdownCore
import PlatformKit

/// A picture on the page, or the panel that says why it is missing.
public final class MarkdownImagePreview: NSObject {
    private let artwork: MarkdownGlyphArtwork
    public let bounds: CGRect
    /// The image's alt text, surfaced as the accessibility label when the
    /// preview is opened in the full-window lightbox. Empty when the source
    /// carries no alt text.
    public let altText: String
    /// From the character that carries a missing picture to the end of its address.
    public let distanceToAddress: Int

    public init(image: PlatformImage, bounds: CGRect, altText: String = "") {
        artwork = .image(image)
        self.bounds = bounds
        self.altText = altText
        distanceToAddress = 0
    }

    init(missing: MissingPicture, width: CGFloat, distanceToAddress: Int) {
        artwork = .missingPicture(missing)
        bounds = CGRect(origin: .zero, size: missing.size(fitting: width))
        altText = missing.title
        self.distanceToAddress = distanceToAddress
    }

    public var image: PlatformImage? {
        if case .image(let image) = artwork { image } else { nil }
    }

    public var missingPicture: MissingPicture? {
        if case .missingPicture(let missing) = artwork { missing } else { nil }
    }

    public func draw(in rect: CGRect) { artwork.draw(in: rect) }

    #if canImport(UIKit)
    /// What a layer shows. The colors are the ones at the time of the first call.
    public private(set) lazy var layerImage: UIImage = image ?? UIGraphicsImageRenderer(size: bounds.size).image { _ in
        draw(in: CGRect(origin: .zero, size: bounds.size))
    }
    #endif
}

public extension NSAttributedString.Key {
    static let hiMarkdownImagePreview = NSAttributedString.Key("HiMarkdownImagePreview")
}

public extension NSAttributedString {
    /// The first picture in `range` that the page does not have.
    func missingPicture(in range: NSRange) -> MissingPicture? {
        var found: MissingPicture?
        enumerateAttributes(in: range) { attributes, _, stop in
            if let preview = attributes[.hiMarkdownImagePreview] as? MarkdownImagePreview {
                found = preview.missingPicture
            } else if let glyph = attributes[.hiMarkdownInlineImageGlyph] as? MarkdownInlineImageGlyph,
                      case .missingPicture(let missing) = glyph.artwork {
                found = missing
            }
            if found != nil { stop.pointee = true }
        }
        return found
    }
}

import Foundation
import MarkdownCore
import MarkdownRender

/// Resolves the image referenced at a character location, for the editor's
/// image context-menu actions (Reveal in Finder / Copy Path). Reuses the
/// renderer's `localImageURL` so path resolution stays identical to what the
/// in-editor image preview uses.
public enum MarkdownImageActionResolver {
    /// The image span covering `characterLocation`, returning its raw
    /// destination and — when the destination points at a local file — the
    /// resolved file URL (relative paths resolve against `documentURL`'s
    /// folder). `localURL` is `nil` for remote (`http(s)`) images. Returns
    /// `nil` when the location is not on an image.
    public static func image(
        in source: String,
        characterLocation: Int,
        documentURL: URL?
    ) -> (destination: String, localURL: URL?)? {
        guard characterLocation >= 0 else { return nil }
        return image(
            in: MarkdownParser().parse(source),
            source: source,
            characterLocation: characterLocation,
            documentURL: documentURL
        )
    }

    public static func image(
        in document: ParsedMarkdown,
        source: String,
        characterLocation: Int,
        documentURL: URL?
    ) -> (destination: String, localURL: URL?)? {
        guard characterLocation >= 0 else { return nil }
        let baseURL = documentURL?.deletingLastPathComponent()
        var renderer = MarkdownAttributeRenderer()
        renderer.imageRootURL = MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: baseURL)
        for span in document.spans {
            guard case let .image(_, destination, _) = span.kind,
                  NSLocationInRange(characterLocation, span.sourceRange) else { continue }
            return (destination, renderer.localImageURL(destination: destination, imageBaseURL: baseURL))
        }
        return nil
    }
}

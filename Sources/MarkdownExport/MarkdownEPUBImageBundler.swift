import Foundation
import MarkdownCore
import MarkdownRender

/// Collects the local images referenced by an EPUB content body and rewrites
/// their `<img src>` references to package-relative paths, so the exporter can
/// add the files to the `.epub` archive and they render in a reader. Without
/// this, an image-bearing document exports with the source's relative paths
/// verbatim and every image is broken.
///
/// Remote (`http(s)`), already-inline (`data:`), and unresolvable/unreadable
/// sources are left untouched — a broken image is better than an invalid book.
/// Only EPUB 3 core raster media types (PNG, JPEG, GIF, WebP) are bundled;
/// other formats keep their original src rather than risk a non-conformant
/// package. The shared `MarkdownLocalImageResolver` is reused so a `root-url`
/// document bundles exactly the files it renders in the editor.
public enum MarkdownEPUBImageBundler {
    /// One image to add to the package: its path inside `OEBPS`, the manifest
    /// item id, the media type, and the bytes.
    public struct BundledImage: Equatable, Sendable {
        public let packagePath: String   // e.g. "images/img-1.png", relative to OEBPS
        public let manifestID: String    // e.g. "img-1"
        public let mediaType: String
        public let data: Data
    }

    public struct Result {
        public let html: String
        public let images: [BundledImage]
    }

    private static let imgTagPattern = try? NSRegularExpression(
        pattern: "<img\\b[^>]*>", options: [.caseInsensitive]
    )
    private static let srcAttributePattern = try? NSRegularExpression(
        pattern: "(?<![\\w-])src\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", options: [.caseInsensitive]
    )

    /// Rewrites `bodyHTML` and returns the images to bundle. A no-image body is
    /// returned unchanged with an empty image list.
    public static func bundle(
        bodyHTML html: String, imageBaseURL: URL?, imageRootURL: URL?,
        readImage: (URL) -> Data? = { try? Data(contentsOf: $0) }
    ) -> Result {
        guard let imgTagPattern, let srcAttributePattern else { return Result(html: html, images: []) }
        let nsHTML = html as NSString
        let tagMatches = imgTagPattern.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !tagMatches.isEmpty else { return Result(html: html, images: []) }

        var images: [BundledImage] = []
        var pathByURL: [URL: String] = [:]
        var replacements: [(range: NSRange, value: String)] = []

        // Forward pass: decide each tag's package path (assigning ids in document
        // order and deduping repeated references to one file), reading bytes once.
        for tagMatch in tagMatches {
            let tag = nsHTML.substring(with: tagMatch.range)
            let tagNS = tag as NSString
            guard let srcMatch = srcAttributePattern.firstMatch(
                in: tag,
                range: NSRange(location: 0, length: tagNS.length)
            ) else { continue }
            let valueRange = srcMatch.range(at: 1).location != NSNotFound
                ? srcMatch.range(at: 1)
                : srcMatch.range(at: 2)
            guard valueRange.location != NSNotFound else { continue }

            let source = unescapeAttribute(tagNS.substring(with: valueRange))
            guard let url = MarkdownLocalImageResolver.resolve(
                      destination: source, imageBaseURL: imageBaseURL, rootURL: imageRootURL
                  ),
                  let mediaType = epubMediaType(forExtension: url.pathExtension) else { continue }

            let packagePath: String
            if let existing = pathByURL[url] {
                packagePath = existing
            } else {
                guard let data = readImage(url) else { continue }
                let id = "img-\(images.count + 1)"
                packagePath = "images/\(id).\(url.pathExtension.lowercased())"
                pathByURL[url] = packagePath
                images.append(BundledImage(packagePath: packagePath, manifestID: id, mediaType: mediaType, data: data))
            }

            let absolute = NSRange(location: tagMatch.range.location + valueRange.location, length: valueRange.length)
            replacements.append((absolute, packagePath))
        }

        // Apply back to front so earlier ranges stay valid.
        var result = html
        for replacement in replacements.reversed() {
            guard let swiftRange = Range(replacement.range, in: result) else { continue }
            result.replaceSubrange(swiftRange, with: replacement.value)
        }
        return Result(html: result, images: images)
    }

    /// Replaces each `<pre class="mermaid">` diagram in the EPUB body with a
    /// bundled PNG `<img>`, so diagrams render in a reader (which runs no Mermaid
    /// script). `diagramImageProvider` returns the rendered PNG for a diagram's
    /// source; a diagram with no available image is left as its source block.
    /// Mirrors the needle the HTML body emits (`MarkdownExportMermaidPreRenderer`).
    ///
    /// The provider is `async` because rendering a diagram to a bitmap runs
    /// through an offscreen WebKit view (macOS drives `MermaidDiagramRenderer`
    /// per call and rasterizes its SVG); a provider that only reads a cache (iOS)
    /// simply returns without suspending. `@MainActor` because that provider
    /// drives a main-actor renderer.
    @MainActor
    public static func substitutingMermaid(
        bodyHTML html: String,
        source: String,
        syntaxOptions: MarkdownSyntaxOptions,
        diagramImageProvider provider: (String) async -> Data?
    ) async -> Result {
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        let ns = source as NSString
        var result = html
        var images: [BundledImage] = []
        for block in parsed.blocks {
            guard case let .fencedCodeBlock(language) = block.kind,
                  language?.lowercased() == "mermaid" else { continue }
            let raw = ns.substring(with: block.contentRange)
            let stripped = stripCommonLeadingIndent(raw)
            let data: Data
            if let strippedData = await provider(stripped) {
                data = strippedData
            } else if let rawData = await provider(raw) {
                data = rawData
            } else {
                continue
            }
            let id = "diagram-\(images.count + 1)"
            let packagePath = "images/\(id).png"
            images.append(BundledImage(packagePath: packagePath, manifestID: id, mediaType: "image/png", data: data))
            let replacement = "<img src=\"\(packagePath)\" alt=\"diagram\"/>"
            // The exporter emits the raw body for a top-level fence and the
            // stripped body for a list-nested one; replace whichever appears.
            for body in Set([raw, stripped]) {
                let needle = "<pre spellcheck=\"false\" class=\"mermaid\">\(escapeHTML(body))</pre>"
                result = result.replacingOccurrences(of: needle, with: replacement)
            }
        }
        return Result(html: result, images: images)
    }

    /// The document's front-matter `cover-image`, resolved and read as a bundled
    /// image with the reserved `images/cover.<ext>` path and `cover-image`
    /// manifest id, or nil when the key is absent, unresolvable, unreadable, or
    /// not a core raster type. Relative paths resolve against the document folder
    /// (`imageBaseURL`); a `root-url`-rooted path resolves below the root.
    public static func coverImage(
        source: String, imageBaseURL: URL?, imageRootURL: URL?,
        readImage: (URL) -> Data? = { try? Data(contentsOf: $0) }
    ) -> BundledImage? {
        guard let raw = MarkdownImageRootURL.frontMatterValue(forKey: "cover-image", in: source), !raw.isEmpty,
              let url = MarkdownLocalImageResolver.resolve(
                  destination: raw, imageBaseURL: imageBaseURL, rootURL: imageRootURL
              ),
              let mediaType = epubMediaType(forExtension: url.pathExtension),
              let data = readImage(url) else { return nil }
        return BundledImage(
            packagePath: "images/cover.\(url.pathExtension.lowercased())",
            manifestID: "cover-image", mediaType: mediaType, data: data
        )
    }

    /// EPUB 3 core raster media types only. WebP is core as of EPUB 3.3; BMP,
    /// TIFF, and HEIC are not, so they are left unbundled.
    private static func epubMediaType(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        default: return nil
        }
    }

    private static func unescapeAttribute(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

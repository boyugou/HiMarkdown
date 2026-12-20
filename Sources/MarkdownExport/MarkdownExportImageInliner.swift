import Foundation
import MarkdownCore
import MarkdownRender

/// Rewrites local `<img src>` references in an export HTML document to
/// `data:` URIs. The PDF/PNG/print pipelines load the document via
/// `loadHTMLString(_, baseURL: nil)`, where the `about:blank` origin can
/// neither resolve relative paths nor load `file://` subresources — every
/// local image rendered broken — and a written self-contained HTML file
/// loses its images the moment it leaves the document's folder. Inlining is
/// the one mechanism that fixes all four surfaces. Remote (`http(s)`) and
/// already-inline (`data:`) sources pass through untouched; unresolvable or
/// unreadable locals keep their original src (a broken image beats dropping
/// the reference).
public enum MarkdownExportImageInliner {
    /// An `<img …>` start tag, any attribute order, case-insensitive. The
    /// exporter emits `![](…)` images as `<img src="…">`, but sanitized raw
    /// HTML carries the author's own tags (`<img alt="…" src='…'>`, `<IMG …>`),
    /// so the scan can't assume `src` is first or double-quoted. An unescaped
    /// `>` inside an attribute value would truncate the match, but emitted and
    /// well-formed raw HTML escape attribute text.
    private static let imgTagPattern = try? NSRegularExpression(
        pattern: "<img\\b[^>]*>",
        options: [.caseInsensitive]
    )
    /// The `src` attribute's quoted value within an img tag, regardless of
    /// position or quote style: group 1 is a double-quoted value, group 2 a
    /// single-quoted one (the other is an absent range). The `(?<![\w-])`
    /// lookbehind keeps it from matching the `src` inside `data-src` (a
    /// lazy-load placeholder the exporter must never rewrite); the required `=`
    /// after `src` already excludes `srcset`.
    private static let srcAttributePattern = try? NSRegularExpression(
        pattern: "(?<![\\w-])src\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')",
        options: [.caseInsensitive]
    )

    public static func inlineLocalImages(
        in html: String, imageBaseURL: URL?, imageRootURL: URL? = nil,
        readImage: (URL) -> Data? = { try? Data(contentsOf: $0) }
    ) -> String {
        guard let imgTagPattern, let srcAttributePattern else { return html }
        let nsHTML = html as NSString
        let tagMatches = imgTagPattern.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !tagMatches.isEmpty else { return html }

        var result = html
        // Back to front so earlier ranges stay valid while replacing.
        for tagMatch in tagMatches.reversed() {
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
            let escapedSource = tagNS.substring(with: valueRange)
            guard let dataURI = dataURI(
                forEscapedSource: escapedSource, imageBaseURL: imageBaseURL, imageRootURL: imageRootURL,
                readImage: readImage
            ) else { continue }
            let absoluteRange = NSRange(
                location: tagMatch.range.location + valueRange.location,
                length: valueRange.length
            )
            guard let swiftRange = Range(absoluteRange, in: result) else { continue }
            result.replaceSubrange(swiftRange, with: dataURI)
        }
        return result
    }

    private static func dataURI(
        forEscapedSource escapedSource: String, imageBaseURL: URL?, imageRootURL: URL?, readImage: (URL) -> Data?
    ) -> String? {
        let source = unescapeAttribute(escapedSource)
        guard let url = MarkdownLocalImageResolver.resolve(
                  destination: source, imageBaseURL: imageBaseURL, rootURL: imageRootURL
              ),
              let mime = MarkdownRasterImageMIME.exportSafeMimeType(forExtension: url.pathExtension),
              let data = readImage(url) else { return nil }
        return "data:\(mime);base64,\(data.base64EncodedData().withUnsafeBytes { String(decoding: $0, as: UTF8.self) })"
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

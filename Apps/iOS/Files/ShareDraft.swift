import Foundation
import ImageIO
import MarkdownExport
import PlatformKit
import UniformTypeIdentifiers

/// A share resolved to everything the share sheet needs to preview and name it,
/// and everything `ShareInboxWriter.write` needs to stage it into the App Group
/// Inbox. Pure of `NSItemProvider` / UIKit so the classification from
/// already-loaded content is unit-testable; the extension's view controller does
/// the async attachment loading and calls one of the builders below.
///
/// The `suggestedBaseName` seeds the sheet's editable filename field. The final
/// field value becomes the filename, independently of the original page title.
struct ShareDraft: Equatable {
    var kind: ShareInboxItemKind
    var payload: Data?
    var payloadFileExtension: String?
    var urlString: String?
    /// A short human-readable preview of the content for the sheet — never the
    /// on-disk payload path. Empty for an image (the sheet draws a thumbnail).
    var preview: String
    /// The base name (no extension) the sheet's field seeds with; the user may
    /// replace it before saving. May be empty (e.g. a titleless image), in which
    /// case the sheet shows a placeholder and the drain fills a dated default.
    var suggestedBaseName: String

    /// Plain text shared from another app: lands verbatim (source fidelity). The
    /// base name is the text's first heading if it reads like one, else its first
    /// non-empty line.
    static func text(_ text: String) -> ShareDraft {
        ShareDraft(
            kind: .text,
            payload: Data(text.utf8),
            payloadFileExtension: nil,
            urlString: nil,
            preview: previewSnippet(text),
            suggestedBaseName: baseName(forText: text)
        )
    }

    /// A shared `.md` file's contents: land verbatim. The base name is the file's
    /// own name when known, else derived from the content like plain text.
    static func markdownFile(_ data: Data, fileName: String?) -> ShareDraft? {
        guard let text = MarkdownFileEncoding.decode(data)?.text else { return nil }
        let named = fileName.map { ($0 as NSString).deletingPathExtension } ?? ""
        return ShareDraft(
            kind: .markdownFile,
            payload: data,
            payloadFileExtension: "md",
            urlString: nil,
            preview: previewSnippet(text),
            suggestedBaseName: named.isEmpty ? baseName(forText: text) : named
        )
    }

    /// A shared web link: becomes `[title](url)` at drain. The title is the
    /// source app's supplied page title, else the URL's host + path as literal
    /// text — never fetched over the network at share time.
    static func url(_ urlString: String, title: String?) -> ShareDraft {
        let resolvedTitle = nonEmpty(title) ?? literalHostAndPath(urlString)
        return ShareDraft(
            kind: .url,
            payload: nil,
            payloadFileExtension: nil,
            urlString: urlString,
            preview: urlString,
            suggestedBaseName: resolvedTitle
        )
    }

    /// A shared image: copied as a sibling of the new note and referenced with a
    /// bare `![](file)`. The base name is the image's suggested name when the
    /// source app supplies one, else empty (the sheet placeholder / dated drain
    /// default applies).
    static func image(_ data: Data, fileExtension: String, suggestedTitle: String?) -> ShareDraft {
        let imageType = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType)
        let detected = imageType.flatMap { UTType($0 as String)?.preferredFilenameExtension }
        let ext = fileExtension.lowercased()
        let valid = !ext.isEmpty && ext.utf8.count <= 12 && ext
            .allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return ShareDraft(
            kind: .image,
            payload: data,
            payloadFileExtension: detected ?? (valid ? ext : "png"),
            urlString: nil,
            preview: "",
            suggestedBaseName: nonEmpty(suggestedTitle) ?? ""
        )
    }

    // MARK: - Filename safety

    /// Sanitizes a user-entered filename into a single safe path component:
    /// strips path separators and control characters, trims whitespace and a
    /// leading dot (so the file is not hidden), and collapses whitespace runs.
    /// Returns "" when nothing usable remains, so the caller applies its default.
    static func sanitizeFileNameComponent(_ name: String) -> String {
        // Reserve space for the extension and a collision suffix within NAME_MAX.
        let safe = MarkdownFileNameSanitizer.component(name)
        var bytes = 0
        return String(safe.prefix { character in
            bytes += character.utf8.count
            return bytes <= 230
        }).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Derivation helpers

    private static func baseName(forText text: String) -> String {
        if let heading = MarkdownDocumentTitleHeuristic.suggestedTitle(from: text) {
            return heading
        }
        let firstLine = text
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return sanitizeFileNameComponent(String(firstLine.prefix(60)))
    }

    private static func previewSnippet(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = trimmed.index(trimmed.startIndex, offsetBy: 500, limitedBy: trimmed.endIndex)
        guard let end, end < trimmed.endIndex else { return trimmed }
        return String(trimmed[..<end]) + "\u{2026}"
    }

    private static func nonEmpty(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func literalHostAndPath(_ urlString: String) -> String {
        guard let url = URL(string: urlString) else { return urlString }
        let label = (url.host ?? "") + url.path
        return label.isEmpty ? urlString : label
    }
}

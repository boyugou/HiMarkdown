import Foundation
import MarkdownCore

/// A link's destination before the editor chooses where to open it.
public enum MarkdownLinkTarget: Equatable {
    case heading(String)
    case localFile(URL, heading: String?)
    case external(URL)
}

public struct MarkdownLinkActivationResolver {
    private static let supportedSchemes: Set<String> = ["http", "https", "mailto"]

    /// The raw destination string of the link span at `characterLocation`, or
    /// nil when the caret is not on a link. Unlike `url(...)`, this does not
    /// filter by scheme — callers (e.g. heading-anchor navigation) interpret
    /// the destination themselves.
    public static func destination(in source: String, characterLocation: Int) -> String? {
        guard characterLocation >= 0 else { return nil }
        return destination(in: MarkdownParser().parse(source), characterLocation: characterLocation)
    }

    public static func destination(
        in document: ParsedMarkdown, characterLocation: Int, nestedLinks: [MarkdownSpan]? = nil
    ) -> String? {
        guard characterLocation >= 0 else { return nil }
        if let destination = linkDestination(in: document.spans, characterLocation: characterLocation) {
            return destination
        }
        // A link nested inside emphasis (`**[a](u)**`) is dropped from the
        // deduped span list by containment, yet the renderer styles it as a
        // link via the undeduped nested pass. Resolve activation from the same
        // nested spans so a link that LOOKS clickable actually is.
        return linkDestination(in: nestedLinks ?? nestedLinkSpans(for: document), characterLocation: characterLocation)
    }

    private static func linkDestination(in spans: [MarkdownSpan], characterLocation: Int) -> String? {
        for span in spans {
            guard case let .link(destination, _) = span.kind,
                  NSLocationInRange(characterLocation, span.contentRange) else {
                continue
            }
            return destination
        }
        return nil
    }

    private static func nestedLinkSpans(for document: ParsedMarkdown) -> [MarkdownSpan] {
        MarkdownParser().nestedLinkSpans(document.source, blocks: document.blocks)
    }

    public static func url(in source: String, characterLocation: Int, documentURL: URL? = nil) -> URL? {
        guard characterLocation >= 0 else {
            return nil
        }

        return url(in: MarkdownParser().parse(source), characterLocation: characterLocation, documentURL: documentURL)
    }

    public static func url(in document: ParsedMarkdown, characterLocation: Int, documentURL: URL? = nil) -> URL? {
        guard characterLocation >= 0 else {
            return nil
        }
        guard let destination = destination(in: document, characterLocation: characterLocation) else {
            return nil
        }
        switch target(forDestination: destination, documentURL: documentURL) {
        case .localFile(let url, _), .external(let url): return url
        case .heading, nil: return nil
        }
    }

    public static func target(forDestination destination: String, documentURL: URL?) -> MarkdownLinkTarget? {
        guard !destination.isEmpty else { return nil }
        if destination.hasPrefix("#") { return .heading(destination) }

        // Split before decoding the file path. An encoded hash belongs to the
        // filename and must never become the fragment separator.
        let fragmentStart = destination.firstIndex(of: "#") ?? destination.endIndex
        let path = String(destination[..<fragmentStart])
        let suffix = String(destination[fragmentStart...])
        let heading = suffix.count > 1 ? suffix : nil

        if let url = URL(string: destination), let scheme = url.scheme?.lowercased() {
            if scheme == "file", url.isFileURL {
                // Remote file hosts can trigger a network mount. Only local
                // file URLs are handled by the document opener.
                let host = url.host?.lowercased()
                guard host == nil || host == "" || host == "localhost", url.path.hasPrefix("/") else { return nil }
                let file = URL(fileURLWithPath: url.path, isDirectory: url.hasDirectoryPath).standardizedFileURL
                return .localFile(file, heading: heading)
            }
            guard supportedSchemes.contains(scheme) else { return nil }
            return .external(url)
        }

        let decodedPath = path.removingPercentEncoding ?? path
        if decodedPath.hasPrefix("/") {
            return .localFile(URL(fileURLWithPath: decodedPath).standardizedFileURL, heading: heading)
        }

        guard let documentURL, documentURL.isFileURL else { return nil }
        let file = URL(fileURLWithPath: decodedPath, relativeTo: documentURL.deletingLastPathComponent())
        return .localFile(file.standardizedFileURL, heading: heading)
    }
}

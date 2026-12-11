import Foundation
import MarkdownCore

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
        return supportedURL(from: destination, documentURL: documentURL)
    }

    private static func supportedURL(from destination: String, documentURL: URL?) -> URL? {
        if let url = URL(string: destination),
           let scheme = url.scheme?.lowercased() {
            if scheme == "file", url.isFileURL {
                // A file: URL with a remote host (`file://server/share`) opens a
                // network mount / forced authentication when handed to the OS
                // opener. Local file URLs (`file:///path`, empty or localhost
                // host) — the only ones a document should reach — stay supported.
                let host = url.host?.lowercased()
                guard host == nil || host == "" || host == "localhost" else {
                    return nil
                }
                return url.standardizedFileURL
            }

            guard supportedSchemes.contains(scheme) else {
                return nil
            }

            return url
        }

        let localDestination = localPathDestination(from: destination)
        let decodedDestination = localDestination.removingPercentEncoding ?? localDestination
        guard !decodedDestination.isEmpty else {
            return nil
        }

        if decodedDestination.hasPrefix("/") {
            return URL(fileURLWithPath: decodedDestination).standardizedFileURL
        }

        guard let documentURL else {
            return nil
        }

        return URL(fileURLWithPath: decodedDestination, relativeTo: documentURL.deletingLastPathComponent())
            .standardizedFileURL
    }

    private static func localPathDestination(from destination: String) -> String {
        guard let fragmentStart = destination.firstIndex(of: "#") else {
            return destination
        }

        return String(destination[..<fragmentStart])
    }
}

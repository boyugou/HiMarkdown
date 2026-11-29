import Foundation
import MarkdownCore

/// Resolves the `#hashtag` at a click location to its literal tag text
/// (including the leading `#`), used to search the workspace folder for other
/// occurrences of the tag. Pure logic over the parsed spans, so it is
/// unit-testable without the editor.
public enum MarkdownHashtagResolver {
    /// The literal hashtag (e.g. `#project/active`) at `characterLocation`, or
    /// `nil` when the click is not inside a hashtag span.
    public static func tag(in source: String, characterLocation: Int) -> String? {
        guard characterLocation >= 0 else { return nil }
        return tag(in: MarkdownParser().parse(source), characterLocation: characterLocation)
    }

    public static func tag(in document: ParsedMarkdown, characterLocation: Int) -> String? {
        guard characterLocation >= 0 else { return nil }
        if let tag = hashtagName(in: document.spans, characterLocation: characterLocation) {
            return tag
        }
        // A hashtag nested inside emphasis (`**#tag**`) is dropped from the
        // deduped span list by containment but still styled by the renderer's
        // undeduped nested pass — resolve activation from those nested spans.
        let nested = MarkdownParser().nestedLinkSpans(document.source, blocks: document.blocks)
        return hashtagName(in: nested, characterLocation: characterLocation)
    }

    private static func hashtagName(in spans: [MarkdownSpan], characterLocation: Int) -> String? {
        for span in spans {
            guard case let .hashtag(name) = span.kind,
                  NSLocationInRange(characterLocation, span.sourceRange) else { continue }
            return "#\(name)"
        }
        return nil
    }
}

import Foundation
import MarkdownCore
import PlatformKit

/// Lazily builds the document-scoped indexes the inline styling pass needs:
/// the footnotes (unless the host has set them) and equation numbers
/// (for `\ref` / `\eqref` inline math). Both require a full-document block scan,
/// so they are deferred until a span actually needs them — a partial render over
/// a restricted range with no footnote references and no equation references
/// pays nothing. Each index is built at most once and memoized for reuse across
/// the spans of a single styling pass.
public struct MarkdownInlineRenderIndexes {
    private let document: ParsedMarkdown
    private var footnotesCache: MarkdownFootnotes?
    private var equationNumbersCache: [String: Int]?

    public init(document: ParsedMarkdown, footnotes: MarkdownFootnotes? = nil) {
        self.document = document
        footnotesCache = footnotes
    }

    mutating func footnotes() -> MarkdownFootnotes {
        if let footnotesCache { return footnotesCache }
        let built = MarkdownFootnotes(in: document)
        footnotesCache = built
        return built
    }

    mutating func equationNumbers() -> [String: Int] {
        if let equationNumbersCache { return equationNumbersCache }
        let built = MarkdownEquationLabels.numbersByLabel(in: document, source: document.source)
        equationNumbersCache = built
        return built
    }
}

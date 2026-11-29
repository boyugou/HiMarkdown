import Foundation
import PlatformKit
import MarkdownCore

/// Lazily builds the document-scoped indexes the inline styling pass needs:
/// footnote definition bodies (for reference tooltips) and equation numbers
/// (for `\ref` / `\eqref` inline math). Both require a full-document block scan,
/// so they are deferred until a span actually needs them — a partial render over
/// a restricted range with no footnote references and no equation references
/// pays nothing. Each index is built at most once and memoized for reuse across
/// the spans of a single styling pass.
public struct MarkdownInlineRenderIndexes {
    private let document: ParsedMarkdown
    private var footnoteDefinitionsCache: [String: String]?
    private var equationNumbersCache: [String: Int]?

    public init(document: ParsedMarkdown) {
        self.document = document
    }

    mutating func footnoteDefinitions() -> [String: String] {
        if let footnoteDefinitionsCache { return footnoteDefinitionsCache }
        let built = MarkdownFootnoteIndex.definitionsByLabel(in: document)
        footnoteDefinitionsCache = built
        return built
    }

    mutating func equationNumbers() -> [String: Int] {
        if let equationNumbersCache { return equationNumbersCache }
        let built = MarkdownEquationLabels.numbersByLabel(in: document, source: document.source)
        equationNumbersCache = built
        return built
    }
}

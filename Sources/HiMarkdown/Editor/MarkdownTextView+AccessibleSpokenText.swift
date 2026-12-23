import AppKit
import MarkdownCore
import MarkdownRender

extension MarkdownTextView {
    /// VoiceOver reads concealed non-prose constructs the same way it reads
    /// any other text: character by character from `textStorage.string`,
    /// which includes their raw Markdown syntax — an image's full
    /// `![alt](destination)` (including a `data:` URL's full base64 token), a
    /// `$…$`/`$$…$$` delimiter pair around raw LaTeX, or a fenced code
    /// block's ` ``` ` delimiters and language tag. Overriding this
    /// substitutes each concealed construct fully contained in the requested
    /// `range` with a cleaner spoken form (see
    /// `MarkdownAccessibleSpokenText.substitutions`), leaving every other
    /// character exactly as stored.
    ///
    /// Scoped to constructs fully CONTAINED in `range` (not just
    /// overlapping): this covers the common cases VoiceOver actually asks for
    /// — read line/paragraph/document, or land squarely on a construct while
    /// moving by word — without needing to reason about slicing a
    /// substitution to match a partial-overlap request, which is not
    /// well-defined and risks corrupting VoiceOver's own position tracking (a
    /// substitution changes the range's rendered length). A request that
    /// partially overlaps a construct (e.g. stepping character-by-character
    /// to a position deep inside a `data:` URL) falls through unmodified for
    /// that one construct.
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        guard let textStorage,
              NSMaxRange(range) <= textStorage.length,
              let document = markdownContainer?.lastRenderedDocument else {
            return super.accessibilityAttributedString(for: range)
        }
        let substitutions = MarkdownAccessibleSpokenText.substitutions(
            in: document,
            source: textStorage.string as NSString,
            containedIn: range,
            labels: .macOS,
            missingPicture: { textStorage.missingPicture(in: $0)?.spokenText }
        )
        guard !substitutions.isEmpty else {
            return super.accessibilityAttributedString(for: range)
        }
        let result = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: range))
        // Replace back-to-front so each replacement's own range stays valid
        // relative to `range`'s start, independent of earlier replacements.
        for substitution in substitutions.sorted(by: { $0.range.location > $1.range.location }) {
            let localRange = NSRange(
                location: substitution.range.location - range.location,
                length: substitution.range.length
            )
            guard localRange.location >= 0, NSMaxRange(localRange) <= result.length else { continue }
            result.replaceCharacters(in: localRange, with: substitution.spokenText)
        }
        return result
    }
}

extension MarkdownAccessibleSpokenText.Labels {
    static let macOS = MarkdownAccessibleSpokenText.Labels(
        emptyImagePlaceholder: L("Image"),
        codeBlock: L("Code block"),
        languageCodeBlockFormat: L("%@ code block"),
        mermaidDiagramPlaceholder: L("Mermaid diagram"),
        mathFormula: L("Math formula"),
        tableSummaryFormat: L("Table, %1$d rows, %2$d columns"),
        tableRowFormat: L("Row %d"),
        tableEmptyCell: L("empty"),
        footnoteFormat: L("footnote %d")
    )
}

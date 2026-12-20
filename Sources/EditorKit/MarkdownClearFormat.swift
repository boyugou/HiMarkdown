import Foundation
import MarkdownCore

/// Removes inline Markdown markup from a selected range while preserving the
/// underlying text content. Block-level markup (headings, list markers,
/// blockquote markers, fenced code, etc.) is intentionally untouched — this
/// operates only on inline spans (strong, emphasis, strikethrough, code,
/// highlight, link, image) and the HTML `<u>` underline tag.
public enum MarkdownClearFormatter {
    /// Returns the replacement edit that strips inline markup from
    /// `selectedRange`, or nil if the selection is empty or nothing in the
    /// selection would change.
    /// - Parameter document: a parse of `text` to reuse. The caller passes the
    ///   editor's cached parse so clearing formatting on a large document does not
    ///   trigger a fresh whole-document parse; defaults to parsing `text` so the
    ///   helper stays usable standalone.
    public static func edit(
        text: String,
        selectedRange: NSRange,
        document: ParsedMarkdown? = nil
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              selectedRange.length > 0 else {
            return nil
        }

        let parsed = document ?? MarkdownParser().parse(text)

        // Collect non-overlapping span replacements that intersect the selection.
        // Spans are emitted in document order by the parser; if any nested spans
        // appear we keep only outermost (skip any whose sourceRange is contained
        // within the previously accepted span).
        var replacements: [(range: NSRange, replacement: String)] = []
        var lastAcceptedEnd = selectedRange.location

        for span in parsed.spans {
            let spanRange = span.sourceRange
            guard NSIntersectionRange(spanRange, selectedRange).length > 0 else {
                continue
            }
            guard spanRange.location >= selectedRange.location,
                  spanRange.location + spanRange.length <= selectedRange.location + selectedRange.length else {
                // Partial overlap with selection boundary — skip to keep edits safe.
                continue
            }
            guard spanRange.location >= lastAcceptedEnd else {
                // Nested inside an already-accepted outer span.
                continue
            }

            guard let replacement = replacementText(for: span, in: source) else {
                continue
            }
            replacements.append((spanRange, replacement))
            lastAcceptedEnd = spanRange.location + spanRange.length
        }

        // Build the cleaned selection content by splicing replacements end-to-end.
        let selectionText = source.substring(with: selectedRange) as NSString
        var rebuilt = ""
        var cursor = 0
        let base = selectedRange.location
        for (range, replacement) in replacements {
            let relativeStart = range.location - base
            if relativeStart > cursor {
                rebuilt += selectionText.substring(with: NSRange(location: cursor, length: relativeStart - cursor))
            }
            rebuilt += replacement
            cursor = relativeStart + range.length
        }
        if cursor < selectionText.length {
            rebuilt += selectionText.substring(with: NSRange(location: cursor, length: selectionText.length - cursor))
        }

        // No regex fallback for <u>…</u>: the parser exposes `.htmlUnderline`
        // spans (handled above), and a blind tag sweep also edited literal
        // `<u>` text the parser classified as plain content (escaped tags,
        // code-span interiors).
        if rebuilt == selectionText as String {
            return nil
        }

        let cleanedLength = (rebuilt as NSString).length
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: rebuilt,
            selectedRangeAfterEdit: NSRange(location: selectedRange.location, length: cleanedLength)
        )
    }

    private static func replacementText(for span: MarkdownSpan, in source: NSString) -> String? {
        switch span.kind {
        case .strong, .emphasis, .strongEmphasis, .code, .strikethrough, .highlight:
            return source.substring(with: span.contentRange)
        case .link:
            return source.substring(with: span.contentRange)
        case .image(let altText, _, _):
            return altText
        case .inlineMath, .subscriptText, .superscriptText:
            return source.substring(with: span.contentRange)
        case .htmlUnderline, .htmlInlineTag, .ruby:
            // Clearing ruby keeps BASE and drops the `<rt>READING</rt>`.
            return source.substring(with: span.contentRange)
        case .escape, .hardLineBreak, .footnoteReference, .emoji:
            return nil
        case .wikilink(_, let displayText):
            return displayText
        case .hashtag(let name):
            return name
        }
    }
}

import Foundation
import MarkdownCore
import MarkdownRender

/// Converts Hi Markdown source to HTML.
///
/// `htmlDocument(from:title:syntaxOptions:)` returns a standalone HTML5 document
/// with default inline styling. `htmlBody(from:syntaxOptions:)` returns the
/// `<body>`-level fragment only, useful for embedding inside an existing page
/// or for unit tests.
public enum MarkdownHTMLExporter {
    /// Caps recursive-render nesting (blockquotes/list items/footnote bodies
    /// re-enter `htmlBody`); past this the source is emitted as an escaped
    /// paragraph, so thousands of nested `> >` can't overflow the stack.
    static let maxRenderNestingDepth = 100

    public static func htmlBody(
        from source: String,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        nestingDepth: Int = 0
    ) -> String {
        guard nestingDepth <= maxRenderNestingDepth else {
            return "<p>\(escapeHTMLText(source))</p>"
        }
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        return htmlBody(from: source, parsed: parsed, syntaxOptions: syntaxOptions, nestingDepth: nestingDepth)
    }

    /// Renders the body from an already-parsed document, so a caller that holds
    /// a top-level parse (`htmlDocument`) reuses it instead of re-parsing. The
    /// recursive block renderers parse their own sub-source.
    public static func htmlBody(
        from source: String,
        parsed: ParsedMarkdown,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        nestingDepth: Int = 0
    ) -> String {
        renderBody(
            from: source,
            parsed: parsed,
            syntaxOptions: syntaxOptions,
            nestingDepth: nestingDepth,
            footnoteScope: MarkdownHTMLFootnoteScope(source: syntaxOptions.footnotes ? source : "")
        )
    }

    static func renderBody(
        from source: String, parsed: ParsedMarkdown, syntaxOptions: MarkdownSyntaxOptions,
        nestingDepth: Int, footnoteScope: MarkdownHTMLFootnoteScope, tablesScroll: Bool = false
    ) -> String {
        guard nestingDepth <= maxRenderNestingDepth else {
            return "<p>\(escapeHTMLText(source))</p>"
        }
        let parser = MarkdownParser(syntaxOptions: syntaxOptions)
        let sortedBlocks = parsed.blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
        // Cross-line emphasis spans (paired across a soft line break within one
        // paragraph) are absent from `parsed.spans` — the single-line regex pass
        // forbids `\n`. Merging them in lets `renderInline` over a contiguous
        // paragraph-run range pick them up as top-level spans.
        let spansByLocation = (parsed.spans + parser.multiLineEmphasisSpans(source, blocks: parsed.blocks))
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        let renderer = Renderer(
            source: source,
            spans: spansByLocation,
            syntaxOptions: syntaxOptions,
            nestingDepth: nestingDepth,
            footnoteScope: footnoteScope,
            tablesScroll: tablesScroll
        )
        let body = renderer.render(blocks: sortedBlocks)
        // Strip XML-illegal control characters (C0 except TAB/LF/CR) once at
        // the top level, matching the DOCX/EPUB emitters; browsers tolerate
        // them but validators flag the document. Source ranges are already
        // consumed by now, so the strip cannot desync offsets.
        return nestingDepth == 0 ? XMLTextSanitizer.removingXMLIllegalControls(body) : body
    }

    // MARK: - Renderer

    final class Renderer {
        let nsSource: NSString
        let spans: [MarkdownSpan]
        let syntaxOptions: MarkdownSyntaxOptions
        /// True while rendering the text of a link, where CommonMark forbids
        /// nested links: link/autolink spans render as their text, not `<a>`.
        let suppressLinks: Bool
        /// Recursive `htmlBody` depth (see `maxRenderNestingDepth`); call sites
        /// pass `nestingDepth + 1`.
        let nestingDepth: Int
        let footnoteScope: MarkdownHTMLFootnoteScope
        /// Puts each table in a box for the stylesheet of a page, in which a table wider than the
        /// screen scrolls. Without it the whole page gets as wide as the table, and a phone then
        /// shows all of the text smaller.
        let tablesScroll: Bool

        init(
            source: String,
            spans: [MarkdownSpan],
            syntaxOptions: MarkdownSyntaxOptions,
            suppressLinks: Bool = false,
            nestingDepth: Int = 0,
            footnoteScope: MarkdownHTMLFootnoteScope,
            tablesScroll: Bool = false
        ) {
            self.nsSource = source as NSString
            // Keep spans ordered by start location so `renderInline` can binary
            // search the window covering a block's range instead of scanning the
            // whole document per block.
            self.spans = spans.sorted { $0.sourceRange.location < $1.sourceRange.location }
            self.syntaxOptions = syntaxOptions
            self.suppressLinks = suppressLinks
            self.nestingDepth = nestingDepth
            self.footnoteScope = footnoteScope
            self.tablesScroll = tablesScroll
        }

        var footnoteBodies: [String: FootnoteBody] = [:]
        var headingSlugs: [Int: String] = [:]
        /// `sourceRange.location` → 1-based equation number for each display-math
        /// block, so exported equations carry the same `(n)` the editor draws.
        var equationNumberByLocation: [Int: Int] = [:]
        /// `\label{…}` key → equation number, for resolving inline `\ref`/`\eqref`.
        var equationNumbersByLabel: [String: Int] = [:]
        // `render(blocks:)` — the block-dispatch switch that drives `MarkdownHTMLTableRenderer`
        // for table blocks — lives in `MarkdownHTMLExporter+RenderBlocks.swift`.

        // `blockquoteInnerHTML` lives in `MarkdownHTMLExporter+RendererHelpers.swift`.

        // MARK: - Inline rendering

        // `stripCommonLeadingIndent` and `trimmingLeadingWhitespace` live in
        // `MarkdownHTMLExporter+RendererIndent.swift`.

        /// Renders the inline content of a block, substituting overlapping spans
        /// for HTML elements. Spans whose `sourceRange` is fully contained within
        /// `range` are rendered; nested spans are handled by recursively
        /// rendering inside the parent's `contentRange`.
        func renderInline(in range: NSRange, excluding: MarkdownSpan? = nil, isWholeBlock: Bool = false) -> String {
            // Exclude the span we are rendering the inside of: an autolink or
            // bare URL has `contentRange == sourceRange`, so without this it
            // would re-select itself and recurse until the stack overflows.
            // Spans contained in `range`, found by binary-searching the
            // location-sorted `spans` (see `spansContained`); scanning every
            // span per block made export O(blocks × spans).
            let containedSpans = spansContained(in: range, excluding: excluding)
            // Keep only top-level spans (not nested in another contained span),
            // via an O(n log n) sweep — a pairwise filter here made a paragraph
            // of thousands of sibling spans (`a*a*a*…`) render in quadratic time.
            let ordered = topLevelSpans(containedSpans)

            var output = ""
            var cursor = range.location
            let end = range.location + range.length

            for span in ordered {
                if span.sourceRange.location < cursor { continue }
                if span.sourceRange.location > cursor {
                    let literalRange = NSRange(location: cursor, length: span.sourceRange.location - cursor)
                    output += escapeHTMLText(safeSubstring(literalRange))
                }
                // A written `<br>` is kept. It can be all there is in a paragraph.
                if !isWholeBlock || !span.isBreakBehindLastText(of: range, in: nsSource)
                    || nsSource.character(at: span.sourceRange.location) == 0x3C {
                    output += renderSpan(span)
                }
                cursor = span.sourceRange.location + span.sourceRange.length
            }

            if cursor < end {
                let tailRange = NSRange(location: cursor, length: end - cursor)
                output += escapeHTMLText(safeSubstring(tailRange))
            }
            return output
        }

        func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
            inner.location >= outer.location &&
                (inner.location + inner.length) <= (outer.location + outer.length)
        }

        // `renderSpan` and `renderNestedContent` live in
        // `MarkdownHTMLExporter+RenderSpan.swift`.
    }
}

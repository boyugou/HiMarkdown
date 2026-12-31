import Foundation

public struct ParsedMarkdown: Equatable, Sendable {
    public let source: String
    public let blocks: [MarkdownBlock]
    public let spans: [MarkdownSpan]

    public init(source: String, blocks: [MarkdownBlock], spans: [MarkdownSpan]) {
        self.source = source
        self.blocks = blocks
        self.spans = spans
    }
}

/// Markdown pipe table column alignment derived from the separator row's colon markers.
/// `:---` left, `:---:` center, `---:` right, `---` (no colons) none.
public enum MarkdownColumnAlignment: Hashable, Sendable {
    case none
    case left
    case center
    case right
}

public struct MarkdownBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(level: Int)
        case quote
        case unorderedListItem
        case orderedListItem
        case taskListItem(isCompleted: Bool, isOrdered: Bool = false)
        case fencedCodeDelimiter
        case fencedCodeBlock(language: String?)
        case mathBlockDelimiter
        case mathBlock
        case indentedCodeBlock
        case thematicBreak
        case frontMatter
        case htmlComment
        /// A raw HTML block — consecutive lines opened by an allow-listed
        /// block-level tag (`<details>`, `<div>`, `<table>`, …) up to the next
        /// blank line. Emitted verbatim on HTML export; shown as source in the
        /// editor.
        case htmlBlock
        case referenceDefinition
        case tableOfContents
        case tableHeaderRow
        case tableSeparatorRow
        case tableDataRow
        case footnoteDefinition
        case alert(kind: AlertKind)
        case definitionTerm
        case definitionDescription
        case paragraph
        case blank
    }

    public enum AlertKind: String, Equatable, Sendable, CaseIterable {
        case note
        case tip
        case important
        case warning
        case caution
    }

    public let kind: Kind
    public let sourceRange: NSRange
    public let markupRange: NSRange?
    public let trailingMarkupRange: NSRange?
    public let contentRange: NSRange

    /// A heading with markers but no title in its source.
    public var isEmptyHeading: Bool {
        if case .heading = kind { return contentRange.length == 0 }
        return false
    }

    /// Setext heading markup occupies its own source line below the title.
    public var setextUnderlineRange: NSRange? {
        guard case .heading = kind, let markupRange,
              markupRange.location != NSNotFound, contentRange.location != NSNotFound,
              markupRange.location >= NSMaxRange(contentRange) else { return nil }
        return markupRange
    }

    /// Per-column alignment for table header and data rows, parsed from the
    /// table's separator row. `nil` for any non-table block. The array is
    /// indexed by visual column; rows with fewer cells than columns are
    /// clamped by consumers.
    public let columnAlignments: [MarkdownColumnAlignment]?

    /// The fenced code in this quote line or callout. It is source text, not Markdown.
    public let quotedCodeRanges: [NSRange]

    public init(
        kind: Kind,
        sourceRange: NSRange,
        markupRange: NSRange?,
        trailingMarkupRange: NSRange? = nil,
        contentRange: NSRange,
        columnAlignments: [MarkdownColumnAlignment]? = nil,
        quotedCodeRanges: [NSRange] = []
    ) {
        self.kind = kind
        self.sourceRange = sourceRange
        self.markupRange = markupRange
        self.trailingMarkupRange = trailingMarkupRange
        self.contentRange = contentRange
        self.columnAlignments = columnAlignments
        self.quotedCodeRanges = quotedCodeRanges
    }

    func withQuotedCode(_ ranges: [NSRange]) -> MarkdownBlock {
        MarkdownBlock(
            kind: kind,
            sourceRange: sourceRange,
            markupRange: markupRange,
            trailingMarkupRange: trailingMarkupRange,
            contentRange: contentRange,
            columnAlignments: columnAlignments,
            quotedCodeRanges: ranges
        )
    }

    /// The parts of this block that hold source text, not Markdown.
    package var literalRanges: [NSRange] {
        kind.containsLiteralSource ? [sourceRange] : quotedCodeRanges
    }
}

extension MarkdownBlock.Kind {
    var containsLiteralSource: Bool {
        switch self {
        case .fencedCodeBlock, .fencedCodeDelimiter, .indentedCodeBlock,
             .mathBlock, .mathBlockDelimiter, .frontMatter, .htmlComment, .htmlBlock:
            return true
        default:
            return false
        }
    }
}

extension ParsedMarkdown {
    /// A line may look like a heading or list inside code, HTML or metadata.
    /// Inspect the characters a structural deletion would actually remove.
    public func overlapsLiteralSource(_ range: NSRange) -> Bool {
        blocks.contains { $0.literalRanges.contains { NSIntersectionRange($0, range).length > 0 } }
            || spans.contains {
                ($0.kind == .code || $0.kind == .inlineMath) && NSIntersectionRange($0.sourceRange, range).length > 0
            }
    }
}

public struct MarkdownSpan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case strong
        case emphasis
        case strongEmphasis
        case code
        case strikethrough
        case link(destination: String, title: String?)
        case image(altText: String, destination: String, title: String?)
        case hardLineBreak
        case escape
        case highlight
        case footnoteReference(label: String)
        case inlineMath
        case subscriptText
        case superscriptText
        case htmlUnderline
        /// A paired inline HTML tag from a curated allow-list (`kbd`, `mark`,
        /// `sub`, `sup`, `ins`, `samp`). `tag` is the lowercased element name; the
        /// content between the tags is itself inline Markdown.
        case htmlInlineTag(tag: String)
        /// A `<ruby>BASE<rt>READING</rt></ruby>` annotation. `contentRange`
        /// covers BASE (the annotated text); `reading` is the furigana drawn
        /// above it when the markup is concealed.
        case ruby(reading: String)
        case wikilink(target: String, displayText: String)
        case hashtag(name: String)
        case emoji(name: String)

        /// Leaf inline constructs that bind tighter than emphasis (CommonMark:
        /// a code/math delimiter inside `**…**` is the inner span, not part of
        /// the emphasis), plus the decorated leaf spans with no
        /// nested-reapplication channel — strikethrough, highlight, sub/super
        /// script, inline HTML tags, escapes, images, footnote references, and emoji shortcodes. Dropping any of
        /// these for being inside an emphasis span would lose the construct
        /// entirely (`**~~x~~**` rendered literal tildes with no strike), so
        /// they all survive containment dedup and style inside the wrapper.
        /// Emphasis and the link family stay out: containment dedup drops
        /// them and the nested-emphasis / nested-link passes restyle them.
        public var bindsTighterThanEmphasis: Bool {
            switch self {
            case .code, .inlineMath, .strikethrough, .highlight,
                 .subscriptText, .superscriptText, .htmlUnderline, .htmlInlineTag, .ruby,
                 .escape, .image, .footnoteReference, .emoji, .hardLineBreak:
                return true
            default:
                return false
            }
        }

        /// The paired prose spans whose delimiters can be mispaired across a
        /// tighter-binding span boundary (code / inline math / link family): the
        /// emphasis family plus the decorated leaf pairs `==` highlight, `~`
        /// subscript, `^` superscript, and the inline HTML tags. The span-precedence filters
        /// (`removingProseOverlapping…`) drop any of these that straddle a
        /// tighter range. Distinct from the narrower nested-emphasis kind set,
        /// which omits highlight / sub / superscript.
        public var isPairedProseEmphasis: Bool {
            switch self {
            case .strong, .emphasis, .strongEmphasis, .strikethrough,
                 .highlight, .subscriptText, .superscriptText, .htmlUnderline, .htmlInlineTag:
                return true
            default:
                return false
            }
        }

        /// Constructs whose characters are ordinary ones in the address of a link.
        /// Code is left out: it is found before links.
        var isLiteralInAddresses: Bool {
            switch self {
            case .escape, .emoji, .inlineMath, .footnoteReference, .hardLineBreak, .ruby, .image: return true
            default: return isPairedProseEmphasis
            }
        }
    }

    public let kind: Kind
    public let sourceRange: NSRange
    public let openingMarkupRange: NSRange
    public let contentRange: NSRange
    public let closingMarkupRange: NSRange
    /// Replacement range for an inline link or image destination, including its angle brackets.
    public let linkDestinationRange: NSRange?

    /// In `[[Page|Label]]` the lexical opener is `[[`, but the first
    /// character a reader sees follows the target and the separator.
    public var concealedOpeningRange: NSRange {
        guard case .wikilink = kind, contentRange.location > NSMaxRange(openingMarkupRange) else {
            return openingMarkupRange
        }
        return NSRange(
            location: openingMarkupRange.location,
            length: contentRange.location - openingMarkupRange.location
        )
    }

    public init(
        kind: Kind,
        sourceRange: NSRange,
        openingMarkupRange: NSRange,
        contentRange: NSRange,
        closingMarkupRange: NSRange,
        linkDestinationRange: NSRange? = nil
    ) {
        self.kind = kind
        self.sourceRange = sourceRange
        self.openingMarkupRange = openingMarkupRange
        self.contentRange = contentRange
        self.closingMarkupRange = closingMarkupRange
        self.linkDestinationRange = linkDestinationRange
    }
}

public struct ReferenceDefinitions: Sendable {
    public var destinationsByLabel: [String: String] = [:]
    public var titlesByLabel: [String: String] = [:]
    public var sourceRanges: [NSRange] = []

    public init(
        destinationsByLabel: [String: String] = [:],
        titlesByLabel: [String: String] = [:],
        sourceRanges: [NSRange] = []
    ) {
        self.destinationsByLabel = destinationsByLabel
        self.titlesByLabel = titlesByLabel
        self.sourceRanges = sourceRanges
    }
}

public struct MarkdownParser {
    public let syntaxOptions: MarkdownSyntaxOptions

    public init(syntaxOptions: MarkdownSyntaxOptions = .default) {
        self.syntaxOptions = syntaxOptions
    }

    public func parse(_ source: String) -> ParsedMarkdown {
        let blocks = parseBlocks(source)
        return ParsedMarkdown(
            source: source,
            blocks: blocks,
            spans: parseSpans(source, blocks: blocks)
        )
    }

    /// Span-only parse for content that is known to be inline (no block-level
    /// structure). Skips `parseBlocks`, which is a meaningful fraction of the
    /// full parse cost. Used by `MarkdownHTMLExporter.renderInlineMarkdown`
    /// when called from table cells, alert bodies, heading content, link text,
    /// and the blockquote pure-prose fast-path — all of which are inline by
    /// construction.
    public func parseInlineSpans(_ source: String) -> [MarkdownSpan] {
        parseSpans(source, blocks: [])
    }

    /// `parseInlineSpans` together with the emphasis and the links inside other
    /// spans, in source order. An outer span comes before those inside it.
    public func parseAllInlineSpans(_ source: String) -> [MarkdownSpan] {
        let inline = scanInlineContent(source, blocks: [], includeNested: true)
        var spans = inline.primary
        for span in inline.nestedEmphasis + inline.nestedLinks
            where !spans.contains(where: { $0.sourceRange == span.sourceRange && $0.kind == span.kind }) {
            spans.append(span)
        }
        return MarkdownReparseWindowPlanner.sourceOrderedSpans(spans)
    }
}

public extension MarkdownBlock.Kind {
    /// Whether this block is one of the three pipe-table row kinds. Shared
    /// by the reparse planner and the table renderer's run collection.
    var isTableRowKind: Bool {
        switch self {
        case .tableHeaderRow, .tableSeparatorRow, .tableDataRow:
            return true
        default:
            return false
        }
    }
}

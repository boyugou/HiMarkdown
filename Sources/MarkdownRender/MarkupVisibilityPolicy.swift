import Foundation
import MarkdownCore
import PlatformKit

public enum MarkupVisibility: Equatable {
    case revealed
    case concealed
}

public enum MarkdownBlockRevealClass: Equatable {
    /// The rendered presentation remains authoritative even while the caret is
    /// inside the block. Inline source editing is handled by a dedicated block
    /// surface, overlay, or command path instead of revealing the whole body.
    case frozenPresentation
    /// The block's source is revealed while the caret or selection intersects
    /// the block. This is the default for plain Markdown structure.
    case caretScopedSource
}

public enum MarkdownBlockMarkupRevealClass: Equatable {
    /// Markup is part of the rendered identity and should stay hidden.
    case frozenMarkup
    /// Markup is useful while editing and should follow caret/selection focus.
    case caretScopedMarkup
}

public enum MarkdownSpanRevealClass: Equatable {
    /// Inline source delimiters appear only while the caret/selection overlaps
    /// that span.
    case localReveal
    /// Markup is meaningful while editing the containing line, even if the
    /// caret is not directly inside the marker range (hard line breaks and
    /// escaped punctuation).
    case lineScopedMarkup
}

public struct MarkupVisibilityPolicy {
    public let activeRanges: [NSRange]
    /// When true, the normally-frozen markup of simple blocks (heading `#`, list
    /// markers) reveals while the caret is on the line, for in-place source
    /// editing. Off by default — the rendered glyph is the identity.
    public var revealsSimpleBlockMarkupOnFocus: Bool = false
    private let literalTableCaret: Int?

    public init(activeRanges: [NSRange], revealsSimpleBlockMarkupOnFocus: Bool = false, literalTableCaret: Int? = nil) {
        self.activeRanges = activeRanges
        self.revealsSimpleBlockMarkupOnFocus = revealsSimpleBlockMarkupOnFocus
        self.literalTableCaret = literalTableCaret
    }

    /// Leave the prefix visible while starting a quote. An empty line
    /// continuing an established quote keeps the rendered layout.
    public func showsUncommittedQuoteMarker(
        _ block: MarkdownBlock,
        marker: MarkdownBlockquote.MarkerRun,
        in source: NSString,
        orderedBlocks: [MarkdownBlock]
    ) -> Bool {
        guard marker.isEmpty(on: block), isActive(block.sourceRange) else { return false }
        let start = block.sourceRange.location
        guard start > 0 else { return true }
        let previous = source.lineRange(for: NSRange(location: start - 1, length: 0)).location
        var lower = 0
        var upper = orderedBlocks.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if orderedBlocks[middle].sourceRange.location < previous { lower = middle + 1 }
            else { upper = middle }
        }
        // A raw quote-like prefix in a code or HTML block does not commit a
        // new quote on the next line.
        for preceding in orderedBlocks[lower...] {
            guard preceding.sourceRange.location == previous else { break }
            switch preceding.kind {
            case .quote, .alert:
                return MarkdownBlockquote.markerRun(atLineStart: previous, in: source).depth < marker.depth
            default:
                continue
            }
        }
        return true
    }

    public func visibility(for block: MarkdownBlock) -> MarkupVisibility {
        if revealClass(for: block) == .frozenPresentation {
            return .concealed
        }
        return isActive(block.sourceRange) ? .revealed : .concealed
    }

    /// Whether this block's markup glyphs (`#` for headings, `- [ ]` for task
    /// items) should appear as plain text.
    ///
    /// Frozen-render constructs keep their markup hidden even when the caret
    /// sits on the line — the presentation is the visual identity (heading
    /// style, checkbox glyph) and the source markers add no information
    /// beyond what the rendered form already conveys. Other block kinds
    /// (paragraph, blockquote, list, code) follow the caret-driven reveal
    /// model so the raw markers stay visible while editing.
    public func markupVisibility(for block: MarkdownBlock) -> MarkupVisibility {
        if case .alert = block.kind, let marker = block.markupRange {
            return alertMarkerVisibility(in: marker)
        }
        if markupRevealClass(for: block) == .frozenMarkup {
            return .concealed
        }
        return visibility(for: block)
    }

    public func revealClass(for block: MarkdownBlock) -> MarkdownBlockRevealClass {
        switch block.kind {
        case .alert:
            // Body editing preserves the callout. Only its marker reveals.
            return .frozenPresentation
        case .mathBlock, .thematicBreak:
            // A horizontal rule has no inline source worth editing — clicking it
            // should keep the rule drawn, not reveal the bare `---`/`***` and make
            // the line vanish. It is deleted by selecting and removing it, or via
            // Source Mode.
            return .frozenPresentation
        default:
            return .caretScopedSource
        }
    }

    public func markupRevealClass(for block: MarkdownBlock) -> MarkdownBlockMarkupRevealClass {
        switch block.kind {
        case .heading, .taskListItem, .unorderedListItem:
            // The bullet/heading glyph is the rendered identity; the literal
            // marker stays hidden even when the caret is on the line, so focusing
            // a bullet/heading never flips it back to raw source or shifts the
            // text — unless the user opts into revealing simple-block source.
            return revealsSimpleBlockMarkupOnFocus ? .caretScopedMarkup : .frozenMarkup
        case .fencedCodeDelimiter:
            // The ``` fence and its info string are edited through the panel's
            // bottom-right language picker, not inline, so the literal fence is a
            // frozen identity that never reveals on caret/click. Keeping it
            // concealed also stops a click near the panel edge from expanding the
            // collapsed fence line and jolting the code panel. Power users who opt
            // into revealing simple-block source still get it inline.
            return revealsSimpleBlockMarkupOnFocus ? .caretScopedMarkup : .frozenMarkup
        default:
            return .caretScopedMarkup
        }
    }

    /// At the end of a callout marker, the caret still edits that header line.
    func alertMarkerVisibility(in range: NSRange) -> MarkupVisibility {
        isActive(range) ? .revealed : .concealed
    }

    /// Inside a revealed expression the nested delimiters belong to the
    /// source being edited. Only an edge beside ordinary prose stays folded.
    package func resolvingInlineCaret(in spans: [MarkdownSpan], using index: MarkdownSourceRangeIndex?) -> Self {
        #if canImport(AppKit)
        guard activeRanges.count == 1, let caret = activeRanges.first,
              caret.length == 0, caret.location > 0 else { return self }
        let candidates = index?.candidateIndices(touching: caret) ?? spans.indices
        for i in candidates {
            let span = spans[i]
            if span.sourceRange.location >= caret.location { break }
            if NSMaxRange(span.sourceRange) > caret.location, Self.hasEditableBody(span) {
                var resolved = self
                resolved.isEditingInlineSource = true
                return resolved
            }
        }
        #endif
        return self
    }

    #if canImport(AppKit)
    private var isEditingInlineSource = false

    /// The two outside edges belong to the surrounding prose. Once inside,
    /// the user can edit the text and the literal delimiters. Empty pairs
    /// and graphics have no editable label to enter this way.
    public static func hasEditableBody(_ span: MarkdownSpan) -> Bool {
        guard span.contentRange.length > 0, span.openingMarkupRange.length > 0,
              span.closingMarkupRange.length > 0 else { return false }
        switch span.kind {
        case .strong, .emphasis, .strongEmphasis, .code, .strikethrough, .link, .wikilink,
             .highlight, .subscriptText, .superscriptText, .htmlUnderline, .htmlInlineTag:
            return true
        default:
            return false
        }
    }
    #endif

    public func visibility(for span: MarkdownSpan) -> MarkupVisibility {
        #if canImport(AppKit)
        if !isEditingInlineSource, Self.hasEditableBody(span) {
            return isActive(span.sourceRange, includingUpperBoundCaret: false, includingLowerBoundCaret: false)
                ? .revealed
                : .concealed
        }
        #endif
        return isActive(span.sourceRange) ? .revealed : .concealed
    }

    public func revealClass(for span: MarkdownSpan) -> MarkdownSpanRevealClass {
        switch span.kind {
        case .hardLineBreak, .escape:
            return .lineScopedMarkup
        default:
            return .localReveal
        }
    }

    public func visibility(for span: MarkdownSpan, in source: String) -> MarkupVisibility {
        switch revealClass(for: span) {
        case .localReveal:
            #if canImport(AppKit)
            // A link wrapped around an image has no visible label to step
            // into. Reveal its source at the edge, just like a bare image.
            if case .link = span.kind, span.contentRange.length >= 2,
               activeRanges.contains(where: {
                   $0
                       .length == 0 &&
                       ($0.location == span.sourceRange.location || $0.location == NSMaxRange(span.sourceRange))
               }) {
                let text = source as NSString
                let start = span.contentRange.location
                if start >= 0, start < text.length - 1,
                   text.character(at: start) == 0x21, text.character(at: start + 1) == 0x5B {
                    return .revealed
                }
            }
            #endif
            return visibility(for: span)
        case .lineScopedMarkup:
            if isActive(span.sourceRange) {
                return .revealed
            }

            return visibilityForLineScopedMarkup(at: span.sourceRange.location, before: span.sourceRange, in: source)
        }
    }

    private func visibilityForLineScopedMarkup(
        at location: Int,
        before range: NSRange,
        in source: String
    ) -> MarkupVisibility {
        // Find the line containing `location` with NSString.lineRange — an
        // O(line length) scan around the location — rather than building a
        // whole-document SourceLineIndex. The renderer's inline pass calls
        // this once per hard-line-break and per escape span; building a full
        // line index each time was O(document) per call and, on a 78 KB
        // document with dozens of such spans, cost ~1 s of cold-open (the
        // per-call index dominated `applyInlineStyles`).
        let ns = source as NSString
        guard location >= 0, location <= ns.length else {
            return .concealed
        }
        let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
        // Line-scoped markup reveals as the caret approaches it: the editable
        // region is the text from the line start up to the marker. A caret past
        // the marker (e.g. at end of line) leaves it concealed, matching the
        // "reveal in the approach zone" behavior the renderer tests pin down.
        let editableLineRange = NSRange(
            location: lineRange.location,
            length: max(0, range.location - lineRange.location)
        )
        guard editableLineRange.length > 0 else {
            return .concealed
        }
        return isActive(editableLineRange) ? .revealed : .concealed
    }

    /// Whether the caret/selection overlaps `range` — used to decide if a
    /// frozen-presentation construct (a whole table, fenced math, Mermaid)
    /// should reveal its source. Uses a HALF-OPEN test: a zero-length caret
    /// exactly at `range.upperBound` is NOT inside. That boundary is shared with
    /// whatever follows the block, so a click in the spacing gap just below the
    /// block (or a caret arriving from the next line) must not flip the rendered
    /// block back to raw source.
    public func isRangeActive(_ range: NSRange) -> Bool {
        isActive(range, includingUpperBoundCaret: false)
    }

    /// The position at the end of a display fence still edits that source line.
    public func isDisplayMathEditing(_ range: NSRange) -> Bool {
        isActive(range)
    }

    private func isActive(
        _ sourceRange: NSRange, includingUpperBoundCaret: Bool = true, includingLowerBoundCaret: Bool = true
    ) -> Bool {
        activeRanges.contains { activeRange in
            if activeRange.length == 0 {
                if !includingLowerBoundCaret, activeRange.location == sourceRange.location { return false }
                if NSLocationInRange(activeRange.location, sourceRange) { return true }
                return includingUpperBoundCaret && activeRange.location == sourceRange.upperBound
            }

            return NSIntersectionRange(activeRange, sourceRange).length > 0
        }
    }

    /// Whether `paragraph` is the paragraph an active range belongs to, using the
    /// same half-open rule for both focus-mode dimming and the active-line
    /// highlight so they never disagree about which paragraph the caret owns at a
    /// block boundary. A zero-length caret belongs to the half-open paragraph
    /// interval `[location, upperBound)` — or, for the final paragraph, a caret at
    /// the end of the document. A non-empty selection must overlap at least one
    /// character of the paragraph (so a selection ending exactly at a paragraph's
    /// start does not count toward it).
    public static func paragraphContainsActiveRange(
        _ activeRanges: [NSRange],
        paragraph: NSRange,
        documentLength: Int
    ) -> Bool {
        let paragraphEnd = paragraph.location + paragraph.length
        return activeRanges.contains { range in
            if range.length == 0 {
                if NSLocationInRange(range.location, paragraph) { return true }
                return range.location == paragraphEnd && paragraphEnd == documentLength
            }
            return NSIntersectionRange(range, paragraph).length > 0
        }
    }
}

private extension NSRange {
    var upperBound: Int {
        location + length
    }
}

public extension MarkupVisibilityPolicy {
    /// An exact partial selection needs visible source. Keep that presentation
    /// while its caret is editing the table, including the end of the last row.
    func showsLiteralTable(_ range: NSRange) -> Bool {
        if let literalTableCaret, (range.location...NSMaxRange(range)).contains(literalTableCaret) { return true }
        return activeRanges.contains { Self.isPartialSelection($0, of: range) }
    }

    static func isPartialSelection(_ selection: NSRange, of range: NSRange) -> Bool {
        let overlap = NSIntersectionRange(selection, range).length
        return overlap > 0 && overlap < range.length
    }
}

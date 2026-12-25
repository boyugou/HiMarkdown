import AppKit
import EditorKit

/// Where the caret sits relative to literal regions — code spans, code blocks,
/// and math — that change how typed punctuation behaves. Smart substitutions
/// (curly quotes, en/em dashes) are suppressed inside these regions, and quote
/// auto-pairing stays straight rather than deferring to the directional curly
/// quote it would produce in prose.
///
/// Each predicate has two forms: a runtime form backed by the last render
/// (textStorage attributes for code, the math-range index for math) so a key
/// press is O(log n) / O(1), accepting a one-keystroke-stale region; and a pure
/// `static` form over a parsed document so the contract is unit-testable without
/// an AppKit container or a live render.
extension MarkdownTextViewContainer {
    /// Whether `location` (or the character just before it) falls inside a math
    /// block, a math-block delimiter line, or an inline-math span. Backed by the
    /// per-render math-range index.
    func locationIsInMath(_ location: Int) -> Bool {
        lastRenderedMathRangeIndex?.contains(location: location) ?? false
    }

    /// Whether `location` sits in a fenced/indented code block or an inline code
    /// span. Backed by the rendered `.hiMarkdownCodeBlock` / `.hiMarkdownInlineCode`
    /// attributes; probes the character before the caret so typing at a span's
    /// trailing edge still counts as inside it.
    func caretIsInCodeContext(_ location: Int) -> Bool {
        guard let textStorage = textView.textStorage, textStorage.length > 0 else { return false }
        let probe = min(max(0, location - 1), textStorage.length - 1)
        return textStorage.attribute(.hiMarkdownCodeBlock, at: probe, effectiveRange: nil) != nil
            || textStorage.attribute(.hiMarkdownInlineCode, at: probe, effectiveRange: nil) != nil
    }

    /// Whether `location` sits in any literal region — code or math — where typed
    /// punctuation must stay literal.
    func caretIsInLiteralTypingContext(_ location: Int) -> Bool {
        caretIsInCodeContext(location) || locationIsInMath(location)
    }

    /// Whether the line at `location` can have a link. Letters that were just typed have
    /// no attributes before the next render, so what is written decides, and for
    /// indented code the start of the line.
    func lineTakesLinks(at location: Int) -> Bool {
        guard let textStorage = textView.textStorage else { return false }
        let source = textStorage.mutableString
        let start = source.lineRange(for: NSRange(location: location, length: 0)).location
        return !locationIsInLeadingFrontMatter(location)
            && !MarkdownBlockEditor.isInsideOpenFence(source: source, before: location)
            && !MarkdownBlockEditor.isInsideOpenMathBlock(source: source, before: location)
            && (start >= source.length
                || textStorage.attribute(.hiMarkdownCodeBlock, at: start, effectiveRange: nil) == nil)
    }

    /// Pure math-region test over a parsed document: true when `location` (or the
    /// character just before it) falls inside a math block, a math-block delimiter
    /// line, or an inline-math span.
    nonisolated static func locationIsInMath(_ location: Int, blocks: [MarkdownBlock], spans: [MarkdownSpan]) -> Bool {
        for block in blocks where block.kind == .mathBlock || block.kind == .mathBlockDelimiter {
            if rangeContains(block.sourceRange, location) { return true }
        }
        for span in spans where span.kind == .inlineMath {
            if rangeContains(span.sourceRange, location) { return true }
        }
        return false
    }

    /// Pure code-region test over a parsed document: true when `location` (or the
    /// character just before it) falls inside a fenced/indented code block or an
    /// inline code span.
    nonisolated static func locationIsInCode(_ location: Int, blocks: [MarkdownBlock], spans: [MarkdownSpan]) -> Bool {
        for block in blocks {
            switch block.kind {
            case .fencedCodeBlock, .fencedCodeDelimiter, .indentedCodeBlock:
                if rangeContains(block.sourceRange, location) { return true }
            default:
                if block.quotedCodeRanges.contains(where: { rangeContains($0, location) }) { return true }
            }
        }
        for span in spans where span.kind == .code {
            if rangeContains(span.sourceRange, location) { return true }
        }
        return false
    }

    /// Pure literal-region test over a parsed document: code or math.
    nonisolated static func locationIsInLiteralTypingContext(
        _ location: Int,
        blocks: [MarkdownBlock],
        spans: [MarkdownSpan]
    ) -> Bool {
        locationIsInCode(location, blocks: blocks, spans: spans)
            || locationIsInMath(location, blocks: blocks, spans: spans)
    }

    private nonisolated static func rangeContains(_ range: NSRange, _ location: Int) -> Bool {
        NSLocationInRange(location, range) || (location > 0 && NSLocationInRange(location - 1, range))
    }
}

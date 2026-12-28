import Foundation
import MarkdownCore
import MarkdownRender

/// A formatting command as a person names it, independent of the menu,
/// toolbar or shortcut that sends it.
public enum MarkdownFormatCommand: Hashable, Sendable {
    case bold, italic, inlineCode, strikethrough, highlight, underline, inlineMath
    case link, image, comment, footnote
    case heading, list, quote, codeBlock, mathBlock, thematicBreak, table

    public init(_ style: MarkdownInlineStyle) {
        switch style {
        case .strong: self = .bold
        case .emphasis: self = .italic
        case .code: self = .inlineCode
        case .strikethrough: self = .strikethrough
        case .highlight: self = .highlight
        case .inlineMath: self = .inlineMath
        }
    }
}

/// Decides where a command can produce the formatting it advertises. Code,
/// math, metadata and raw HTML keep their characters literally, so a prose
/// command there would only add stray symbols to the file.
public struct MarkdownFormatAvailability: Equatable, Sendable {
    private enum Region { case prose, math, comment, literal }

    private let region: Region
    private let enclosesEveryBlock: Bool
    private let hasSelection: Bool

    /// Nil for a selection that does not belong to `source`.
    public init?(
        selection: NSRange, source: NSString, sourceOrderedBlocks blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex? = nil
    ) {
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return nil }
        let lines = source.lineRange(for: selection)
        // The empty line after a final newline has no character to index.
        let probe = lines.length > 0 ? lines : NSRange(location: max(0, lines.location - 1), length: 0)
        let candidates = blockIndex?.candidateIndices(touching: probe) ?? blocks.indices
        var region = Region.prose
        var enclosesEveryBlock = true
        for index in candidates {
            let block = blocks[index]
            guard let kind = Self.literalRegion(block.kind), Self.covers(block, lines: lines, source: source)
            else { continue }
            region = region == .prose || region == kind ? kind : .literal
            if lines.location > block.sourceRange.location || NSMaxRange(lines) < NSMaxRange(block.sourceRange) {
                enclosesEveryBlock = false
            }
        }
        if region == .prose, MarkdownBlockquote.markerRun(atLineStart: lines.location, in: source).depth > 0,
           MarkdownFencedCodePaste.containsQuotedCode(
               at: selection.location, source: source, sourceOrderedBlocks: blocks
           ) {
            region = .literal
            enclosesEveryBlock = false
        }
        self.region = region
        // Neither matters in prose, and equal values let menus skip an update.
        self.enclosesEveryBlock = region == .prose || enclosesEveryBlock
        hasSelection = region != .prose && selection.length > 0
    }

    /// Whether the lines hold Markdown text instead of code, math, metadata or raw HTML.
    public var isProse: Bool { region == .prose }

    public func allows(_ command: MarkdownFormatCommand) -> Bool {
        switch (command, region) {
        case (_, .prose): true
        // LaTeX has its own bold, italic, strike and underline commands.
        case (.bold, .math), (.italic, .math), (.strikethrough, .math), (.underline, .math): true
        // Quoting a whole block keeps it intact inside the quote.
        case (.quote, _): enclosesEveryBlock
        // With the block's contents selected, the command removes its fences.
        case (.codeBlock, .literal), (.mathBlock, .math), (.comment, .comment): hasSelection
        default: false
        }
    }

    private static func literalRegion(_ kind: MarkdownBlock.Kind) -> Region? {
        switch kind {
        case .fencedCodeBlock, .fencedCodeDelimiter, .indentedCodeBlock, .frontMatter, .htmlBlock:
            .literal
        case .htmlComment:
            .comment
        case .mathBlock, .mathBlockDelimiter:
            .math
        default:
            nil
        }
    }

    private static func covers(_ block: MarkdownBlock, lines: NSRange, source: NSString) -> Bool {
        if NSIntersectionRange(block.sourceRange, lines).length > 0 { return true }
        // An unclosed fence still owns the empty line a person is typing on.
        // Its range ends with or without the line break in front of that line.
        guard lines.length == 0, lines.location == source.length, lines.location > 0,
              block.trailingMarkupRange == nil else { return false }
        let above = source.lineRange(for: NSRange(location: lines.location - 1, length: 0))
        guard NSMaxRange(block.sourceRange) >= NSMaxRange(MarkdownBlockEditor.lineContentRange(
            in: source,
            lineRange: above
        ))
        else { return false }
        switch block.kind {
        case .fencedCodeBlock, .mathBlock: return true
        default: return false
        }
    }
}

import MarkdownCore
import PlatformKit

/// Reads the blocks of a document as the parts of a page: what each one is, and what stands above
/// it. It looks at the source only, never at styles, which a partial render has for a few lines.
final class MarkdownPageReader {
    typealias Role = MarkdownPageRhythm.Role

    private let blocks: [MarkdownBlock]
    private let source: NSString
    private let renderer: MarkdownAttributeRenderer
    private var lists: MarkdownListIndent.DepthResolver
    private var continuesFootnote: [Int: Bool] = [:]
    private var describesTerm: [Int: Bool] = [:]
    private var firstCodeLine: [Int: Int] = [:]

    init(blocks: [MarkdownBlock], source: NSString, renderer: MarkdownAttributeRenderer) {
        self.blocks = blocks
        self.source = source
        self.renderer = renderer
        lists = MarkdownListIndent.DepthResolver(source: source)
    }

    /// The space above a block that follows another one without an empty line.
    func gap(aboveBlockAt index: Int, rhythm: MarkdownPageRhythm) -> CGFloat {
        guard enclosing(index) == nil, !blocks[index].startsWithinLine(of: source),
              let role = role(of: index), let above = visibleBlock(above: index),
              !above.acrossEmptyLine, !isOnePanel(above.index, index),
              let roleAbove = self.role(of: above.index) else { return 0 }
        return rhythm.gap(from: roleAbove, to: role, acrossEmptyLine: false)
    }

    /// The height of a blank line that is the gap between two blocks. The first of several blank
    /// lines is. The others stay lines of text, so that the page shows how many there are.
    func height(ofBlankLineAt index: Int, rhythm: MarkdownPageRhythm) -> CGFloat? {
        guard index > 0, blocks[index - 1].kind != .blank, enclosing(index) == nil,
              !isInsideIndentedCode(index), let above = visibleBlock(above: index),
              let roleAbove = role(of: above.index) else { return nil }
        return rhythm.gap(from: roleAbove, to: role(below: index), acrossEmptyLine: true)
    }

    /// The space above text typed on the empty line at the end of the document.
    func gapAboveLastLine(rhythm: MarkdownPageRhythm) -> CGFloat {
        let isBlock = blocks.last.map { $0.kind == .blank && $0.sourceRange.location == source.length } ?? false
        guard let above = visibleBlock(above: isBlock ? blocks.count - 1 : blocks.count), !above.acrossEmptyLine,
              let roleAbove = role(of: above.index) else { return 0 }
        return rhythm.gap(from: roleAbove, to: .text(inItem: false), acrossEmptyLine: false)
    }

    /// Whether the blank line at `index` stands between two lines of one indented code block.
    func isInsideIndentedCode(_ index: Int) -> Bool {
        let neighbors = indentedCode(besideLineAt: index)
        return neighbors.above && neighbors.below
    }

    /// Whether indented code stands above and below the line at `index`, blank lines aside.
    func indentedCode(besideLineAt index: Int) -> (above: Bool, below: Bool) {
        func isCode(_ step: Int) -> Bool {
            var candidate = index + step
            while blocks.indices.contains(candidate), blocks[candidate].kind == .blank { candidate += step }
            return blocks.indices.contains(candidate) && blocks[candidate].kind == .indentedCodeBlock
                && !isFootnoteText(candidate)
        }
        return (isCode(-1), isCode(1))
    }

    /// The first line of the indented code that the line at `index` belongs to. It says where all
    /// of the code stands: a line further down can look like a list item.
    func firstLine(ofIndentedCodeAt index: Int) -> Int {
        var walked = [index]
        var first = index
        var candidate = index - 1
        search: while candidate >= 0 {
            if let known = firstCodeLine[candidate] {
                first = known
                break
            }
            switch blocks[candidate].kind {
            case .indentedCodeBlock:
                first = candidate
                walked.append(candidate)
            case .blank: break
            default: break search
            }
            candidate -= 1
        }
        for line in walked { firstCodeLine[line] = first }
        return first
    }

    /// An indented line below a footnote is the footnote's text, not code.
    func isFootnoteText(_ index: Int) -> Bool {
        var walked: [Int] = []
        var candidate = index
        var result = false
        search: while candidate >= 0 {
            if let known = continuesFootnote[candidate] {
                result = known
                break
            }
            switch blocks[candidate].kind {
            case .indentedCodeBlock: walked.append(candidate)
            case .blank: break
            case .footnoteDefinition:
                result = true
                break search
            default: break search
            }
            candidate -= 1
        }
        for line in walked { continuesFootnote[line] = result }
        return result
    }

    /// Whether the block at `index` starts its line with spaces.
    func startsIndented(_ index: Int) -> Bool {
        let range = blocks[index].sourceRange
        return range.length > 0 && [0x20, 0x09].contains(source.character(at: range.location))
            && !blocks[index].startsWithinLine(of: source)
    }

    /// Whether an indented paragraph belongs to the description above it.
    func continuesDescription(_ index: Int) -> Bool {
        var walked = [index]
        var candidate = index - 1
        var result = false
        search: while candidate >= 0 {
            if let known = describesTerm[candidate] {
                result = known
                break
            }
            switch blocks[candidate].kind {
            case .definitionDescription:
                result = true
                break search
            case .blank: break
            case .paragraph where startsIndented(candidate): walked.append(candidate)
            default: break search
            }
            candidate -= 1
        }
        for line in walked { describesTerm[line] = result }
        return result
    }

    /// At the end of the document, and before one more blank line, the next text will be typed.
    private func role(below index: Int) -> Role {
        var candidate = index + 1
        while candidate < blocks.count, blocks[candidate].kind != .blank {
            if let role = role(of: candidate) { return role }
            candidate += 1
        }
        return .text(inItem: false)
    }

    private func visibleBlock(above index: Int) -> (index: Int, acrossEmptyLine: Bool)? {
        var candidate = index - 1
        var acrossEmptyLine = false
        while candidate >= 0 {
            // The last line of code with empty lines in it is its fence, which leads to the block.
            // An empty line met here is therefore one between two blocks.
            if blocks[candidate].kind == .blank {
                acrossEmptyLine = true
            } else {
                candidate = enclosing(candidate) ?? candidate
                if role(of: candidate) != nil { return (candidate, acrossEmptyLine) }
            }
            candidate -= 1
        }
        return nil
    }

    /// The block that contains the one at `index`: a callout with a comment in it, or code with an
    /// empty line in it.
    private func enclosing(_ index: Int) -> Int? {
        let start = blocks[index].sourceRange.location
        let end = NSMaxRange(blocks[index].sourceRange)
        var candidate = index - 1
        while candidate >= 0 {
            let range = blocks[candidate].sourceRange
            // Fenced code behind a list marker starts in the line of the item and goes on below it.
            if NSMaxRange(range) > start {
                return range.location < start && NSMaxRange(range) >= end ? candidate : nil
            }
            switch blocks[candidate].kind {
            case .htmlComment, .blank, .fencedCodeDelimiter, .mathBlockDelimiter: candidate -= 1
            default: return nil
            }
        }
        return nil
    }

    /// Whether two adjacent blocks are lines of one quote, one table or one piece of code.
    private func isOnePanel(_ above: Int, _ below: Int) -> Bool {
        switch (blocks[above].kind, blocks[below].kind) {
        case (.quote, .quote), (.indentedCodeBlock, .indentedCodeBlock): true
        case (.tableHeaderRow, .tableSeparatorRow), (.tableSeparatorRow, .tableDataRow),
             (.tableDataRow, .tableDataRow): true
        default: false
        }
    }

    /// Nil for a fence, which is a part of its block.
    private func role(of index: Int) -> Role? {
        let block = blocks[index]
        switch block.kind {
        case .fencedCodeDelimiter, .mathBlockDelimiter, .blank:
            return nil
        case .heading(let level):
            return block.hasHeadingSize(in: source) ? .heading(level: level) : .text(inItem: false)
        case .unorderedListItem, .orderedListItem:
            return renderer.listMarkerIsCommitted(block, source: source) ? .item : .text(inItem: false)
        case .taskListItem:
            return .item
        case .definitionDescription:
            return .description
        case .paragraph:
            return isPicture(block.sourceRange) ? .panel : .text(inItem: isInItem(index))
        case .definitionTerm, .tableOfContents:
            return .text(inItem: false)
        case .indentedCodeBlock:
            return isFootnoteText(index) ? .text(inItem: true) : .panel
        case .footnoteDefinition, .referenceDefinition, .htmlComment:
            return .note
        case .htmlBlock:
            return role(ofHTML: block.sourceRange)
        case .thematicBreak:
            return .rule
        case .quote:
            return .quote
        case .alert, .fencedCodeBlock, .mathBlock, .frontMatter,
             .tableHeaderRow, .tableSeparatorRow, .tableDataRow:
            return .panel
        }
    }

    private func isInItem(_ index: Int) -> Bool {
        guard startsIndented(index) else { return false }
        return lists.enclosure(ofLineAt: blocks[index].sourceRange.location, continuesText: true) != nil
            || continuesDescription(index)
    }

    /// Whether a paragraph is one picture and nothing else. The picture may still be loading.
    private func isPicture(_ line: NSRange) -> Bool {
        guard line.length > 4, source.range(of: "![", range: line).location != NSNotFound else { return false }
        let text = source.substring(with: line).trimmingCharacters(in: .whitespaces)
        return (text.hasPrefix("![") || text.hasPrefix("[![")) && (text.hasSuffix(")") || text.hasSuffix("]"))
            && !text.contains(") ")
    }

    private func role(ofHTML range: NSRange) -> Role {
        let line = source.lineRange(for: NSRange(location: range.location, length: 0))
        switch renderer.structuralHTMLTag(ofLine: source.substring(with: NSIntersectionRange(line, range))) {
        case .closing: return renderer.showsText(behindClosingTagIn: range, source: source)
            ? .text(inItem: false)
            : .hidden
        case .opening: return .text(inItem: false)
        case nil: return MarkdownHTMLImageTag.parse(source.substring(with: range)) == nil ? .note : .panel
        }
    }
}

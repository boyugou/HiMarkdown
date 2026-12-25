import Foundation
import MarkdownCore

/// Tells whether a person writes natural language at the caret. A phone
/// keyboard capitalizes, corrects and replaces what it takes for words, which
/// would damage code, math, addresses, tags and metadata.
///
/// The text on the line decides, not the parsed spans: help has to stop while
/// a code span or an address is still being typed and nothing closes it yet.
public enum MarkdownProseContext {
    public static func isProse(
        at caret: Int, source: NSString, sourceOrderedBlocks blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex? = nil
    ) -> Bool {
        let selection = NSRange(location: caret, length: 0)
        guard let availability = MarkdownFormatAvailability(
            selection: selection, source: source, sourceOrderedBlocks: blocks, blockIndex: blockIndex
        ), availability.isProse else { return false }
        for index in blockIndex?.candidateIndices(touching: selection) ?? blocks.indices {
            switch blocks[index].kind {
            // On its last line, the caret at the end still belongs to the block.
            case .referenceDefinition, .tableSeparatorRow:
                let line = source.lineRange(for: selection)
                if NSIntersectionRange(line, blocks[index].sourceRange).length > 0 { return false }
            default: break
            }
        }
        let start = source.lineRange(for: selection).location
        guard !isInOpenFrontMatter(lineStart: start, source: source) else { return false }
        return isProse(after: source.substring(with: NSRange(location: start, length: caret - start)))
    }

    /// Whether the caret stands behind the markers of a list item, a heading or
    /// a quote, or in the first word there. A sentence starts there, which a
    /// keyboard that knows nothing of Markdown does not see behind `- `.
    public static func startsMarkedText(at caret: Int, in source: NSString) -> Bool {
        guard caret >= 0, caret <= source.length else { return false }
        let line = MarkdownStyledLine(in: source, at: caret)
        guard line.list != nil || line.heading != nil || line.quoteDepth > 0 else { return false }
        let start = line.heading.map { NSMaxRange($0.marker) } ?? line.textStart
        guard caret >= start else { return false }
        return !source.substring(with: NSRange(location: start, length: caret - start)).contains(where: \.isWhitespace)
    }

    /// `text` is what stands before the caret in a paragraph or a table cell.
    public static func isProse(after text: String) -> Bool {
        !endsInLiteral(text) && !endsInSymbol(text)
    }

    /// Whether code, a formula, a tag or an address is open at the end of `text`.
    static func endsInLiteral(_ text: String) -> Bool {
        var scanner = LiteralScanner(units: Array(text.utf16))
        return scanner.endsInLiteral()
    }

    /// The same for what stands on the line in front of `location`. A link by name that
    /// nobody has closed does not count.
    static func isLiteral(before location: Int, in source: NSString) -> Bool {
        let start = source.lineRange(for: NSRange(location: location, length: 0)).location
        let line = source.substring(with: NSRange(location: start, length: location - start))
        var scanner = LiteralScanner(units: Array(line.utf16), skipsOpenLabels: true)
        return scanner.endsInLiteral()
    }

    /// Metadata at the top of a file is not front matter to the parser until
    /// its closing line exists, but its keys are already being typed.
    private static func isInOpenFrontMatter(lineStart: Int, source: NSString) -> Bool {
        guard lineStart > 0 else { return false }
        let first = source.lineRange(for: NSRange(location: 0, length: 0))
        let opener = source.substring(with: first).trimmingCharacters(in: .whitespacesAndNewlines)
        guard opener == "---" || opener == "+++", first.length < 8 else { return false }
        var cursor = NSMaxRange(first)
        while cursor < lineStart {
            let range = source.lineRange(for: NSRange(location: cursor, length: 0))
            let line = source.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || MarkdownFrontMatter.closes(opener: opener, line: line) { return false }
            cursor = NSMaxRange(range)
        }
        return true
    }

    /// The word being typed is a tag, an address, a command or a shortcode.
    private static func endsInSymbol(_ text: String) -> Bool {
        let start = text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        let word = text[start...].drop { "([{*_~=\"'“‘".contains($0) }
        guard let first = word.first, let second = word.dropFirst().first else { return false }
        if word.contains("://") || word.lowercased().hasPrefix("www.") { return true }
        // A closed shortcode or a sentence's own mark ends the symbol.
        let endsWord = word.last.map { !$0.isLetter && !$0.isNumber && !"_-/+".contains($0) } ?? true
        return !endsWord && "#\\:@".contains(first) && (second.isLetter || second.isNumber)
    }
}

/// Walks the source in front of the caret and skips every literal construct
/// that is complete there. Whatever is left open encloses the caret.
private struct LiteralScanner {
    let units: [UInt16]
    let skipsOpenLabels: Bool
    private var index = 0

    init(units: [UInt16], skipsOpenLabels: Bool = false) {
        (self.units, self.skipsOpenLabels) = (units, skipsOpenLabels)
    }

    private static func code(_ scalar: Unicode.Scalar) -> UInt16 { UInt16(scalar.value) }
    private static let backslash = code("\\"), tick = code("`"), dollar = code("$"), less = code("<")
    private static let open = code("["), close = code("]"), bang = code("!"), caret = code("^")

    mutating func endsInLiteral() -> Bool {
        while index < units.count {
            switch units[index] {
            case Self.backslash: index += 2
            case Self.tick: guard skipCode() else { return true }
            case Self.dollar: guard skipMath() else { return true }
            case Self.less: guard skipTag() else { return true }
            case Self.open: guard skipLabel() else { return true }
            case Self.close: guard skipDestination() else { return true }
            default: index += 1
            }
        }
        return false
    }

    private func run(of unit: UInt16, at start: Int) -> Int {
        var end = start
        while end < units.count, units[end] == unit { end += 1 }
        return end - start
    }

    private func isLetter(at position: Int) -> Bool {
        guard units.indices.contains(position), let scalar = Unicode.Scalar(units[position]) else { return false }
        return scalar.isASCII && scalar.properties.isAlphabetic
    }

    /// Finds `text` at or after the current position, ignoring escaped characters.
    private func location(of text: String, from start: Int) -> Int? {
        let target = Array(text.utf16)
        var position = start
        while position + target.count <= units.count {
            if units[position] == Self.backslash, target.first != Self.backslash { position += 2; continue }
            if units[position..<(position + target.count)].elementsEqual(target) { return position }
            position += 1
        }
        return nil
    }

    private mutating func skipCode() -> Bool {
        let length = run(of: Self.tick, at: index)
        var position = index + length
        while position < units.count {
            guard units[position] == Self.tick else { position += 1; continue }
            let candidate = run(of: Self.tick, at: position)
            position += candidate
            if candidate == length { index = position; return true }
        }
        return false
    }

    private mutating func skipMath() -> Bool {
        let length = min(2, run(of: Self.dollar, at: index))
        let content = index + length
        if let end = location(of: String(repeating: "$", count: length), from: content) {
            index = end + length
            return true
        }
        // A price stays prose. So does a lone sign with nothing after it yet.
        guard length == 1 else { return false }
        let startsFormula = content < units.count && units[content] > 0x20
            && !(0x30...0x39).contains(units[content])
        index = content
        return !startsFormula
    }

    /// Element content is prose except where the element shows literal text.
    private static let literalElements: Set<String> = ["code", "kbd", "samp", "var", "pre", "script", "style"]

    private mutating func skipTag() -> Bool {
        let next = index + 1
        guard isLetter(at: next) || (next < units.count && [Self.code("/"), Self.bang].contains(units[next])) else {
            index = next
            return true
        }
        let isComment = next + 2 < units.count && units[next] == Self.bang && units[next + 1] == Self.code("-")
        let ending = isComment ? "-->" : ">"
        guard let end = location(of: ending, from: next) else { return false }
        var nameEnd = next
        while isLetter(at: nameEnd) { nameEnd += 1 }
        let name = String(decoding: units[next..<nameEnd], as: UTF16.self).lowercased()
        index = end + ending.utf16.count
        guard Self.literalElements.contains(name) else { return true }
        guard let closing = location(of: "</\(name)", from: index) else { return false }
        index = closing
        return true
    }

    /// Wikilinks, footnotes and callout names. An ordinary link label is prose.
    private mutating func skipLabel() -> Bool {
        let next = index + 1
        let isWikilink = next < units.count && units[next] == Self.open
        let isName = next < units
            .count && (units[next] == Self.caret || units[next] == Self.bang && isLetter(at: next + 1))
        guard isWikilink || isName else { index = next; return true }
        let ending = isWikilink ? "]]" : "]"
        guard let end = location(of: ending, from: next + 1) else {
            index = next
            return skipsOpenLabels
        }
        index = end + ending.utf16.count
        return true
    }

    private mutating func skipDestination() -> Bool {
        let next = index + 1
        guard next < units.count, units[next] == Self.code("(") || units[next] == Self.open else {
            index = next
            return true
        }
        let opener = units[next]
        let closer = opener == Self.open ? Self.close : Self.code(")")
        var depth = 0
        var position = next
        while position < units.count {
            if units[position] == Self.backslash { position += 2; continue }
            if units[position] == opener { depth += 1 }
            if units[position] == closer { depth -= 1 }
            position += 1
            if depth == 0 { index = position; return true }
        }
        return false
    }
}

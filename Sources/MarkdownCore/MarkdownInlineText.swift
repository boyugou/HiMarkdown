import Foundation

/// The words a reader sees in one line of inline Markdown, for places that
/// repeat a heading as plain text: the outline, a table of contents, a file name.
public enum MarkdownInlineText {
    private static let markup = Set("*_~=^`[]!<>$\\".utf8)
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 2000
        return cache
    }()

    /// Removes delimiters and link addresses. Characters that only look like
    /// markup stay, so `snake_case` and `5 * 3` read as they were written.
    public static func visible(in line: String) -> String {
        guard line.utf8.contains(where: markup.contains) else { return line }
        if let known = cache.object(forKey: line as NSString) { return known as String }
        let text = parse(line)
        cache.setObject(text as NSString, forKey: line as NSString)
        return text
    }

    private static func parse(_ line: String) -> String {
        // A heading prefix keeps the line from being read as a list or a quote.
        let source = "# " + line
        let parser = MarkdownParser()
        let parsed = parser.parse(source)
        let spans = parsed.spans
            + parser.nestedEmphasisSpans(source, blocks: parsed.blocks)
            + parser.nestedLinkSpans(source, blocks: parsed.blocks)
        var hidden = IndexSet(integersIn: 0..<2)
        var literal = IndexSet()
        for span in spans {
            for range in [span.concealedOpeningRange, span.closingMarkupRange] where range.length > 0 {
                hidden.insert(integersIn: range.location..<NSMaxRange(range))
            }
            if span.kind == .code || span.kind == .inlineMath {
                literal.insert(integersIn: span.contentRange.location..<NSMaxRange(span.contentRange))
            }
        }
        let characters = Array(source.utf16)
        var visible: [UInt16] = []
        visible.reserveCapacity(characters.count)
        var index = 0
        while index < characters.count {
            defer { index += 1 }
            guard !hidden.contains(index) else { continue }
            if characters[index] == 0x5C, !literal.contains(index), index + 1 < characters.count,
               isPunctuation(characters[index + 1]) {
                index += 1
            }
            visible.append(characters[index])
        }
        return String(decoding: visible, as: UTF16.self)
    }

    private static func isPunctuation(_ character: UInt16) -> Bool {
        switch character {
        case 0x21...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0x7E: true
        default: false
        }
    }
}

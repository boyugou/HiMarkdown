import Foundation
import MarkdownCore

/// The link by name that somebody writes at the caret: `[[Bud` or `[[Budget#Fo`.
public struct MarkdownWikilinkDraft: Equatable, Sendable {
    /// The page whose heading is written, empty for the same document. Nil while the page itself is written.
    public let page: String?
    /// What is written of the name, up to the caret.
    public let query: String
    /// The text between the brackets starts here.
    public let location: Int

    /// What a chosen name replaces: up to the caret, or all of the name if the link is closed.
    private let nameRange: NSRange
    /// Where the brackets are that close the link.
    private let closing: Int?

    public init?(in source: NSString, caret: Int) {
        guard caret >= 2, caret <= source.length else { return nil }
        var start = caret
        while true {
            // A name is never this long. The line can be.
            guard start > 0, caret - start < 1_000 else { return nil }
            let character = source.character(at: start - 1)
            if character == Self.open { break }
            guard !Self.endsName(character), character != Self.close else { return nil }
            start -= 1
        }
        guard start >= 2, source.character(at: start - 2) == Self.open else { return nil }
        var backslashes = 0
        while start - 3 - backslashes >= 0, source.character(at: start - 3 - backslashes) == 0x5C { backslashes += 1 }
        guard backslashes.isMultiple(of: 2), !MarkdownProseContext.isLiteral(before: start - 2, in: source)
        else { return nil }

        var end = caret, nameEnd: Int?, headingEnd: Int?, closing: Int?
        while end < source.length, end - caret < 1_000 {
            let character = source.character(at: end)
            if character == Self.close {
                if end + 1 < source.length, source.character(at: end + 1) == Self.close { closing = end }
                break
            }
            guard character != Self.open, !Self.endsLine(character) else { break }
            if character == Self.hash { nameEnd = nameEnd ?? end }
            if character == Self.bar, headingEnd == nil {
                // In a table the line before the label has a backslash.
                headingEnd = end > caret && source.character(at: end - 1) == 0x5C ? end - 1 : end
            }
            end += 1
        }
        let typed = source.substring(with: NSRange(location: start, length: caret - start)) as NSString
        let mark = typed.range(of: "#", options: .backwards).location
        let first = typed.range(of: "#").location
        let nameStart = mark == NSNotFound ? start : start + mark + 1
        page = first == NSNotFound ? nil : typed.substring(to: first).trimmingCharacters(in: .whitespaces)
        query = typed.substring(from: nameStart - start).trimmingCharacters(in: .whitespaces)
        location = start
        self.closing = closing
        let last = min(headingEnd ?? .max, page == nil ? nameEnd ?? .max : .max, closing ?? .max)
        nameRange = NSRange(location: nameStart, length: (closing == nil ? caret : last) - nameStart)
    }

    private init(page: String?, query: String, location: Int, nameRange: NSRange, closing: Int?) {
        (self.page, self.query, self.location) = (page, query, location)
        (self.nameRange, self.closing) = (nameRange, closing)
    }

    /// The same text read as the name of a page, as in `[[C#`.
    public func asPage(in source: NSString, caret: Int) -> Self {
        let typed = source.substring(with: NSRange(location: location, length: caret - location))
        return Self(
            page: nil, query: typed.trimmingCharacters(in: .whitespaces), location: location,
            nameRange: NSRange(location: location, length: NSMaxRange(nameRange) - location), closing: closing
        )
    }

    /// Writes the chosen name, closes the link and puts the caret behind it. A label stays.
    public func edit(choosing name: String) -> MarkdownInlineEdit {
        let change = (name as NSString).length - nameRange.length
        return MarkdownInlineEdit(
            replacementRange: nameRange,
            replacementString: closing == nil ? name + "]]" : name,
            selectedRangeAfterEdit: NSRange(
                location: (closing ?? NSMaxRange(nameRange)) + change + 2, length: 0
            )
        )
    }

    /// Whether the text can stand between the brackets.
    static func isName(_ text: String) -> Bool {
        !text.utf16.contains { endsName($0) || $0 == open || $0 == close }
    }

    private static let open: unichar = 0x5B, close: unichar = 0x5D, bar: unichar = 0x7C, hash: unichar = 0x23
    private static func endsLine(_ character: unichar) -> Bool { character == 0x0A || character == 0x0D }
    private static func endsName(_ character: unichar) -> Bool { character == bar || endsLine(character) }
}

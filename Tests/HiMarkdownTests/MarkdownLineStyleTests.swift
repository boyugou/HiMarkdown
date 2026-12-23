import XCTest
@testable import HiMarkdown

/// A list, heading, or body command gives a line one type. It never puts a marker in front of
/// another one, where it would be visible text.
@MainActor
final class MarkdownLineStyleTests: XCTestCase {
    private typealias Command = (String, NSRange) -> MarkdownBlockEdit?

    private static let commands: [String: Command] = [
        "bulleted": { MarkdownBlockEditor.unorderedListEdit(text: $0, selectedRange: $1) },
        "numbered": { MarkdownBlockEditor.orderedListEdit(text: $0, selectedRange: $1) },
        "task": { MarkdownBlockEditor.taskListEdit(text: $0, selectedRange: $1) },
        "heading": { MarkdownBlockEditor.headingEdit(text: $0, selectedRange: $1, level: 2) },
        "body": { MarkdownBlockEditor.headingEdit(text: $0, selectedRange: $1, level: 0) },
        "quote": { MarkdownBlockEditor.blockquoteEdit(text: $0, selectedRange: $1) }
    ]

    /// The selection is between two `^`, or the caret stands at the only one.
    private func result(of command: String, on marked: String) throws -> String {
        let text = marked as NSString
        let start = text.range(of: "^").location
        let end = text.range(of: "^", options: .backwards).location
        let source = marked.replacingOccurrences(of: "^", with: "") as NSString
        let selection = NSRange(location: start, length: max(0, end - start - 1))
        let edit = try XCTUnwrap(Self.commands[command])(source as String, selection)
        guard let edit else { return marked }
        let output = NSMutableString(string: source.replacingCharacters(
            in: edit.replacementRange, with: edit.replacementString
        ))
        let selected = edit.selectedRangeAfterEdit
        if selected.length > 0 { output.insert("^", at: NSMaxRange(selected)) }
        output.insert("^", at: selected.location)
        return output as String
    }

    private func assert(_ command: String, _ cases: [(String, String)], line: UInt = #line) throws {
        for (before, after) in cases {
            XCTAssertEqual(try result(of: command, on: before), after, "\(command): \(before)", line: line)
        }
    }

    func testAnotherTypeReplacesTheMarker() throws {
        try assert("numbered", [
            ("- a^", "1. a^"), ("^- a\n- b^", "1. ^a\n2. b^"), ("# a^", "1. a^"), ("## a^ ##", "1. a^"),
            ("a^\n===\nb", "1. a^\n\nb"), ("- [x] a^", "1. [x] a^"), ("1. [ ] a^", "1. a^")
        ])
        try assert("bulleted", [
            ("1. a^", "- a^"), ("- [ ] a^", "- a^"), ("1. [x] a^", "- [x] a^"), ("### a^", "- a^")
        ])
        try assert("task", [("# a^", "- [ ] a^"), ("- a^", "- [ ] a^"), ("1. a^", "1. [ ] a^")])
        try assert("heading", [
            ("- a^", "## a^"), ("1. [ ] a^", "## a^"), ("# a^", "## a^"), ("a^\n---\nb", "## a^\nb"),
            ("^- a\n- b^", "## ^a\n## b^")
        ])
        try assert("body", [("- a^", "a^"), ("- [ ] a^", "a^"), ("- ## a^", "a^"), ("a^\n===", "a^")])
    }

    func testMarkersStandInsideTheQuote() throws {
        try assert("bulleted", [("> a^", "> - a^"), ("> 1. a^", "> - a^"), ("> - a^", "> a^"), ("> ^", "> - ^")])
        try assert("heading", [("> a^", "> ## a^"), ("> - a^", "> ## a^")])
        try assert("body", [("> ## a^", "> a^")])
        // A quote holds whatever it is put around.
        try assert("quote", [("- a^", "> - a^"), ("a^\n---", "> a^\n> ---"), ("> - a^", "- a^")])
    }

    func testWhatIsInsideAnItemMovesWithItsText() throws {
        try assert("numbered", [
            ("- a^\n  - b\n\n  c\n- d", "1. a^\n   - b\n\n   c\n- d"),
            ("^- a\n  - b\n- c^", "1. ^a\n   1. b\n2. c^"),
            ("> - a^\n>   - b", "> 1. a^\n>    - b")
        ])
        try assert("body", [("- a^\n  - b\n    - c", "a^\n- b\n  - c")])
        // Without its marker, nested text stays inside the item above.
        try assert("bulleted", [("- a\n  - b^\n  - c", "- a\n\n  b^\n  - c")])
        try assert("heading", [("- a\n  - b^\n  - c", "- a\n  ## b^\n  - c")])
    }

    func testAnItemJoinsTheListBesideIt() throws {
        try assert("numbered", [("3) a\nb^", "3) a\n4) b^"), ("1. a\n   - b\nc^", "1. a\n   - b\n2. c^")])
        try assert("bulleted", [("* a\nb^", "* a\n* b^"), ("a^\n+ b", "+ a^\n+ b")])
    }

    func testABlankLineKeepsTextApart() throws {
        // Without it, the text would be read as a part of the item or quote above.
        try assert("bulleted", [("- a\n- b^\n- c", "- a\n\nb^\n- c"), ("a^\nb", "- a^\n\nb"), ("# t\n- a^", "# t\na^")])
        try assert("body", [("> - a\n> - b^", "> - a\n>\n> b^"), ("# a^\nb", "a^\n\nb")])
        try assert("quote", [("> a\n> b^\n> c", "> a\n\nb^\n> c"), ("a^\nb", "> a^\n\nb")])
        try assert("bulleted", [("a\r\n- b^", "a\r\n\r\nb^")])
    }

    func testRowsRulesAndTitlesKeepTheirMeaning() throws {
        try assert(
            "bulleted",
            [
                ("^a\n| x |\n| - |\nb^", "- ^a\n| x |\n| - |\n- b^"), ("^a\n\n---\nb^", "- ^a\n\n---\n- b^"),
                ("^> [!NOTE]\n> a^", "^> [!NOTE]\n> - a^"), ("[^1]: a^", "[^1]: a^")
            ]
            .map {
                ($0.0.replacingOccurrences(of: "[^1]", with: "[1]"), $0.1.replacingOccurrences(of: "[^1]", with: "[1]"))
            }
        )
    }

    func testAnyLinesKeepTheirTextUnderOneMarker() throws {
        let kinds = [
            "", "TT", "- TT", "3. TT", "- [ ] TT", "1. [x] TT", "> TT", "> - TT", "# TT", "  - TT", "   1. TT", "  TT",
            "> ## TT", "TT\n---"
        ]
        let heads = try NSRegularExpression(pattern: #"^(>\s*)*(([-*+]|\d+[.)])(\s\[[ x]\])?|#{1,2})?$"#)
        var checked = 0
        for a in kinds { for b in kinds where b.contains("TT") { for c in kinds {
            let lines = zip([a, b, c], ["ab", "cd", "ef"]).map { $0.replacingOccurrences(of: "TT", with: $1) }
            let source = lines.joined(separator: "\n") as NSString
            let caret = NSRange(location: source.range(of: "cd").location + 1, length: 0)
            for selection in [caret, NSRange(location: 0, length: source.length)] {
                for (name, command) in Self.commands {
                    guard let edit = command(source as String, selection) else { continue }
                    checked += 1
                    let output = source.replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
                    let letters = { (text: String) in text.filter { "abcdef".contains($0) } }
                    XCTAssertEqual(letters(output), letters(source as String), "\(name): \(source)")
                    for line in output.split(separator: "\n") {
                        guard let text = line.firstIndex(where: { "abcdef".contains($0) }) else { continue }
                        let head = line[..<text].trimmingCharacters(in: .whitespaces)
                        let range = NSRange(location: 0, length: head.utf16.count)
                        XCTAssertNotNil(heads.firstMatch(in: head, range: range), "\(name): \(source) -> \(output)")
                    }
                }
            }
        } } }
        XCTAssertGreaterThan(checked, 20000)
    }
}

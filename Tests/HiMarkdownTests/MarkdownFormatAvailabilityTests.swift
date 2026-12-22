import AppKit
import XCTest
@testable import HiMarkdown

/// A formatting command either produces the formatting it names or leaves the
/// file alone.
@MainActor
final class MarkdownFormatAvailabilityTests: XCTestCase {
    private let prose: [MarkdownFormatCommand] = [
        .bold, .italic, .inlineCode, .strikethrough, .highlight, .underline, .inlineMath, .link, .image,
        .comment, .footnote, .heading, .list, .quote, .codeBlock, .mathBlock, .thematicBreak, .table
    ]

    private func availability(_ source: String, at text: String, length: Int = 0) throws -> MarkdownFormatAvailability {
        // No text to find means the end of the document.
        let location = text.isEmpty ? source.utf16.count : (source as NSString).range(of: text).location
        let blocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(MarkdownParser().parse(source).blocks)
        return try XCTUnwrap(MarkdownFormatAvailability(
            selection: NSRange(location: location, length: length), source: source as NSString,
            sourceOrderedBlocks: blocks
        ))
    }

    func testProseAllowsEveryCommand() throws {
        let source = "Plain text\n\n# Heading\n\n- item\n\n> quoted\n\n| A | B |\n| --- | --- |\n| c | d |\n"
        for place in ["Plain", "Heading", "item", "quoted"] {
            let state = try availability(source, at: place)
            for command in prose { XCTAssertTrue(state.allows(command), "\(command) in \(place)") }
        }
    }

    func testLiteralBlocksRefuseCommandsThatWouldOnlyAddSymbols() throws {
        let sources = [
            "Before\n\n```swift\nlet here = 1\n\nnext\n```\n\nAfter\n",
            "Before\n\n~~~\nhere\n~~~\n",
            "Before\n\n    here indented\n    more\n\nAfter\n",
            "---\ntitle: here\n---\n\nBody\n",
            "> ```\n> here\n> ```\n",
            "Before\n\n```\nhere, with no closing fence\n"
        ]
        for source in sources {
            let state = try availability(source, at: "here")
            for command in prose {
                // Each line of indented code is a block that can be quoted whole.
                if command == .quote, source.contains("    here") { continue }
                XCTAssertFalse(state.allows(command), "\(command) in \(source.debugDescription)")
            }
        }
    }

    func testACommentCanBeTakenOffAgainButNotNested() throws {
        let commented = "<!-- draft -->\n"
        XCTAssertFalse(try availability(commented, at: "draft").allows(.bold))
        XCTAssertFalse(try availability(commented, at: "draft").allows(.comment))
        XCTAssertTrue(try availability(commented, at: "draft", length: 5).allows(.comment))
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.updateText("draft\n")
        host.container.textView.setSelectedRange(NSRange(location: 0, length: 5))
        host.container.applyHTMLCommentStyle()
        XCTAssertEqual(host.container.textView.string, commented)
        host.container.applyHTMLCommentStyle()
        XCTAssertEqual(host.container.textView.string, "draft\n")
        XCTAssertNil(MarkdownInlineEditor.htmlCommentEdit(
            text: "<!-- one two -->", selectedRange: NSRange(location: 5, length: 3)
        ), "The first closing marker would end both comments")
    }

    func testABlankLineInsideCodeIsStillCode() throws {
        let source = "```swift\nlet a = 1\n\nlet b = 2\n```\n"
        XCTAssertFalse(try availability(source, at: "\nlet b").allows(.bold))
    }

    func testTextAroundCodeKeepsItsCommands() throws {
        let source = "Before\n\n```\ncode\n```\n\nAfter\n"
        XCTAssertTrue(try availability(source, at: "Before").allows(.heading))
        XCTAssertTrue(try availability(source, at: "After").allows(.heading))
        XCTAssertTrue(try availability("", at: "").allows(.bold))
        XCTAssertTrue(try availability("Text\n\n", at: "").allows(.list))
    }

    func testMathKeepsOnlyTheStylesLaTeXCanExpress() throws {
        let source = "Before\n\n$$\nx + y\n$$\n"
        let state = try availability(source, at: "x + y")
        for command in prose {
            XCTAssertEqual(
                state.allows(command), [.bold, .italic, .strikethrough, .underline].contains(command), "\(command)"
            )
        }
    }

    func testSelectedCodeCanBeUnfencedAndQuotedWhole() throws {
        let source = "```\none\ntwo\n```\n"
        let contents = try availability(source, at: "one", length: 7)
        XCTAssertTrue(contents.allows(.codeBlock), "The command removes the fences")
        XCTAssertFalse(contents.allows(.quote), "Quoting some lines would split the block")
        XCTAssertTrue(try availability(source, at: "```", length: source.utf16.count - 1).allows(.quote))
    }

    // MARK: - Mac commands

    private func editor(
        _ source: String,
        caretAt text: String
    ) -> (container: MarkdownTextViewContainer, window: NSWindow) {
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.updateText(source)
        host.container.textView.setSelectedRange(
            NSRange(location: (source as NSString).range(of: text).location, length: 0)
        )
        return (host.container, host.window)
    }

    func testMacCommandsLeaveCodeUnchanged() {
        let source = "Before\n\n```swift\nlet count = 6\n\n```\n"
        for location in ["let count", "\n```\n"] {
            let host = editor(source, caretAt: location)
            let container = host.container
            container.applyHeading1Style()
            container.applyStrongStyle()
            container.applyUnderlineStyle()
            container.applyHighlightStyle()
            container.applyInlineMathStyle()
            container.applyUnorderedListStyle()
            container.applyOrderedListStyle()
            container.applyTaskListStyle()
            container.applyBlockquoteStyle()
            container.applyLinkStyle()
            container.applyWikilinkStyle()
            container.applyHTMLCommentStyle()
            container.applyThematicBreakStyle()
            container.applyMathBlockStyle()
            container.applyFootnoteStyle()
            container.insertTableScaffold()
            XCTAssertEqual(container.textView.string, source)
        }
    }

    func testMenusDimFormattingInsideCode() throws {
        let source = "Before\n\n```swift\nlet count = 6\n```\n"
        let code = try availability(source, at: "let")
        let text = try availability(source, at: "Before")
        let commands = AppCommandDefinition.writingCommandDefinitions + AppCommandDefinition.headingCommands
            + AppCommandDefinition.alertCommands
        for id in ["bold", "link", "heading-2", "paragraph", "bulleted-list", "insert-table", "alert-note"] {
            let command = try XCTUnwrap(commands.first { $0.id == id })
            func isEnabled(_ state: MarkdownFormatAvailability, inCell: Bool = false) -> Bool {
                command.isEnabled(
                    workspaceFolderAvailable: false, editableEditorAvailable: !inCell,
                    tableCellEditorAvailable: inCell, formatAvailability: state
                )
            }
            XCTAssertTrue(isEnabled(text), id)
            XCTAssertFalse(isEnabled(code), id)
        }
        let bold = try XCTUnwrap(commands.first { $0.id == "bold" })
        XCTAssertTrue(bold.isEnabled(
            workspaceFolderAvailable: false, tableCellEditorAvailable: true, formatAvailability: code
        ), "A table cell being edited is ordinary text")
        let indent = try XCTUnwrap(commands.first { $0.id == "increase-indent" })
        XCTAssertTrue(indent.isEnabled(
            workspaceFolderAvailable: false, editableEditorAvailable: true, formatAvailability: code
        ), "Indenting code is useful")
    }

    func testListAndQuoteCommandsStartOnAnEmptyLine() {
        let cases: [(source: String, expected: (String) -> String)] = [
            ("", { $0 }),
            ("Intro\n\n", { "Intro\n\n" + $0 }),
            ("Intro\n", { "Intro\n\n" + $0 })
        ]
        for (source, expected) in cases {
            let commands: [(MarkdownBlockEdit?, String)] = [
                (MarkdownBlockEditor.unorderedListEdit(
                    text: source, selectedRange: NSRange(location: source.utf16.count, length: 0)
                ), "- "),
                (MarkdownBlockEditor.orderedListEdit(
                    text: source, selectedRange: NSRange(location: source.utf16.count, length: 0)
                ), "1. "),
                (MarkdownBlockEditor.taskListEdit(
                    text: source, selectedRange: NSRange(location: source.utf16.count, length: 0)
                ), "- [ ] "),
                (MarkdownBlockEditor.blockquoteEdit(
                    text: source, selectedRange: NSRange(location: source.utf16.count, length: 0)
                ), "> ")
            ]
            for (edit, marker) in commands {
                guard let edit else {
                    XCTFail("\(marker) does nothing in \(source.debugDescription)")
                    continue
                }
                let result = (source as NSString).replacingCharacters(
                    in: edit.replacementRange, with: edit.replacementString
                )
                XCTAssertEqual(result, expected(marker))
                XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: result.utf16.count, length: 0))
            }
        }
    }
}

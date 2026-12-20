import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTableCommandAvailabilityTests: XCTestCase {
    @MainActor
    func testTableContextAvailabilityTracksCaretInsideTable() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        var reported: [Bool] = []
        container.tableContextAvailabilityChanged = { reported.append($0) }
        container.updateText("Before\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\nAfter")

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "Before").location,
            length: 0
        ))
        textView.updateTableToolbar()
        XCTAssertFalse(container.tableContextAvailable)
        XCTAssertTrue(reported.isEmpty)

        textView.setSelectedRange(NSRange(location: (textView.string as NSString).range(of: "1").location, length: 0))
        textView.updateTableToolbar()
        XCTAssertTrue(container.tableContextAvailable)
        XCTAssertEqual(reported.last, true)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "After").location,
            length: 0
        ))
        textView.updateTableToolbar()
        XCTAssertFalse(container.tableContextAvailable)
        XCTAssertEqual(reported.last, false)
    }

    @MainActor
    func testTaskContextAvailabilityTracksCaretOnTaskLine() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        var reported: [Bool] = []
        container.taskContextAvailabilityChanged = { reported.append($0) }
        container.updateText("Before\n\n- [ ] Task body\n\nAfter")

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "Before").location,
            length: 0
        ))
        container.updateTaskContextAvailabilityForCurrentSelection()
        XCTAssertFalse(container.taskContextAvailable)
        XCTAssertTrue(reported.isEmpty)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "Task body").location + 3,
            length: 0
        ))
        container.updateTaskContextAvailabilityForCurrentSelection()
        XCTAssertTrue(container.taskContextAvailable)
        XCTAssertEqual(reported.last, true)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "After").location,
            length: 0
        ))
        container.updateTaskContextAvailabilityForCurrentSelection()
        XCTAssertFalse(container.taskContextAvailable)
        XCTAssertEqual(reported.last, false)
    }

    @MainActor
    func testCodeBlockContextAvailabilityTracksCaretInsideFencedCodeBlock() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        var reported: [Bool] = []
        container.codeBlockContextAvailabilityChanged = { reported.append($0) }
        container.updateText("Before\n\n```swift\nlet value = 1\n```\n\nAfter")

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "Before").location,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertFalse(container.codeBlockContextAvailable)
        XCTAssertTrue(reported.isEmpty)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "let value").location + 3,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertTrue(container.codeBlockContextAvailable)
        XCTAssertEqual(reported.last, true)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "After").location,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertFalse(container.codeBlockContextAvailable)
        XCTAssertEqual(reported.last, false)
    }

    @MainActor
    func testCodeBlockContextAvailabilityUsesRenderedNoCodeFastPath() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        let source = (1...500).map { "## Section \($0)\n\nRegular paragraph \($0)." }.joined(separator: "\n\n")
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertFalse(container.lastRenderedContainsFencedCodeBlock)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "Section 400").location,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()

        XCTAssertFalse(container.codeBlockContextAvailable)
    }

    @MainActor
    func testCodeBlockContextAvailabilityFindsFenceAfterEarlierPlainBlocks() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        container.updateText("Before\n\n## Heading\n\n```swift\nlet value = 1\n```\n\nAfter")
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertTrue(container.lastRenderedContainsFencedCodeBlock)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "let value").location + 3,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()

        XCTAssertTrue(container.codeBlockContextAvailable)
    }

    @MainActor
    func testCodeBlockContextAvailabilityFallsBackToFenceScanWithoutParsing() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        container.updateText("Before\n\n~~~swift\nlet value = 1\n~~~\n\nAfter")

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "let value").location + 3,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertTrue(container.codeBlockContextAvailable)

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "After").location,
            length: 0
        ))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertFalse(container.codeBlockContextAvailable)
    }

    @MainActor
    func testCodeBlockContextAvailabilityFenceScanKeepsClosingLineButNotFollowingLine() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let textView = container.textView
        container.updateText("````swift\nliteral ``` text\n````\nAfter")
        let source = textView.string as NSString

        textView.setSelectedRange(NSRange(location: source.range(of: "````\nAfter").location, length: 0))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertTrue(container.codeBlockContextAvailable)

        textView.setSelectedRange(NSRange(location: source.range(of: "After").location, length: 0))
        container.updateCodeBlockContextAvailabilityForCurrentSelection()
        XCTAssertFalse(container.codeBlockContextAvailable)
    }

    func testCodeBlockContextAvailabilityDoesNotFallbackToFullParse() throws {
        let source =
            try String(
                contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextViewContainer+CodeBlockContext.swift",
                encoding: .utf8
            )
        XCTAssertFalse(source.contains("renderer.parse(textView.string)"))
    }

    func testCodeBlockContextAvailabilityStartsFromCaretBlock() throws {
        let source =
            try String(
                contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextViewContainer+CodeBlockContext.swift",
                encoding: .utf8
            )

        XCTAssertTrue(source.contains("lastRenderedFencedCodeBlockRanges"))
        XCTAssertTrue(source.contains("ranges[mid].location <= characterLocation"))
        XCTAssertTrue(source.contains("ranges[low - 1]"))
        XCTAssertFalse(source.contains("for block in blocks {"))
    }

    func testContextMenuComputesAvailabilityOncePerMenuBuild() throws {
        let source = try String(
            contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextView+ContextMenu.swift",
            encoding: .utf8
        )
        let writingBody = try functionBody(named: "appendWritingContextMenuItems", in: source)
        let commandBody = try functionBody(named: "contextMenuCommandIsEnabled", in: source)

        XCTAssertTrue(writingBody.contains("let availability = contextMenuAvailability()"))
        XCTAssertTrue(writingBody.contains("availability: availability"))
        XCTAssertTrue(source.contains("private struct ContextMenuAvailability"))
        XCTAssertFalse(commandBody.contains("MarkdownTableEditor.isInsideTable"))
        XCTAssertFalse(commandBody.contains("isTaskContextAvailable"))
        XCTAssertFalse(commandBody.contains("isCodeBlockContextAvailable"))
    }

    @MainActor
    func testTableContextAvailabilityUsesRenderedTableRanges() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let text = "Before\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\nAfter"
        container.updateText(text)
        container.applyMarkdownRendering(preservingSelection: true)

        let source = text as NSString
        XCTAssertTrue(container.isTableContextAvailable(at: source.range(of: "1").location))
        XCTAssertFalse(container.isTableContextAvailable(at: source.range(of: "After").location))
    }

    @MainActor
    func testTableContextAvailabilityRecognizesHeaderlessTables() {
        // A headerless table is a frozen, in-place-editable grid, so the Table
        // menu/toolbar must activate when the caret is inside it (the cached
        // rendered-range lookup recognizes the separator-anchored run) and stay
        // inactive outside it.
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        let text = "Before\n\n|---|---|\n| 1 | 2 |\n\nAfter"
        container.updateText(text)
        container.applyMarkdownRendering(preservingSelection: true)

        let source = text as NSString
        XCTAssertTrue(
            container.isTableContextAvailable(at: source.range(of: "1").location),
            "caret inside a headerless table activates the Table commands"
        )
        XCTAssertFalse(container.isTableContextAvailable(at: source.range(of: "After").location))
    }

    func testTableContextAvailabilityUsesCachedRangeLookupInHotPaths() throws {
        let context =
            try String(
                contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextViewContainer+TableContext.swift",
                encoding: .utf8
            )
        let textView = try String(contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextView.swift", encoding: .utf8)
        let menu = try String(
            contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextView+ContextMenu.swift",
            encoding: .utf8
        )
        let toolbar = try String(
            contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextView+TableToolbar.swift",
            encoding: .utf8
        )

        XCTAssertTrue(context.contains("lastRenderedTableBlockRanges"))
        XCTAssertTrue(context.contains("ranges[mid].location <= characterLocation"))
        XCTAssertTrue(context.contains("func tableContextRange(at characterLocation: Int) -> NSRange?"))
        XCTAssertTrue(textView.contains("markdownContainer?.isTableContextAvailable(at: charIndex) == true"))
        XCTAssertTrue(menu.contains("markdownContainer?.isTableContextAvailable(at: caret)"))
        XCTAssertTrue(toolbar.contains("markdownContainer?.tableContextRange(at: caret)"))
    }

    @MainActor
    func testToggleTaskCheckboxCommandWorksFromTaskTextNotOnlyTheCheckboxMarker() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let textView = container.textView
        container.updateText("- [ ] Task body\n")

        textView.setSelectedRange(NSRange(
            location: (textView.string as NSString).range(of: "Task body").location + 4,
            length: 0
        ))
        container.toggleTaskCheckboxAtCaret()

        XCTAssertEqual(textView.string, "- [x] Task body\n")
    }

    private func functionBody(named name: String, in source: String) throws -> String {
        guard let nameRange = source.range(of: "func \(name)") else {
            throw XCTSkip("Missing function \(name)")
        }
        guard let openBrace = source[nameRange.lowerBound...].firstIndex(of: "{") else {
            throw XCTSkip("Missing opening brace for \(name)")
        }

        var depth = 0
        var index = openBrace
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[openBrace...index])
                }
            }
            index = source.index(after: index)
        }

        throw XCTSkip("Missing closing brace for \(name)")
    }
}

import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Drives the editor through the same delegate calls a keyboard makes and
/// checks the Markdown that would be saved. Every case here once left a
/// document with broken syntax while the screen still looked formatted.
@MainActor
final class MarkdownEditorIntegrityTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        await MainActor.run {
            window?.isHidden = true
            window = nil
        }
        try await super.tearDown()
    }

    private func editor(_ source: String, caretAfter marker: String? = nil) throws -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        let host = UIViewController()
        window.rootViewController = host
        controller.textView.frame = window.bounds
        host.view.addSubview(controller.textView)
        window.isHidden = false
        self.window = window
        controller.source = source
        controller.textView.becomeFirstResponder()
        if let marker {
            let range = (source as NSString).range(of: marker)
            XCTAssertNotEqual(range.location, NSNotFound)
            place(controller, at: NSMaxRange(range))
        }
        return controller
    }

    private func place(_ controller: MarkdownEditorController, at location: Int, length: Int = 0) {
        controller.textView.selectedRange = NSRange(location: location, length: length)
        controller.applyRendering(preservingSelection: true)
    }

    /// A keyboard asks the delegate before it changes text. Calling
    /// `insertText` or `deleteBackward` directly skips that question, and with
    /// it every protection the editor has.
    private func send(_ text: String, replacing range: NSRange, to controller: MarkdownEditorController) {
        let view = controller.textView
        if controller.textView(view, shouldChangeTextIn: range, replacementText: text) {
            if text.isEmpty { view.deleteBackward() } else { view.insertText(text) }
        }
        controller.applyRendering(preservingSelection: true)
    }

    private func type(_ text: String, in controller: MarkdownEditorController) {
        for character in text {
            send(String(character), replacing: controller.textView.selectedRange, to: controller)
        }
    }

    private func backspace(_ controller: MarkdownEditorController, times: Int = 1) {
        for _ in 0..<times {
            let selection = controller.textView.selectedRange
            if selection.length > 0 {
                send("", replacing: selection, to: controller)
            } else if selection.location > 0 {
                let source = controller.source as NSString
                send("", replacing: source.rangeOfComposedCharacterSequence(at: selection.location - 1), to: controller)
            }
        }
    }

    // MARK: - Rendered blocks

    func testBackspaceAfterCodeBlockKeepsItsClosingFence() throws {
        let source = "```swift\nlet count = 6\n\n```\n\nAfterward, prose.\n"
        let controller = try editor(source)
        place(controller, at: (source as NSString).range(of: "Afterward").location)
        backspace(controller, times: 2)
        XCTAssertFalse(controller.source.contains("```Afterward"), controller.source)
    }

    /// A drawn image keeps its source hidden beside the caret, so the fixture
    /// needs a file the editor can decode.
    private func editorWithImage(_ source: String) throws -> MarkdownEditorController {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let size = CGSize(width: 80, height: 60)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("image.png"))
        let controller = try editor("")
        controller.documentURL = folder.appendingPathComponent("note.md")
        controller.source = source
        // The first render asks for the preview; it lands on a later turn.
        let reference = (source as NSString).range(of: "image.png").location
        let deadline = Date(timeIntervalSinceNow: 5)
        while MarkdownRenderedBlockDeletion.drawnImageRange(at: reference, in: controller.textView.textStorage) == nil,
              Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        XCTAssertNotNil(
            MarkdownRenderedBlockDeletion.drawnImageRange(at: reference, in: controller.textView.textStorage)
        )
        return controller
    }

    func testBackspaceBesideAnImageNeverLeavesABrokenReference() throws {
        let source = "Before\n\n![Tide](image.png)\n\nAfter\n"
        let image = (source as NSString).range(of: "![Tide](image.png)")
        for location in [NSMaxRange(image), (source as NSString).range(of: "After").location] {
            let controller = try editorWithImage(source)
            place(controller, at: location)
            backspace(controller)
            XCTAssertEqual(controller.source, source, "The first press shows what will be removed")
            XCTAssertEqual(controller.textView.selectedRange, image)
            backspace(controller)
            XCTAssertEqual(controller.source, "Before\n\nAfter\n")
        }
    }

    func testRemovingAnIndentedImageKeepsTheNextBlockOutOfTheList() throws {
        let reference = "![Tide](image.png)"
        for (source, next, expected) in [
            ("- item\n  \(reference)\n\nClosing\n", "Closing", "- item\n\nClosing\n"),
            ("- item\n  \(reference)\n- next\n", nil, "- item\n\n- next\n")
        ] {
            let controller = try editorWithImage(source)
            let text = source as NSString
            place(controller, at: next.map { text.range(of: $0).location } ?? NSMaxRange(text.range(of: reference)))
            backspace(controller)
            XCTAssertEqual(controller.source, source)
            backspace(controller)
            XCTAssertEqual(controller.source, expected)
        }
    }

    func testBackspaceOnTheEmptyLineBelowAnImageKeepsTheImage() throws {
        let source = "![Tide](image.png)\n\n"
        let controller = try editorWithImage(source)
        place(controller, at: source.utf16.count)
        backspace(controller)
        XCTAssertEqual(controller.source, "![Tide](image.png)\n")
    }

    func testBackspaceAfterATableSelectsTheGridBeforeRemovingIt() throws {
        let table = "| A | B |\n| --- | --- |\n| one | two |"
        let source = "Before\n\n\(table)\n\nAfter\n"
        let controller = try editor(source)
        place(controller, at: (source as NSString).range(of: "After").location)
        backspace(controller)
        XCTAssertEqual(controller.source, source)
        XCTAssertEqual(controller.textView.selectedRange, (source as NSString).range(of: table))
        backspace(controller)
        XCTAssertEqual(controller.source, "Before\n\nAfter\n")
        controller.textView.undoManager?.undo()
        XCTAssertEqual(controller.source, source)
    }

    func testReturnAfterInsertingAPhotoStartsALineBelowIt() throws {
        let controller = try editor("# Trip\n\n", caretAfter: "# Trip\n\n")
        controller.insertImageReference(destination: "image.jpeg")
        type("\n", in: controller)
        type("Next", in: controller)
        XCTAssertTrue(controller.source.contains("![](image.jpeg)\n"), controller.source)
        XCTAssertTrue(controller.source.hasSuffix("Next") || controller.source.hasSuffix("Next\n"), controller.source)
    }

    // MARK: - Formatting before typing

    func testBoldOnAnEmptyLineDoesNotDrawARule() throws {
        let controller = try editor("Intro\n\n", caretAfter: "Intro\n\n")
        controller.toggleInlineStyle(.strong)
        XCTAssertFalse(controller.parseCache.current().document.blocks.contains { $0.kind == .thematicBreak })
        type("x", in: controller)
        XCTAssertTrue(controller.source.contains("**x**"), controller.source)
        type("\n", in: controller)
        type("a", in: controller)
        XCTAssertTrue(controller.source.contains("**x**\n\n"), controller.source)
        XCTAssertFalse(controller.source.contains("**x\n"), controller.source)
    }

    func testChoosingAndLeavingAFormatChangesNothing() throws {
        let source = "Intro\n\n"
        for style in [MarkdownInlineStyle.strong, .emphasis, .strikethrough, .code, .highlight] {
            let controller = try editor(source, caretAfter: source)
            controller.toggleInlineStyle(style)
            XCTAssertEqual(controller.source, source)
            controller.toggleInlineStyle(style)
            type("x", in: controller)
            XCTAssertEqual(controller.source, source + "x", "The second press takes the format back")

            let other = try editor(source, caretAfter: source)
            other.toggleInlineStyle(style)
            place(other, at: 2)
            type("x", in: other)
            XCTAssertEqual(other.source, "Inxtro\n\n", "Moving away gives the format up")
        }
    }

    func testFormatsChosenBeforeTypingCombineAndEndOnReturn() throws {
        let controller = try editor("")
        controller.toggleInlineStyle(.strong)
        controller.toggleInlineStyle(.emphasis)
        type("go on", in: controller)
        XCTAssertEqual(controller.source, "***go on***")
        type("\n", in: controller)
        type("plain", in: controller)
        XCTAssertEqual(controller.source, "***go on***\n\nplain")
        for _ in 0..<12 where controller.textView.undoManager?.canUndo == true {
            controller.textView.undoManager?.undo()
        }
        XCTAssertEqual(controller.source, "")
    }

    /// Pinyin arrives as marked text that is revised several times. The
    /// delimiters go in only when a candidate is chosen.
    func testFormatChosenBeforeAnInputMethodCommits() throws {
        let controller = try editor("Intro\n\n", caretAfter: "Intro\n\n")
        let view = controller.textView
        controller.toggleInlineStyle(.strong)
        view.setMarkedText("n", selectedRange: NSRange(location: 1, length: 0))
        view.setMarkedText("ni hao", selectedRange: NSRange(location: 6, length: 0))
        XCTAssertEqual(controller.source, "Intro\n\nni hao")
        view.insertText("你好")
        controller.applyRendering(preservingSelection: true)
        XCTAssertEqual(controller.source, "Intro\n\n**你好**")
        view.insertText("吗")
        XCTAssertEqual(controller.source, "Intro\n\n**你好吗**")
    }

    func testAComposedWordIsVisibleBehindAConcealedMarker() throws {
        for marker in ["- ", "- [ ] ", "## ", "> "] {
            let controller = try editor("Intro\n\n" + marker, caretAfter: "Intro\n\n" + marker)
            let view = controller.textView
            for text in ["n", "ni hao"] {
                view.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0))
                let end = view.textStorage.length - 1
                let font = try XCTUnwrap(view.textStorage.attribute(.font, at: end, effectiveRange: nil) as? UIFont)
                XCTAssertGreaterThan(font.pointSize, 8, marker + text)
            }
            view.insertText("你好")
            XCTAssertEqual(controller.source, "Intro\n\n" + marker + "你好")
        }
    }

    func testEditingAcrossAFormattingBoundaryKeepsMarkersPaired() throws {
        let source = "One **bold words** and _slanted text_ end"
        let selections = ["words** and", "One **bold", "words** and _slanted", "bold words", "** and _"]
        for selected in selections {
            let range = (source as NSString).range(of: selected)
            for action in ["type", "delete", "compose", "paste"] {
                let controller = try editor(source)
                place(controller, at: range.location, length: range.length)
                switch action {
                case "type": type("Z", in: controller)
                case "delete": backspace(controller)
                case "paste": controller.pasteSanitized("Z")
                default:
                    controller.textView.setMarkedText("z", selectedRange: NSRange(location: 1, length: 0))
                    controller.textView.insertText("Z")
                    controller.applyRendering(preservingSelection: true)
                }
                let result = controller.source
                let visible = controller.parseCache.textProjection().clipboardContent(
                    in: [NSRange(location: 0, length: result.utf16.count)]
                ).text
                XCTAssertFalse(
                    visible.contains("*") || visible.contains("_"),
                    "\(action) over \(selected.debugDescription) left \(result.debugDescription)"
                )
            }
        }
    }

    func testReturnInsideFormattedTextFormatsBothParagraphs() throws {
        let controller = try editor("Some **bold words** here", caretAfter: "**bold")
        type("\n", in: controller)
        XCTAssertEqual(controller.source, "Some **bold**\n\n**words** here")
    }

    func testReturnInASetextHeadingPreservesItsRule() throws {
        let title = try editor("Plan\n===\n\nNotes", caretAfter: "Pl")
        type("\n", in: title)
        XCTAssertEqual(title.source, "Pl\n===\n\nan\n\nNotes")
        let formatted = try editor("**Alpha beta**\n---", caretAfter: "**Alpha")
        type("\n", in: formatted)
        XCTAssertEqual(formatted.source, "**Alpha**\n---\n\n**beta**")
    }

    func testListAndQuoteCommandsStartOnAnEmptyFinalLine() throws {
        let commands: [(String, (MarkdownEditorController) -> Void)] = [
            ("- First", { $0.toggleBulletList() }),
            ("1. First", { $0.toggleNumberedList() }),
            ("- [ ] First", { $0.toggleTaskList() }),
            ("> First", { $0.toggleBlockquote() })
        ]
        for (expected, command) in commands {
            for start in ["", "Intro\n\n"] {
                let controller = try editor(start)
                place(controller, at: start.utf16.count)
                command(controller)
                type("First", in: controller)
                XCTAssertTrue(
                    controller.source.hasSuffix(expected),
                    "\(expected): \(controller.source.debugDescription)"
                )
            }
        }
    }

    func testProseCommandsLeaveFencedCodeAlone() throws {
        let source = "```swift\nlet count = 6\n\n```\n"
        let line = (source as NSString).range(of: "count").location
        let blank = (source as NSString).range(of: "6\n").location + 2
        let commands: [(MarkdownEditorController) -> Void] = [
            { $0.setHeadingLevel(1) }, { $0.toggleInlineStyle(.strong) }, { $0.toggleInlineStyle(.emphasis) },
            { $0.toggleBulletList() }, { $0.toggleNumberedList() }, { $0.toggleTaskList() },
            { $0.toggleBlockquote() }, { $0.editLink() }, { $0.toggleInlineStyle(.code) }
        ]
        for (index, command) in commands.enumerated() {
            for location in [line, blank] {
                let controller = try editor(source)
                place(controller, at: location)
                command(controller)
                XCTAssertEqual(controller.source, source, "command \(index) at \(location)")
            }
        }
    }

    func testLinkCommandInsideALinkKeepsItsAddress() throws {
        let source = "Read the [trail map](https://example.org/map) before leaving."
        let controller = try editor(source, caretAfter: "trail")
        var requested: [MarkdownExistingLink] = []
        controller.onRequestLinkEdit = { requested.append($0) }
        controller.editLink()
        XCTAssertEqual(controller.source, source)
        let link = try XCTUnwrap(requested.first)
        XCTAssertEqual(link.destination, "https://example.org/map")

        controller.updateLink(link, destination: "https://example.org/new map")
        XCTAssertEqual(controller.source, "Read the [trail map](<https://example.org/new map>) before leaving.")
        controller.textView.undoManager?.undo()
        XCTAssertEqual(controller.source, source)
        controller.updateLink(link, destination: nil)
        XCTAssertEqual(controller.source, "Read the trail map before leaving.")
    }

    func testLinkCommandWorksInsideBoldTextButNotInsideCode() throws {
        let bold = try editor("A **bold word** here", caretAfter: "A **")
        bold.textView.selectedRange = (bold.source as NSString).range(of: "word")
        var links: [MarkdownNewLink] = []
        bold.onRequestNewLink = { links.append($0) }
        bold.editLink()
        XCTAssertEqual(bold.source, "A **bold word** here", "Nothing is written before there is an address")
        links[0].address = "https://example.org"
        bold.insertLink(links[0])
        XCTAssertEqual(bold.source, "A **bold [word](https://example.org)** here")
        bold.textView.undoManager?.undo()
        XCTAssertEqual(bold.source, "A **bold word** here")
        let code = try editor("Run `make all` now", caretAfter: "make")
        code.onRequestNewLink = { links.append($0) }
        code.editLink()
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(code.source, "Run `make all` now")
    }

    func testLinksToNotesOpenOnlyWhenTheHostHasThem() throws {
        let source = "See [notes](Field%20Notes.md#day-two) and [gone](Missing.md)."
        let controller = try editor(source, caretAfter: "See")
        let folder = URL(fileURLWithPath: "/notes")
        controller.documentURL = folder.appendingPathComponent("Index.md")
        var opened: [(URL, String?)] = []
        controller.canOpenLinkedDocument = { $0.lastPathComponent == "Field Notes.md" }
        controller.onOpenLinkedDocument = { opened.append(($0, $1)) }
        XCTAssertTrue(controller.openLink(atCharacterIndex: (source as NSString).range(of: "notes]").location))
        XCTAssertFalse(controller.openLink(atCharacterIndex: (source as NSString).range(of: "gone").location))
        XCTAssertEqual(opened.map(\.0.path), ["/notes/Field Notes.md"])
        XCTAssertEqual(opened.map(\.1), ["#day-two"])
    }

    func testLongContentsTitlesWrapAndStayTappable() throws {
        let long = "Find the route back before sunset and leave the long path to the others"
        let source = "[toc]\n\n# Shore\n\n## \(long)\n\n## Use `snake_case` **now**\n"
        let controller = try editor(source, caretAfter: "Shore")
        let view = controller.textView
        let rows = view.tableOfContentsRowDrawItems()
        XCTAssertEqual(rows.map(\.row.entry.title), ["Shore", long, "Use snake_case now"])
        XCTAssertGreaterThan(rows[1].rect.height, rows[0].rect.height * 1.5)
        for (row, next) in zip(rows, rows.dropFirst()) {
            XCTAssertEqual(row.rect.maxY, next.rect.minY, accuracy: 0.5)
        }
        for row in rows { XCTAssertLessThanOrEqual(row.rect.maxX, view.bounds.width) }
        let lastLine = CGPoint(x: rows[1].rect.minX + 4, y: rows[1].rect.maxY - 8)
        XCTAssertEqual(view.tableOfContentsRow(at: lastLine)?.row.entry.title, long)
    }

    // MARK: - Find and replace

    func testUndoAfterReplaceAllLeavesACaret() throws {
        let source = "Record lake levels.\n\n| Site | Status |\n| --- | --- |\n| lake | ok |\n\nThe lake again.\n"
        let controller = try editor(source, caretAfter: "Record")
        let view = controller.textView
        let search = try XCTUnwrap(view.documentSearch)
        search.replaceAll(queryString: "lake", options: UITextSearchOptions(), withText: "bay")
        XCTAssertFalse(controller.source.contains("lake"), controller.source)
        view.undoManager?.undo()
        XCTAssertEqual(controller.source, source)
        XCTAssertEqual(view.selectedRange.length, 0)
        type("x", in: controller)
        XCTAssertEqual(controller.source.utf16.count, source.utf16.count + 1)
    }

    func testReplaceAllInFormattedViewLeavesHiddenDestinations() throws {
        let source = "The lake and the [forecast](https://example.org/lake).\n"
        let controller = try editor(source, caretAfter: "The")
        let search = try XCTUnwrap(controller.textView.documentSearch)
        search.replaceAll(queryString: "lake", options: UITextSearchOptions(), withText: "bay")
        XCTAssertEqual(controller.source, "The bay and the [forecast](https://example.org/lake).\n")
    }

    func testReplacingAMatchWhileACellIsOpenChangesThatMatch() throws {
        let source = "| A | B |\n| --- | --- |\n| one | two |\n\nlake and forest\n"
        let controller = try editor(source)
        let view = controller.textView
        let search = try XCTUnwrap(view.documentSearch)
        let match = try XCTUnwrap(view.textRange(forSourceRange: (source as NSString).range(of: "lake")))
        controller.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0)
        try XCTUnwrap(controller.activeCellField).insertText("s")
        search.replace(foundTextRange: match, document: nil, withText: "bay")
        XCTAssertEqual(
            controller.source, "| A | B |\n| --- | --- |\n| ones | two |\n\nbay and forest\n"
        )
    }

    /// UIKit offers smart punctuation for the whole document when another field has the
    /// keyboard. The fields of the find panel turn it off, an ordinary one does not.
    func testReplacingWhileAnotherFieldHasTheKeyboardChangesOnlyTheMatch() throws {
        let source = """
        ---
        title: "Lakes"
        ---

        | A | B |
        | --- | --- |
        | one | two |

        Run `tool --all "x"`, then see the lake.

        ---

        The lake again.

        """
        let controller = try editor(source)
        let view = controller.textView
        // The keyboard follows the first responder of the key window only.
        window?.makeKeyAndVisible()
        let field = UISearchTextField(frame: CGRect(x: 0, y: 600, width: 390, height: 40))
        try XCTUnwrap(view.superview).addSubview(field)
        XCTAssertTrue(field.becomeFirstResponder())
        let search = try XCTUnwrap(view.documentSearch)
        func replaceLake(with text: String) throws {
            let range = (controller.source as NSString).range(of: "lake")
            search.replace(
                foundTextRange: try XCTUnwrap(view.textRange(forSourceRange: range)), document: nil, withText: text
            )
        }
        try replaceLake(with: "bay")
        let once = source.replacingOccurrences(of: "see the lake", with: "see the bay")
        XCTAssertEqual(controller.source, once)
        try replaceLake(with: "--- \"bay\"")
        XCTAssertEqual(controller.source, once.replacingOccurrences(of: "The lake", with: "The --- \"bay\""))
        view.insertText("x")
        view.deleteBackward()

        let undoManager = try XCTUnwrap(view.undoManager)
        while undoManager.canUndo { undoManager.undo() }
        XCTAssertEqual(controller.source, source)
        while undoManager.canRedo { undoManager.redo() }
        XCTAssertFalse(controller.source.contains("\u{2014}"))
        search.replaceAll(queryString: "again", options: UITextSearchOptions(), withText: "--")
        XCTAssertFalse(controller.source.contains("\u{2014}"))
    }

    func testComposingOverPartOfACodeSpanLeavesNoStrayBacktick() throws {
        let controller = try editor("Use `tool` now")
        controller.textView.selectedRange = NSRange(location: 0, length: 7)
        controller.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        controller.textView.unmarkText()
        XCTAssertEqual(controller.source, "ni now")
    }

    // MARK: - Tables

    func testUndoAfterLeavingACellKeepsTheGridAndTheRow() throws {
        let source = "| Place | Name | Count |\n| --- | --- | --- |\n| South | Bravo | 8 |\n\nAfter\n"
        let controller = try editor(source)
        controller.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 1)
        let field = try XCTUnwrap(controller.activeCellField)
        field.insertText("x")
        controller.navigateActiveCellEditor(forward: true)
        controller.activeCellField?.onCancel?()
        controller.textView.undoManager?.undo()
        controller.applyRendering(preservingSelection: true)
        XCTAssertEqual(controller.source, source)
        XCTAssertEqual(controller.textView.selectedRange.length, 0)
        if let reopened = controller.activeCellField { reopened.onCommit?(reopened, .returnKey) }
        else { type("\n", in: controller) }
        XCTAssertTrue(controller.source.contains("| South | Bravo | 8 |"), controller.source)
    }

    // MARK: - Navigation

    func testTypingAfterAnOutlineJumpNeverEditsTheOldSection() throws {
        let filler = String(repeating: "A line of text that fills the page.\n\n", count: 80)
        let source = "# Water survey\n\n" + filler + "## Last checkpoint\n\nEnd target.\n"
        let controller = try editor(source, caretAfter: "End target.")
        controller.scrollToSourceLocation(0)
        if controller.textView.isFirstResponder { type("x", in: controller) }
        XCTAssertTrue(controller.source.contains("End target.\n"), "An offscreen section changed")
    }
}

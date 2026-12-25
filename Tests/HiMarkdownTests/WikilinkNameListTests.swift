import AppKit
import EditorKit
import SwiftUI
import XCTest
@testable import HiMarkdown

/// Writing `[[` in a window with a folder.
final class WikilinkNameListTests: HiddenWindowsTestCase {
    private weak var editor: MarkdownTextView!

    private func open() async throws {
        let index = try app.file("root/travel/Index.md", "# Trip\n\n")
        _ = try app.file("root/work/Budget 2027.md", "# Money\n\n## Food\n")
        _ = try app.file("root/travel/旅行预算.md", "")
        let window = try await app.open(.files([index], folder: app.folder(app.url("root"))), showing: ["Index.md"])
        editor = try app.editor(in: window)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    }

    private func type(_ text: String) {
        for character in text {
            editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    private func waitForList(_ expected: [String]) async throws {
        let list = editor.wikilinkNames.completion
        try await app.wait("the list \(expected)") { list.suggestions.map(\.title) == expected }
    }

    func testReturnWritesTheNameAndUndoTakesItBack() async throws {
        try await open()
        type("See [[bud")
        try await waitForList(["Budget 2027"])
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(editor.string, "# Trip\n\nSee [[Budget 2027]]")
        XCTAssertEqual(editor.selectedRange().location, editor.string.utf16.count)
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
        editor.undoManager?.undo()
        XCTAssertTrue(editor.string.hasPrefix("# Trip\n\nSee [[bud"), editor.string)
        type("zz")
        try await waitForList([])
        let lines = editor.string.split(separator: "\n", omittingEmptySubsequences: false).count
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertGreaterThan(
            editor.string.split(separator: "\n", omittingEmptySubsequences: false).count, lines,
            "without a name in the list, Return is Return"
        )
    }

    func testArrowKeysTabAndEscape() async throws {
        try await open()
        type("[[")
        try await waitForList(["旅行预算", "Budget 2027"])
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(editor.wikilinkNames.completion.selection, 1)
        editor.doCommand(by: #selector(NSResponder.moveUp(_:)))
        editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(editor.string, "# Trip\n\n[[旅行预算]]")
        type(" [[")
        try await waitForList(["旅行预算", "Budget 2027"])
        let before = editor.string
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(editor.string, before)
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
        type("b")
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
    }

    func testAnInputMethodWritesTheNameInOnePiece() async throws {
        try await open()
        type("[[")
        try await waitForList(["旅行预算", "Budget 2027"])
        let none = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("yusuan", selectedRange: NSRange(location: 6, length: 0), replacementRange: none)
        editor.insertText("预算", replacementRange: none)
        try await waitForList(["旅行预算"])
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(editor.string, "# Trip\n\n[[旅行预算]]")
    }

    /// A Chinese keyboard writes these where `[` and `]` are.
    func testFullWidthBracketsBecomeALink() async throws {
        try await open()
        type("【")
        XCTAssertEqual(editor.string, "# Trip\n\n【")
        type("【")
        XCTAssertEqual(editor.string, "# Trip\n\n[[]]")
        try await waitForList(["旅行预算", "Budget 2027"])
        type("预算】】")
        XCTAssertEqual(editor.string, "# Trip\n\n[[预算]]")
        XCTAssertEqual(editor.selectedRange().location, editor.string.utf16.count)
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
        type("【注】")
        XCTAssertEqual(editor.string, "# Trip\n\n[[预算]]【注】")
    }

    func testHeadingsOfAnotherPage() async throws {
        try await open()
        type("[[budget 2027#")
        try await waitForList(["Money", "Food"])
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(editor.string, "# Trip\n\n[[budget 2027#Food]]")
    }

    func testNoListInCodeOrOutsideAFolder() async throws {
        try await open()
        type("`[[bud")
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
        editor.insertText("\n\n```\n[[b", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try await app.wait("the code is drawn") {
            self.editor.markdownContainer?.caretIsInLiteralTypingContext(self.editor.selectedRange().location) == true
        }
        type("ud")
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
        let other = try app.file("elsewhere/Other.md", "")
        let second = try await app.open(.files([other]), showing: ["Other.md"])
        editor = try app.editor(in: second)
        type("[[bud")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(editor.wikilinkNames.completion.suggestions, [])
    }

    func testTheListClosesWithTheFocus() async throws {
        try await open()
        let window = try XCTUnwrap(editor.window)
        XCTAssertTrue(window.makeFirstResponder(editor))
        type("[[")
        try await waitForList(["旅行预算", "Budget 2027"])
        // Only the window may take the focus away: AppKit throws an exception at anybody else.
        XCTAssertTrue(window.makeFirstResponder(nil))
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
    }

    /// The names begin where the text begins, and long ones do not widen the list without limit.
    func testTheRowsInBothAppearances() throws {
        let search = MarkdownWikilinkSearch([
            ["Budget.md"], ["work", "Budget plan for the next year.md"], ["travel", "Spain", "Budget.md"],
            ["travel", "预算 2027.md"], ["Archive of all the things", "Sub", "Old budget that has a very long name.md"]
        ])
        let rows = search.suggestions(for: "bud", from: [])
        XCTAssertEqual(rows.count, 4)
        let size = WikilinkNameRows.size(of: rows)
        XCTAssertLessThanOrEqual(size.width, 460)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let host = NSHostingView(
                rootView: WikilinkNameRows(suggestions: rows, selection: 1, query: "bud")
                    .background(Color(nsColor: .windowBackgroundColor))
            )
            host.appearance = NSAppearance(named: name)
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.appearance = host.appearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            XCTAssertGreaterThan(image.pixelsWide, 200)
            if let folder = ProcessInfo.processInfo.environment["HIMARKDOWN_GALLERY_OUTPUT"] {
                try image.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("names-\(name.rawValue).png"))
            }
            window.close()
        }
    }
}

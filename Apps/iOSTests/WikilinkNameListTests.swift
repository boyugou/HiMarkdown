import EditorKit
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Writing `[[` in a note of a folder with other notes.
@MainActor
final class WikilinkNameListTests: NotesTestCase {
    private var editor: MarkdownEditorController!
    private var textView: MarkdownTextView { editor.textView }
    private var list: UITableView? {
        editor.textView.superview?.firstDescendant { $0.accessibilityIdentifier == "editor.names" }
    }

    override func setUp() async throws {
        try await super.setUp()
        try write("# Money\n\n## Food\n", to: "work/Budget 2027.md")
        try write("", to: "travel/旅行预算.md")
        editor = try await open("Index.md", "").controller
        XCTAssertTrue(textView.becomeFirstResponder())
    }

    override func tearDown() async throws {
        editor = nil
        try await super.tearDown()
    }

    /// The keyboard asks the editor about each character, which `insertText` does not.
    private func type(_ text: String) {
        for text in text.map(String.init)
            where editor.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: text) {
            textView.insertText(text)
        }
    }

    private var titles: [String] { editor.wikilinkNames.completion.suggestions.map(\.title) }
    /// My Files can have other notes, too.
    private var offersBoth: Bool { Set(titles).isSuperset(of: ["Budget 2027", "旅行预算"]) }

    private func command(_ key: String) -> UIKeyCommand? {
        textView.keyCommands?.first { $0.input == key && $0.modifierFlags.isEmpty }
    }

    private func press(_ key: String) throws {
        let command = try XCTUnwrap(command(key))
        textView.perform(command.action, with: command)
    }

    func testReturnWritesTheNameAndUndoTakesItBack() async throws {
        type("See [[bud")
        try await waitFor { titles == ["Budget 2027"] }
        XCTAssertEqual(list?.numberOfRows(inSection: 0), 1)
        type("\n")
        XCTAssertEqual(editor.source, "See [[Budget 2027]]")
        XCTAssertEqual(textView.selectedRange.location, editor.source.utf16.count)
        XCTAssertNil(list)
        textView.undoManager?.undo()
        XCTAssertTrue(editor.source.hasPrefix("See [[bud"), editor.source)
        XCTAssertNil(list, "Undo does not write")
    }

    func testATapWritesTheName() async throws {
        type("[[b")
        try await waitFor { titles == ["Budget 2027"] }
        let list = try XCTUnwrap(list)
        list.delegate?.tableView?(list, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(editor.source, "[[Budget 2027]]")
        XCTAssertTrue(textView.isFirstResponder)
    }

    func testKeysOfAHardwareKeyboard() async throws {
        XCTAssertNil(command(UIKeyCommand.inputDownArrow), "the arrows belong to the text")
        type("[[")
        try await waitFor { offersBoth }
        let last = titles.count - 1, name = try XCTUnwrap(titles.last)
        try press(UIKeyCommand.inputDownArrow)
        XCTAssertEqual(list?.indexPathForSelectedRow?.row, 1)
        try press(UIKeyCommand.inputUpArrow)
        try press(UIKeyCommand.inputUpArrow)
        XCTAssertEqual(list?.indexPathForSelectedRow?.row, last, "round to the last")
        type("\t")
        XCTAssertEqual(editor.source, "[[\(name)]]")
        type(" [[")
        try await waitFor { offersBoth }
        let before = editor.source
        try press(UIKeyCommand.inputEscape)
        XCTAssertNil(list)
        XCTAssertEqual(editor.source, before)
        type("b")
        XCTAssertNil(list)
    }

    func testAnInputMethodWritesTheNameInOnePiece() async throws {
        type("[[")
        try await waitFor { offersBoth }
        let before = titles
        textView.setMarkedText("yu suan", selectedRange: NSRange(location: 7, length: 0))
        XCTAssertEqual(titles, before)
        textView.insertText("预算")
        try await waitFor { titles == ["旅行预算"] }
        type("\n")
        XCTAssertEqual(editor.source, "[[旅行预算]]")
    }

    /// A Chinese keyboard writes these where `[` and `]` are.
    func testFullWidthBracketsBecomeALink() async throws {
        type("【【")
        XCTAssertEqual(editor.source, "[[]]")
        try await waitFor { offersBoth }
        type("预算】】【注】")
        XCTAssertEqual(editor.source, "[[预算]]【注】")
        XCTAssertNil(list)
    }

    func testHeadingsOfThisNoteAndOfAnother() async throws {
        type("[[budget 2027#")
        try await waitFor { titles == ["Money", "Food"] }
        type("f\n")
        XCTAssertEqual(editor.source, "[[budget 2027#Food]]")
        type(" [[index#")
        try await waitFor { editor.wikilinkNames.completion.isActive && list == nil }
    }

    func testNothingIsOfferedInCodeAndAfterTheKeyboardIsGone() async throws {
        type("`[[bud")
        XCTAssertFalse(editor.wikilinkNames.completion.isActive)
        editor.replaceSource("")
        type("[[bud")
        try await waitFor { titles == ["Budget 2027"] }
        textView.resignFirstResponder()
        XCTAssertNil(list)
    }

    /// The system must not correct a name on its way into a link.
    func testANameIsNotCorrected() {
        type("[[bud")
        editor.typingHelp.update()
        XCTAssertEqual(textView.typingHelp, .none)
    }

    func testTheListStaysBetweenTheBarAndTheKeyboard() async throws {
        for index in 0..<8 { try write("", to: "days/Day \(index).md") }
        type(String(repeating: "Line\n\n", count: 12) + "[[")
        try await waitFor { titles.contains("Day 7") && offersBoth }
        let list = try XCTUnwrap(list), page = try XCTUnwrap(textView.superview)
        for keyboard in [0, 300] as [CGFloat] {
            textView.contentInset.bottom = keyboard
            textView.scrollRangeToVisible(textView.selectedRange)
            let place = try XCTUnwrap(textView.selectedTextRange).start
            var free = page.bounds
            free.size.height -= keyboard
            var frame: CGRect { page.convert(list.bounds, from: list) }
            var caret: CGRect { page.convert(textView.caretRect(for: place), from: textView) }
            // The page scrolls first, and the lines above get their layout while it does.
            // It scrolls to the line. The caret is one point taller than that at each end.
            try await waitFor {
                caret.maxY - 1 <= free.maxY && frame.height > 100 && free.contains(frame)
                    && !frame.insetBy(dx: 0, dy: 1).intersects(caret)
            }
            XCTAssertTrue(free.contains(frame), "\(frame) in \(free), line \(caret)")
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            workspace.window.overrideUserInterfaceStyle = style
            workspace.window.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: workspace.window.bounds).image { _ in
                workspace.window.drawHierarchy(in: workspace.window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = style == .light ? "names-light" : "names-dark"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

private extension UIView {
    func firstDescendant<View: UIView>(where matches: (UIView) -> Bool) -> View? {
        for view in subviews {
            if matches(view), let found = view as? View { return found }
            if let found: View = view.firstDescendant(where: matches) { return found }
        }
        return nil
    }
}

import UIKit
import XCTest
@testable import HiMarkdowniOS

/// A new note takes its title as its file name, and an open document can be renamed from
/// its title bar. The text and the file stay together through both.
@MainActor
final class DocumentNamingTests: XCTestCase {
    private var root: URL!
    private var windows: [UIWindow] = []

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("naming-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        windows.forEach { $0.isHidden = true }
        windows = []
        try? FileManager.default.removeItem(at: root)
    }

    private func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
    }

    private func text(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
    }

    private func open(_ name: String, containing text: String = "# \n", isNew: Bool = false) async throws
        -> EditorViewController {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        let editor = EditorViewController(document: MarkdownUIDocument(fileURL: url))
        editor.newNote = isNew ? NewNote() : nil
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: editor)
        window.isHidden = false
        windows.append(window)
        for _ in 0..<200 where !editor.isDocumentReady { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(editor.isDocumentReady)
        return editor
    }

    private func close(_ editor: EditorViewController, keepsName: Bool = false) async -> Bool {
        await withCheckedContinuation { done in
            editor.flushAndCloseDocument(keepsName: keepsName) { done.resume(returning: $0) }
        }
    }

    private func type(_ text: String, in editor: EditorViewController) {
        let view = editor.controller.textView
        view.selectedRange = NSRange(location: min(2, view.textStorage.length), length: 0)
        view.insertText(text)
    }

    func testAnUntitledNoteTakesItsTitleWhenItCloses() async throws {
        let editor = try await open("Untitled 3.md")
        type("Trip to **Kyoto**", in: editor)
        XCTAssertEqual(editor.navigationItem.title, "Trip to Kyoto", "the bar shows the title while typing")
        let closed = await close(editor)
        XCTAssertTrue(closed)
        XCTAssertEqual(try names(), ["Trip to Kyoto.md"])
        XCTAssertEqual(try text("Trip to Kyoto.md"), "# Trip to **Kyoto**\n")
    }

    func testATitleThatIsTakenGetsANumber() async throws {
        try Data("another".utf8).write(to: root.appendingPathComponent("Kyoto.md"))
        let editor = try await open("Untitled.md")
        type("Kyoto", in: editor)
        _ = await close(editor)
        XCTAssertEqual(try names(), ["Kyoto 2.md", "Kyoto.md"])
        XCTAssertEqual(try text("Kyoto.md"), "another")
    }

    func testTheFileFollowsTheTitleWhileTheNoteIsOpen() async throws {
        let editor = try await open("Untitled.md")
        type("Kyot", in: editor)
        await editor.takeNameFromTitle()
        XCTAssertEqual(try names(), ["Kyot.md"])
        editor.controller.textView.selectedRange = NSRange(location: 6, length: 0)
        editor.controller.textView.insertText("o")
        _ = await close(editor)
        XCTAssertEqual(try names(), ["Kyoto.md"])
        XCTAssertEqual(try text("Kyoto.md"), "# Kyoto\n")
    }

    func testANamedDocumentKeepsItsName() async throws {
        let editor = try await open("Notes.md")
        type("Something else", in: editor)
        XCTAssertEqual(editor.navigationItem.title, "Notes")
        _ = await close(editor)
        XCTAssertEqual(try names(), ["Notes.md"])
    }

    func testAChangeToTheFileFindsItUnderTheNameItKnows() async throws {
        let editor = try await open("Untitled.md")
        type("Kyoto", in: editor)
        _ = await close(editor, keepsName: true)
        XCTAssertEqual(try names(), ["Untitled.md"])
        XCTAssertEqual(try text("Untitled.md"), "# Kyoto\n")
    }

    func testANoteLeftWithoutAWordDisappears() async throws {
        let new = try await open("Untitled.md", isNew: true)
        _ = await close(new)
        XCTAssertEqual(try names(), [])
        let older = try await open("Untitled.md")
        _ = await close(older)
        XCTAssertEqual(try names(), ["Untitled.md"], "a file that was there before stays")
    }

    /// A tap can arrive while the list is still sliding back in.
    func testADocumentOpenedDuringTheReturnToTheListAppears() async throws {
        let first = root.appendingPathComponent("First.md"), second = root.appendingPathComponent("Second.md")
        for file in [first, second] { try Data("text\n".utf8).write(to: file) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "naming-\(UUID().uuidString)"))
        let split = WorkspaceSplitViewController(locations: OutsideLocations(defaults: defaults))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = split
        window.isHidden = false
        windows.append(window)
        func wait(_ done: () -> Bool) async throws {
            for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        }
        try await wait { split.view.window != nil }
        split.openDocument(first)
        try await wait { split.openEditor(for: first)?.isDocumentReady == true }
        try await Task.sleep(for: .milliseconds(700))
        split.closeCurrentDocument()
        try await wait { split.rootBrowser.navigationController?.transitionCoordinator != nil }
        split.openDocument(second)
        try await wait { split.openEditor(for: second)?.viewIfLoaded?.window != nil }
        XCTAssertNotNil(split.openEditor(for: second)?.viewIfLoaded?.window)
        try await wait { split.openEditor(for: second)?.isDocumentReady == true }
        XCTAssertEqual(split.openEditor(for: second)?.isDocumentReady, true)
        split.closeCurrentDocument()
        try await wait { split.openEditor(for: second) == nil }
    }

    func testRenamingFromTheTitleBar() async throws {
        try Data("another".utf8).write(to: root.appendingPathComponent("Taken.md"))
        let editor = try await open("Untitled.markdown")
        type("Draft", in: editor)
        func rename(to name: String) async throws {
            editor.navigationItem(editor.navigationItem, didEndRenamingWith: name)
            try await Task.sleep(for: .milliseconds(400))
        }
        try await rename(to: "Shopping / week 3")
        XCTAssertEqual(try names(), ["Shopping week 3.markdown", "Taken.md"])
        XCTAssertEqual(editor.navigationItem.title, "Shopping week 3")
        try await rename(to: "  ")
        XCTAssertEqual(editor.navigationItem.title, "Shopping week 3")
        // The person chose this name, so the title does not replace it.
        type("Other ", in: editor)
        _ = await close(editor)
        XCTAssertEqual(try names(), ["Shopping week 3.markdown", "Taken.md"])
        XCTAssertEqual(try text("Shopping week 3.markdown"), "# Other Draft\n")
    }

    func testATakenNameLeavesBothFilesAlone() async throws {
        try Data("another".utf8).write(to: root.appendingPathComponent("Taken.md"))
        let editor = try await open("Mine.md", containing: "mine\n")
        editor.navigationItem(editor.navigationItem, didEndRenamingWith: "Taken")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(editor.navigationItem.title, "Mine")
        XCTAssertTrue(editor.presentedViewController is UIAlertController)
        XCTAssertEqual(try text("Taken.md"), "another")
        XCTAssertEqual(try text("Mine.md"), "mine\n")
        editor.dismiss(animated: false)
        _ = await close(editor)
    }

    func testNamesFromTitles() {
        func name(_ source: String) -> String? { EditorViewController.name(fromTitleOf: source) }
        XCTAssertNil(name("# \n"))
        XCTAssertNil(name("---\n\n***\n"))
        XCTAssertEqual(name("\n\n## Plan `b` for [Ana](https://example.com)\n"), "Plan b for Ana")
        XCTAssertEqual(name("- milk\n- eggs"), "milk")
        XCTAssertEqual(name("# 京都之行：第一天"), "京都之行：第一天")
        XCTAssertEqual(name("# ../../etc/passwd"), "etc passwd")
        let long = String(repeating: "word ", count: 40)
        XCTAssertEqual(name(long), String(repeating: "word ", count: 12).trimmingCharacters(in: .whitespaces))
        XCTAssertEqual(name(String(repeating: "字", count: 200))?.count, 60)
    }
}

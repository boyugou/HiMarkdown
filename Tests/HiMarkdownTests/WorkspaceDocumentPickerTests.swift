import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class WorkspaceDocumentPickerTests: XCTestCase {
    func testQuickOpenKeepsThePreviousSelectionBehindTheSheetUntilTheNewEditorIsReady() async throws {
        let app = try HiddenWindowsApp(hostsWorkspacePicker: true)
        defer { app.end() }
        let old = try app.file("Old.md", "Keep this note")
        let next = try app.file("Visit.md", "Describe the river")
        let window = try await app.open(.files([old], folder: app.folder(app.directory)), showing: ["Old.md"])
        let host = try XCTUnwrap(window.window)
        host.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        host.orderBack(nil)
        defer { host.orderOut(nil) }
        let editor = try app.editor(in: window)
        host.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: 5, length: 4))

        app.disk.holdNextLoad(of: next)
        defer { app.disk.letGo(next) }
        app.command(.showHiMarkdownQuickOpen, in: window)
        try await app.wait("the Quick Open input") { host.attachedSheet?.firstResponder is NSTextView }
        let sheet = try XCTUnwrap(host.attachedSheet)
        let field = try XCTUnwrap(sheet.firstResponder as? NSTextView)
        field.insertText("Visit", replacementRange: field.selectedRange())
        field.insertNewline(nil)
        try await app.wait("a read of Visit.md") { app.disk.isWaiting(for: next) }
        XCTAssertTrue(host.attachedSheet === sheet)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 5, length: 4))

        app.disk.letGo(next)
        try await app.wait("the chosen note with the keyboard") {
            guard host.attachedSheet == nil, window.active?.displayName == "Visit.md" else { return false }
            let view = try app.editor(in: window)
            return view.string == "Describe the river" && host.firstResponder === view
        }
        let target = try app.editor(in: window)
        target.insertText("!", replacementRange: target.selectedRange())
        XCTAssertTrue(window.active?.text.contains("!") == true)
        XCTAssertEqual(window.documents.first?.text, "Keep this note")
    }
}

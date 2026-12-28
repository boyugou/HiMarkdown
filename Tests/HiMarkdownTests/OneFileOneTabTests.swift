import AppKit
import XCTest
@testable import HiMarkdown

/// One file is open in one tab of one window, however its path is spelled.
final class OneFileOneTabTests: HiddenWindowsTestCase {
    private func link(to file: URL) throws -> URL {
        let link = app.url("Link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        return link
    }

    func testTwoWindowsThatReadOneFileAtTheSameTimeOpenItOnce() async throws {
        let file = try app.file("Plan.md", "The plan"), link = try link(to: file)
        app.disk.holdNextLoad(of: file)
        app.disk.holdNextLoad(of: link)
        app.windows.open(.files([file]))
        app.windows.open(.files([link]))
        app.disk.letGo(file)
        try await app.wait("the first window has it") { self.app.windows.windows.first?.names == ["Plan.md"] }
        app.disk.letGo(link)
        try await app.wait("it comes forward") { !self.app.broughtForward.isEmpty }
        XCTAssertEqual(app.broughtForward, [app.windows.windows.first?.window])
        XCTAssertEqual(app.windows.windows.flatMap(\.documents).filter { $0.fileURL != nil }.count, 1)
    }

    /// Someone types while the file is being read, so it opens in the background.
    func testAnotherSpellingInTheBackgroundIsNotASecondTab() async throws {
        let file = try app.file("Plan.md", "The plan"), other = try app.file("other.md", "Other")
        let link = try link(to: file)
        let window = try await app.open(.files([file, other]), showing: ["Plan.md", "other.md"])
        app.disk.holdNextLoad(of: link)
        app.command(.openHiMarkdownFileURL, in: window, object: link)
        try app.type(" text", in: window)
        app.disk.letGo(link)
        try await app.waitForDebounce()
        XCTAssertEqual(window.names, ["Plan.md", "other.md"])
        XCTAssertEqual(window.active?.displayName, "other.md")
    }

    func testAnotherSpellingShowsTheTabAndKeepsItsPath() async throws {
        let file = try app.file("Plan.md", "The plan"), other = try app.file("other.md", "Other")
        var spellings = [try link(to: file)]
        if app.exists(app.url("PLAN.md")) { spellings.append(app.url("PLAN.md")) }
        let window = try await app.open(.files([file, other]), showing: ["Plan.md", "other.md"])
        for spelling in spellings {
            window.actions?.show(window.documents[1].sessionID, nil)
            app.command(.openHiMarkdownFileURL, in: window, object: spelling)
            try await app.wait("the tab is in front") { window.active?.displayName == "Plan.md" }
            XCTAssertEqual(window.documents.map(\.fileURL?.path), [file.path, other.path])
        }
    }

    func testANewDocumentReplacesTheEmptyWindow() async throws {
        let a = try app.file("a.md", "First")
        let window = try await app.open(.files([a]), showing: ["a.md"])
        app.command(.closeHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["Untitled.md"], "the window offers what to open next")
        app.command(.newHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["Untitled.md"], "one new document, not two")
        app.command(.newHiMarkdownDocument, in: window)
        XCTAssertEqual(window.documents.count, 2, "a second one is asked for")
        app.command(.reopenClosedHiMarkdownDocument, in: window)
        XCTAssertEqual(window.active?.displayName, "a.md", "the closed document can still be opened again")
    }
}

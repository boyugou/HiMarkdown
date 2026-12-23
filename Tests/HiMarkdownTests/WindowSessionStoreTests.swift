import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class WindowSessionStoreTests: XCTestCase {
    private nonisolated(unsafe) var directory: URL!
    private var file: URL { directory.appendingPathComponent("Support/Windows.json") }

    override func setUpWithError() throws {
        directory = try makeMarkdownTextViewTemporaryDirectory()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testSessionsOfAllOpenWindowsReturnWithTheirPlaces() throws {
        let first = UUID(), second = UUID()
        let position = try JSONDecoder().decode(EditorDocumentPosition.self, from: Data(#"""
        {"selection": [[12, 3]], "line": 40, "offsetInLine": 7, "distanceFromTop": -12.5, "horizontalOrigin": 3}
        """#.utf8))
        let session = WindowSession(
            tabs: [.init(path: "/tmp/a.md", position: position), .init(path: "/tmp/b.md")],
            activeTab: 1, folderPath: "/tmp", isSidebarVisible: true
        )
        let store = WindowSessionStore(file: file)
        store.finish([first: session, second: WindowSession()])

        let nextRun = WindowSessionStore(file: file)
        XCTAssertEqual(nextRun.claim(first), session)
        XCTAssertEqual(nextRun.claim(second), WindowSession())
        XCTAssertNil(nextRun.claim(UUID()))
        let restored = position.viewport.anchor
        XCTAssertEqual(restored?.sourceLine, 40)
        XCTAssertEqual(restored?.offsetInLine, 7)
        XCTAssertEqual(restored?.yInViewport, -12.5)
        XCTAssertEqual(position.ranges, [NSValue(range: NSRange(location: 12, length: 3))])
    }

    func testDamagedFileStartsWithoutSessions() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let id = UUID()
        let store = WindowSessionStore(file: file)
        XCTAssertNil(store.claim(id))
        store.finish([id: WindowSession(folderPath: "/tmp")])
        XCTAssertEqual(WindowSessionStore(file: file).claim(id)?.folderPath, "/tmp")
    }

    /// Windows return one after another. A crash in between must not lose the
    /// ones that have not returned yet.
    func testWindowsThatHaveNotReturnedYetSurviveASecondCrash() {
        let first = UUID(), second = UUID()
        WindowSessionStore(file: file).finish([
            first: WindowSession(folderPath: "/tmp/first"), second: WindowSession(folderPath: "/tmp/second")
        ])
        let run = WindowSessionStore(file: file)
        _ = run.claim(first)
        run.update(WindowSession(folderPath: "/tmp/new"), for: first)
        run.waitUntilWritten()

        let nextRun = WindowSessionStore(file: file)
        XCTAssertEqual(nextRun.claim(first)?.folderPath, "/tmp/new")
        XCTAssertEqual(nextRun.claim(second)?.folderPath, "/tmp/second")
    }

    func testClosingWindowsWhileTheAppQuitsKeepsThem() {
        let id = UUID()
        let store = WindowSessionStore(file: file)
        store.finish([id: WindowSession(folderPath: "/tmp")])
        store.update(WindowSession(), for: id)
        store.remove(id)
        store.waitUntilWritten()
        XCTAssertEqual(WindowSessionStore(file: file).claim(id)?.folderPath, "/tmp")
    }

    /// Unsaved text belongs to crash recovery; naming its file here too would
    /// open it a second time.
    func testDocumentsWithoutAFileOfTheirOwnAreLeftOut() {
        var workspace = MarkdownDocumentWorkspace()
        let draft = URL(fileURLWithPath: "/tmp/Untitled.md")
        workspace.addOrActivate(MarkdownDocument(
            displayName: "Untitled.md", text: "Draft", fileURL: draft, savedText: "Draft",
            loadedFileModificationDate: nil, isAutosavedUntitled: true
        ))
        for name in ["a.md", "b.md"] {
            workspace.addOrActivate(MarkdownDocument(
                displayName: name, text: "", fileURL: URL(fileURLWithPath: "/tmp/\(name)"), savedText: "",
                loadedFileModificationDate: nil
            ))
        }
        workspace.addNew(MarkdownDocument(
            displayName: "New.md", text: "Text", fileURL: nil, savedText: "", loadedFileModificationDate: nil
        ))
        workspace.setActive(id: workspace.documents[2].sessionID)

        let session = WindowSession(
            workspace: workspace, positions: EditorDocumentPositions(), folderPath: nil, isSidebarVisible: true
        )
        XCTAssertEqual(session.tabs.map(\.path), ["/tmp/a.md", "/tmp/b.md"])
        XCTAssertEqual(session.activeTab, 1)
    }
}

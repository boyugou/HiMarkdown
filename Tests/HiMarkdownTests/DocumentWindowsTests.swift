import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class DocumentWindowsTests: XCTestCase {
    private var opened: [UUID] = []
    private var broughtForward: [NSWindow] = []

    // MARK: Commands without a window

    func testOpeningCommandsOpenAWindowWhenNoneIsLeft() throws {
        let file = URL(fileURLWithPath: "/tmp/notes/a.md")
        let folder = URL(fileURLWithPath: "/tmp/notes", isDirectory: true)
        let cases: [(Notification.Name, Any?, (DocumentWindowRequest?) -> Bool)] = [
            (.newHiMarkdownDocument, nil, { if case .newDocument = $0 { true } else { false } }),
            (.openHiMarkdownDocument, nil, { if case .files([file], _) = $0 { true } else { false } }),
            (.openHiMarkdownFolder, nil, { if case .folder(folder) = $0 { true } else { false } }),
            (.openHiMarkdownFolder, file, { if case .folder(file) = $0 { true } else { false } }),
            (.openHiMarkdownFileURL, file, { if case .files([file], _) = $0 { true } else { false } })
        ]
        for (command, object, isExpected) in cases {
            let windows = makeWindows(file: file, folder: folder)
            let last = FakeWindow()
            windows.register(last.document)
            XCTAssertFalse(windows.perform(command, object: object, keyWindow: last.window), "the window does it")
            windows.unregister(last.document)

            XCTAssertTrue(windows.perform(command, object: object, keyWindow: nil))
            let request = windows.takeRequest(for: DocumentWindow(id: try XCTUnwrap(opened.last)))
            XCTAssertTrue(isExpected(request), "\(command.rawValue) started with \(String(describing: request))")
        }
    }

    func testCancelledPanelOpensNoWindow() {
        let windows = makeWindows()
        closeLastWindow(of: windows)
        XCTAssertTrue(windows.perform(.openHiMarkdownDocument, keyWindow: nil))
        XCTAssertTrue(windows.perform(.openHiMarkdownFolder, keyWindow: nil))
        XCTAssertEqual(opened, [])
    }

    func testCommandsOfADocumentOpenNoWindow() {
        let windows = makeWindows()
        closeLastWindow(of: windows)
        XCTAssertFalse(windows.perform(.saveHiMarkdownDocument, keyWindow: nil))
        XCTAssertEqual(opened, [])
    }

    func testNewWindowStartsEmptyBesideAnOpenOne() throws {
        let windows = makeWindows()
        windows.register(FakeWindow().document)
        XCTAssertTrue(windows.perform(.newHiMarkdownWindow, keyWindow: nil))
        guard case .empty = windows.takeRequest(for: DocumentWindow(id: try XCTUnwrap(opened.last))) else {
            return XCTFail("A new window starts without a document")
        }
        XCTAssertNil(windows.takeRequest(for: DocumentWindow(id: opened[0])), "a request is used once")
    }

    /// Files from Finder wait in a queue that only a window can empty.
    func testWaitingFilesOpenAWindowOnlyWhenNoneWillCome() {
        let windows = makeWindows()
        windows.openWindowForWaitingContent()
        XCTAssertEqual(opened.count, 0, "the system opens the first window of a launch")

        let window = FakeWindow()
        windows.register(window.document)
        windows.openWindowForWaitingContent()
        XCTAssertEqual(opened.count, 0)

        windows.unregister(window.document)
        windows.openWindowForWaitingContent()
        windows.openWindowForWaitingContent()
        XCTAssertEqual(opened.count, 1, "the second file goes to the window that is on its way")
    }

    // MARK: Closing

    func testCloseLeavesADocumentToItsWindowAndClosesAnythingElse() {
        let windows = makeWindows()
        let full = FakeWindow([.example()])
        let empty = FakeWindow()
        let settings = ClosingWindow()
        [full, empty].forEach { windows.register($0.document) }

        XCTAssertFalse(windows.perform(.closeHiMarkdownDocument, keyWindow: full.window))
        XCTAssertEqual(full.window.closeRequests, 0)

        XCTAssertTrue(windows.perform(.closeHiMarkdownDocument, keyWindow: empty.window))
        XCTAssertEqual(empty.window.closeRequests, 1)

        XCTAssertTrue(windows.perform(.closeHiMarkdownDocument, keyWindow: settings))
        XCTAssertEqual(settings.closeRequests, 1)
    }

    func testCloseWindowClosesTheKeyWindowWithItsDocuments() {
        let windows = makeWindows()
        let full = FakeWindow([.example(), .example()])
        windows.register(full.document)
        XCTAssertTrue(windows.perform(.closeHiMarkdownWindow, keyWindow: full.window))
        XCTAssertEqual(full.window.closeRequests, 1)
        XCTAssertTrue(windows.perform(.closeHiMarkdownWindow, keyWindow: nil))
    }

    // MARK: One file, one tab

    func testOwnerFindsAFileInAnyWindowUnderAnySpelling() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Plan.md")
        try "Plan".write(to: file, atomically: true, encoding: .utf8)
        let link = directory.appendingPathComponent("Link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

        let windows = makeWindows()
        let first = FakeWindow([.example()])
        let second = FakeWindow([.example(), .example(at: file)])
        [first, second].forEach { windows.register($0.document) }

        for spelling in [file, link, directory.appendingPathComponent("../\(directory.lastPathComponent)/Plan.md")] {
            let owner = try XCTUnwrap(windows.owner(of: spelling), spelling.path)
            XCTAssertTrue(owner.window === second.document)
            XCTAssertEqual(owner.session, second.documents[1].sessionID)
        }
        XCTAssertNil(windows.owner(of: file, except: second.documents[1].sessionID))
        XCTAssertNil(windows.owner(of: directory.appendingPathComponent("Other.md")))

        windows.unregister(second.document)
        XCTAssertNil(windows.owner(of: file), "a closed window owns nothing")
    }

    func testFilesWhoseNamesDifferInCaseAreOneFileOnlyIfTheVolumeSaysSo() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Plan.md")
        let other = directory.appendingPathComponent("plan.md")
        try "Plan".write(to: file, atomically: true, encoding: .utf8)
        let ignoresCase = FileManager.default.fileExists(atPath: other.path)
        XCTAssertEqual(file.isSameDocument(as: other), ignoresCase)

        var paths = DocumentPathIndex<UUID>()
        let session = UUID()
        XCTAssertNil(paths.register(session, at: file))
        XCTAssertEqual(paths.register(UUID(), at: other), ignoresCase ? session : nil)
    }

    func testShowActivatesTheTabAndBringsItsWindowForward() {
        let windows = makeWindows()
        let window = FakeWindow([.example(), .example()])
        windows.register(window.document)
        windows.show(window.documents[1].sessionID, in: window.document, destination: .heading("goals"))
        XCTAssertEqual(window.shown.map(\.0), [window.documents[1].sessionID])
        XCTAssertEqual(window.shown.map(\.1), [.heading("goals")])
        XCTAssertEqual(broughtForward, [window.window])
    }

    // MARK: Files that move

    func testAChangeWaitsForEveryWindowThatWritesInTheFolder() {
        let windows = makeWindows()
        let folder = URL(fileURLWithPath: "/tmp/notes", isDirectory: true)
        let inside = FakeWindow([.example(at: folder.appendingPathComponent("a.md"))])
        let alsoInside = FakeWindow([.example(at: folder.appendingPathComponent("sub/b.md")), .example()])
        let outside = FakeWindow([.example(at: URL(fileURLWithPath: "/tmp/notes-2/c.md"))])
        [inside, alsoInside, outside].forEach { windows.register($0.document) }
        [inside, alsoInside, outside].forEach { $0.beginWriting() }

        var changes = 0
        windows.changeFiles(at: [folder], { changes += 1 }, failed: { _ in XCTFail("nothing failed") })
        XCTAssertTrue(windows.fileWork.holds(inside.documents[0].sessionID))
        XCTAssertTrue(windows.fileWork.holds(alsoInside.documents[0].sessionID))
        XCTAssertFalse(windows.fileWork.holds(alsoInside.documents[1].sessionID), "it is in no folder")
        XCTAssertFalse(windows.fileWork.holds(outside.documents[0].sessionID), "it is in another folder")

        alsoInside.finishWriting()
        windows.fileWork.performReadyWork()
        XCTAssertEqual(changes, 0, "the other window is still writing")
        inside.finishWriting()
        windows.fileWork.performReadyWork()
        XCTAssertEqual(changes, 1)
        XCTAssertFalse(windows.fileWork.holds(inside.documents[0].sessionID))
    }

    func testChangesOfOneFolderKeepTheirOrderAndOthersDoNotWait() {
        let windows = makeWindows()
        let notes = URL(fileURLWithPath: "/tmp/notes", isDirectory: true)
        let other = URL(fileURLWithPath: "/tmp/other", isDirectory: true)
        let window = FakeWindow([.example(at: notes.appendingPathComponent("a.md"))])
        windows.register(window.document)
        window.beginWriting()

        var order: [String] = []
        windows.changeFiles(at: [notes], { order.append("first") }, failed: { _ in })
        windows.changeFiles(at: [notes.appendingPathComponent("a.md")], { order.append("second") }, failed: { _ in })
        windows.changeFiles(at: [other], { order.append("other") }, failed: { _ in })
        XCTAssertEqual(order, ["other"])
        window.finishWriting()
        windows.fileWork.performReadyWork()
        XCTAssertEqual(order, ["other", "first", "second"])
    }

    func testAFailedChangeIsReportedAfterSavingGoesOn() {
        let windows = makeWindows()
        let file = URL(fileURLWithPath: "/tmp/notes/a.md")
        let window = FakeWindow([.example(at: file)])
        windows.register(window.document)
        var reported = false
        windows.relocate([file], { _ in throw CocoaError(.fileWriteNoPermission) }, failed: { _ in
            reported = true
            XCTAssertFalse(windows.fileWork.holds(window.documents[0].sessionID))
        })
        XCTAssertTrue(reported)
        XCTAssertEqual(window.followed, [], "nothing has moved")
    }

    // MARK: Sessions

    func testAClosedWindowDoesNotReturnAndOpenOnesDo() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Windows.json")
        let windows = DocumentWindows(sessions: WindowSessionStore(file: file))
        let kept = FakeWindow([.example(at: URL(fileURLWithPath: "/tmp/kept.md"))])
        let closed = FakeWindow([.example(at: URL(fileURLWithPath: "/tmp/closed.md"))])
        for window in [kept, closed] {
            windows.register(window.document)
            windows.saveSession(of: window.document)
        }
        windows.unregister(closed.document)
        windows.finishSessions()

        let nextLaunch = DocumentWindows(sessions: WindowSessionStore(file: file))
        XCTAssertNil(nextLaunch.claimSession(for: closed.document))
        let session = try XCTUnwrap(nextLaunch.claimSession(for: kept.document))
        XCTAssertEqual(session.tabs.map(\.path), ["/tmp/kept.md"])
        XCTAssertNil(nextLaunch.claimSession(for: kept.document), "a session returns once")
    }

    // MARK: Support

    private func makeWindows(file: URL? = nil, folder: URL? = nil) -> DocumentWindows {
        let windows = DocumentWindows(
            bringForward: { [unowned self] in broughtForward.append($0) },
            chooseFile: { file }, chooseFolder: { folder }
        )
        windows.openWindow = { [unowned self] in opened.append($0) }
        return windows
    }

    private func closeLastWindow(of windows: DocumentWindows) {
        let window = FakeWindow()
        windows.register(window.document)
        windows.unregister(window.document)
    }
}

private final class ClosingWindow: NSWindow {
    var closeRequests = 0

    init() {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
    }

    override func performClose(_ sender: Any?) { closeRequests += 1 }
}

/// Writes that end when the test says so. Used on the main thread only.
private final class HeldWrites: @unchecked Sendable {
    private var writes: [@Sendable () -> Void] = []

    var io: AutoSaveIO {
        AutoSaveIO(
            enqueue: { [self] in writes.append($0) }, barrier: {},
            deliverOnMain: { work in MainActor.assumeIsolated { work() } }
        )
    }

    func finish() {
        let finished = writes
        writes = []
        finished.forEach { $0() }
    }
}

@MainActor
private final class FakeWindow {
    let window = ClosingWindow()
    let document = DocumentWindow()
    let documents: [MarkdownDocument]
    var shown: [(UUID, WorkspaceDestination?)] = []
    var followed: [URL] = []
    private let autoSave: AutoSaveScheduler
    private let held: HeldWrites
    private let host = HostingWindowBox(receivesExternalFiles: true)

    init(_ documents: [MarkdownDocument] = []) {
        self.documents = documents
        let queue = HeldWrites()
        held = queue
        autoSave = AutoSaveScheduler(schedule: { $0() }, io: queue.io)
        host.window = window
        document.host = host
        var workspace = MarkdownDocumentWorkspace()
        for item in documents { workspace.addOrActivate(item) }
        document.actions = DocumentWindow.Actions(
            workspace: { workspace },
            session: { [positions = document.positions] in
                WindowSession(
                    workspace: workspace, positions: positions, folderPath: nil, isSidebarVisible: false
                )
            },
            show: { [unowned self] id, destination in shown.append((id, destination)) },
            offer: { _ in nil },
            receive: { _, _ in },
            giveUp: { _ in },
            autoSave: autoSave,
            follow: { [weak self] _ in FileFollower(
                moves: { _ in [] },
                follow: { place, _ in self?.followed.append(place) }
            ) },
            relink: { _ in FileFollower(moves: { _ in [] }, follow: { _, _ in }) }, lookForFileChanges: {}
        )
    }

    /// Every document is on its way to the disk until `finishWriting`.
    func beginWriting() {
        for var document in documents {
            document.text += " edited"
            autoSave.requestAutoSave(
                document, allowsUntitledDocuments: true,
                write: { DocumentAutoSaveResult(document: $0, alert: nil) }, applyResult: { _, _ in }
            )
        }
    }

    func finishWriting() { held.finish() }
}

private extension MarkdownDocument {
    static func example(at url: URL? = nil) -> MarkdownDocument {
        MarkdownDocument(
            displayName: url?.lastPathComponent ?? "Untitled.md", text: "Text", fileURL: url,
            savedText: url == nil ? "" : "Text", loadedFileModificationDate: nil
        )
    }
}

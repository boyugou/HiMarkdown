import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AppDelegateTests: XCTestCase {
    @MainActor
    func testLaunchRecordsLifecycleDiagnostic() {
        let recorder = AppDiagnosticsRecorder()
        let delegate = AppDelegate(
            activateApplication: {},
            diagnostics: AppDiagnostics(record: recorder.record)
        )

        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))

        XCTAssertEqual(recorder.events, ["launched"])
    }

    @MainActor
    func testFinderSelectionIsDeliveredAsOneBatchToOneWindow() {
        let firstURL = URL(fileURLWithPath: "/tmp/First.md")
        let secondURL = URL(fileURLWithPath: "/tmp/Second.md")
        let diagnosticsRecorder = AppDiagnosticsRecorder()
        let pendingURLs = PendingExternalOpenURLs()
        let delegate = AppDelegate(
            pendingExternalOpenURLs: pendingURLs,
            diagnostics: AppDiagnostics(record: diagnosticsRecorder.record)
        )
        let notificationRecorder = OpenURLNotificationRecorder()

        let observers = (0..<2).map { _ in
            NotificationCenter.default.addObserver(
                forName: .openHiMarkdownExternalFiles, object: pendingURLs, queue: nil
            ) { notification in
                notificationRecorder.record((notification.object as? PendingExternalOpenURLs)?.drain() ?? [])
            }
        }
        defer {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
        }

        delegate.application(NSApplication.shared, open: [firstURL, secondURL])

        // Every supported file opens in its own tab; Finder's multi-file
        // Open With must not drop all but the first.
        XCTAssertEqual(notificationRecorder.observedBatches, [[firstURL, secondURL]])
        XCTAssertEqual(pendingURLs.drain(), [])
        XCTAssertEqual(diagnosticsRecorder.events, ["openedExternalDocument"])
    }

    func testPendingExternalOpenURLsDeduplicatesAndDrains() {
        let url = URL(fileURLWithPath: "/tmp/Note.md")
        let pendingURLs = PendingExternalOpenURLs()

        pendingURLs.enqueue([url, url])
        pendingURLs.enqueue([url])

        XCTAssertEqual(pendingURLs.drain(), [url])
        XCTAssertEqual(pendingURLs.drain(), [])
    }

    func testLastRepeatDeterminesTheOrderForPendingFinderOpens() {
        let first = URL(fileURLWithPath: "/tmp/First.md")
        let second = URL(fileURLWithPath: "/tmp/Second.md")
        let pending = PendingExternalOpenURLs()
        pending.enqueue([first, second])
        pending.enqueue([first])
        XCTAssertEqual(pending.drain(), [second, first])
    }

    @MainActor
    func testExternalFilesTargetTheKeyEditorOrFrontmostEditorBehindAUtilityWindow() {
        let first = HostingWindowBox(receivesExternalFiles: true)
        let second = HostingWindowBox(receivesExternalFiles: true)
        let unattached = HostingWindowBox(receivesExternalFiles: true)
        let front = NSWindow()
        let back = NSWindow()
        let utility = NSWindow()
        first.window = front
        second.window = back

        XCTAssertTrue(second.externalOpenTarget(key: back, ordered: [front, back]))
        XCTAssertFalse(first.externalOpenTarget(key: back, ordered: [front, back]))
        XCTAssertTrue(first.externalOpenTarget(key: utility, ordered: [utility, front, back]))
        XCTAssertFalse(second.externalOpenTarget(key: nil, ordered: [front, back]))
        XCTAssertFalse(unattached.externalOpenTarget(key: nil, ordered: [front, back]))
    }

    @MainActor
    func testFinderSelectionBeforeTheWindowIsReadyQueuesOnlySupportedFiles() {
        let unsupportedURL = URL(fileURLWithPath: "/tmp/Image.png")
        let markdownURL = URL(fileURLWithPath: "/tmp/Notes.markdown")
        let pending = PendingExternalOpenURLs()
        let delegate = AppDelegate(pendingExternalOpenURLs: pending)

        delegate.application(NSApplication.shared, open: [unsupportedURL, markdownURL])

        XCTAssertEqual(pending.drain(), [markdownURL])
    }

    @MainActor
    func testOpenURLsIgnoresUnsupportedFiles() {
        let pending = PendingExternalOpenURLs()
        let delegate = AppDelegate(pendingExternalOpenURLs: pending)

        delegate.application(NSApplication.shared, open: [URL(fileURLWithPath: "/tmp/Image.png")])

        XCTAssertEqual(pending.drain(), [])
    }

    @MainActor
    func testApplicationShouldTerminateCancelsWhenAWindowRefusesToClose() {
        let window = NSWindow()
        let windowDelegate = TerminationWindowDelegate(shouldClose: false)
        window.delegate = windowDelegate
        let recorder = AppDiagnosticsRecorder()
        let delegate = AppDelegate(
            windowsForTermination: { [window] },
            diagnostics: AppDiagnostics(record: recorder.record)
        )

        let reply = delegate.applicationShouldTerminate(NSApplication.shared)

        XCTAssertEqual(reply, .terminateCancel)
        XCTAssertEqual(windowDelegate.windowShouldCloseCallCount, 1)
        XCTAssertEqual(recorder.events, ["terminationCancelledForUnsavedWindow"])
    }

    @MainActor
    func testApplicationShouldTerminateContinuesWhenAllWindowsCanClose() {
        let firstWindow = NSWindow()
        let secondWindow = NSWindow()
        let firstDelegate = TerminationWindowDelegate(shouldClose: true)
        let secondDelegate = TerminationWindowDelegate(shouldClose: true)
        firstWindow.delegate = firstDelegate
        secondWindow.delegate = secondDelegate
        let recorder = AppDiagnosticsRecorder()
        let delegate = AppDelegate(
            windowsForTermination: { [firstWindow, secondWindow] },
            diagnostics: AppDiagnostics(record: recorder.record)
        )

        let reply = delegate.applicationShouldTerminate(NSApplication.shared)

        XCTAssertEqual(reply, .terminateNow)
        XCTAssertEqual(firstDelegate.windowShouldCloseCallCount, 1)
        XCTAssertEqual(secondDelegate.windowShouldCloseCallCount, 1)
        XCTAssertEqual(recorder.events, ["terminationAllowed"])
    }
}

private final class OpenURLNotificationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var batches: [[URL]] = []

    var observedBatches: [[URL]] {
        lock.withLock {
            batches
        }
    }

    func record(_ urls: [URL]) {
        lock.withLock {
            if !urls.isEmpty { batches.append(urls) }
        }
    }
}

private final class AppDiagnosticsRecorder {
    private(set) var events: [String] = []

    func record(_ eventName: String) {
        events.append(eventName)
    }
}

@MainActor
private final class TerminationWindowDelegate: NSObject, NSWindowDelegate {
    private let shouldClose: Bool
    private(set) var windowShouldCloseCallCount = 0

    init(shouldClose: Bool) {
        self.shouldClose = shouldClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        windowShouldCloseCallCount += 1
        return shouldClose
    }
}

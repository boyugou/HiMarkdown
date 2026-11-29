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
    func testOpenURLsPostsEverySupportedFileURLForDocumentLoading() {
        let firstURL = URL(fileURLWithPath: "/tmp/First.md")
        let secondURL = URL(fileURLWithPath: "/tmp/Second.md")
        let diagnosticsRecorder = AppDiagnosticsRecorder()
        let pendingURLs = PendingExternalOpenURLs()
        let delegate = AppDelegate(
            pendingExternalOpenURLs: pendingURLs,
            diagnostics: AppDiagnostics(record: diagnosticsRecorder.record)
        )
        let notificationRecorder = OpenURLNotificationRecorder()

        let observer = NotificationCenter.default.addObserver(
            forName: .openHiMarkdownFileURL,
            object: nil,
            queue: nil
        ) { notification in
            notificationRecorder.record(notification.object as? URL)
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        delegate.application(NSApplication.shared, open: [firstURL, secondURL])

        // Every supported file opens in its own tab; Finder's multi-file
        // Open With must not drop all but the first.
        XCTAssertEqual(notificationRecorder.observedURLs, [firstURL, secondURL])
        XCTAssertEqual(pendingURLs.drain(), [firstURL, secondURL])
        XCTAssertEqual(diagnosticsRecorder.events, ["openedExternalDocument"])
    }

    func testPendingExternalOpenURLsDeduplicatesAndDrains() {
        let url = URL(fileURLWithPath: "/tmp/Note.md")
        let pendingURLs = PendingExternalOpenURLs()

        pendingURLs.enqueue(url)
        pendingURLs.enqueue(url)

        XCTAssertEqual(pendingURLs.drain(), [url])
        XCTAssertEqual(pendingURLs.drain(), [])
    }

    func testPendingExternalOpenURLsCanRemoveDeliveredNotificationURL() {
        let deliveredURL = URL(fileURLWithPath: "/tmp/Delivered.md")
        let stillPendingURL = URL(fileURLWithPath: "/tmp/Pending.md")
        let pendingURLs = PendingExternalOpenURLs()

        pendingURLs.enqueue(deliveredURL)
        pendingURLs.enqueue(stillPendingURL)
        pendingURLs.remove(deliveredURL)

        XCTAssertEqual(pendingURLs.drain(), [stillPendingURL])
    }

    @MainActor
    func testOpenURLsPostsFirstSupportedMarkdownURL() {
        let unsupportedURL = URL(fileURLWithPath: "/tmp/Image.png")
        let markdownURL = URL(fileURLWithPath: "/tmp/Notes.markdown")
        let delegate = AppDelegate()
        let recorder = OpenURLNotificationRecorder()

        let observer = NotificationCenter.default.addObserver(
            forName: .openHiMarkdownFileURL,
            object: nil,
            queue: nil
        ) { notification in
            recorder.record(notification.object as? URL)
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        delegate.application(NSApplication.shared, open: [unsupportedURL, markdownURL])

        XCTAssertEqual(recorder.observedURLs, [markdownURL])
    }

    @MainActor
    func testOpenURLsIgnoresUnsupportedFiles() {
        let delegate = AppDelegate()
        let recorder = OpenURLNotificationRecorder()

        let observer = NotificationCenter.default.addObserver(
            forName: .openHiMarkdownFileURL,
            object: nil,
            queue: nil
        ) { notification in
            recorder.record(notification.object as? URL)
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        delegate.application(NSApplication.shared, open: [URL(fileURLWithPath: "/tmp/Image.png")])

        XCTAssertEqual(recorder.observedURLs, [])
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
    private var urls: [URL] = []

    var observedURLs: [URL] {
        lock.withLock {
            urls
        }
    }

    func record(_ url: URL?) {
        lock.withLock {
            if let url { urls.append(url) }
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

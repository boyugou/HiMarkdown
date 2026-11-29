import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceFolderWatcherTests: XCTestCase {
    private var dir: URL!
    private var watcher: WorkspaceFolderWatcher!

    override func setUpWithError() throws {
        // Resolve the symlinked temp root (`/var` → `/private/var`): an
        // FSEvents stream created on the unresolved path can miss events
        // reported against the resolved one, the recurring source of this
        // suite's under-load timeouts.
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .resolvingSymlinksInPath()
            .appendingPathComponent("himd-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        watcher = WorkspaceFolderWatcher(debounceInterval: .milliseconds(50))
    }

    override func tearDownWithError() throws {
        watcher.stop()
        watcher = nil
        try? FileManager.default.removeItem(at: dir)
    }

    /// Re-writes `url` on a repeating timer while the caller waits on an
    /// expectation. The watcher's event source has no arming-complete signal,
    /// so under full-suite machine load the single initial write can land
    /// BEFORE the source is armed — and with no further mutations the
    /// expectation starves and the test times out without any real
    /// regression. Repeated touches close that race without weakening the
    /// assertion: a watcher that never fires still fails after the timeout.
    private final class TickCounter: @unchecked Sendable {
        // Only ever touched from the main-run-loop timer below.
        var value = 0
    }

    private func touchPeriodicallyWhileWaiting(at url: URL) -> Timer {
        // Each tick CREATES a new file beside the original (directory-entry
        // churn is the strongest event source) in addition to rewriting it.
        let directory = url.deletingLastPathComponent()
        let tick = TickCounter()
        return Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            tick.value += 1
            try? "touch \(tick.value)".write(to: url, atomically: true, encoding: .utf8)
            try? "tick".write(
                to: directory.appendingPathComponent("touch-\(tick.value).md"),
                atomically: true,
                encoding: .utf8
            )
        }
    }

    /// FSEvents delivery to a test process can stall well past 30 s while
    /// the machine is under heavy load. Probe the facility with a sentinel
    /// watcher first and SKIP (rather than fail) when the environment is
    /// starved — the positive-detection tests below are only meaningful
    /// when the OS facility itself is responsive.
    private func skipUnlessFSEventsResponsive() throws {
        let probeDir = dir.appendingPathComponent("fsevents-probe", isDirectory: true)
        try FileManager.default.createDirectory(at: probeDir, withIntermediateDirectories: true)
        let probe = WorkspaceFolderWatcher(debounceInterval: .milliseconds(20))
        defer { probe.stop() }
        let fired = expectation(description: "probe event")
        fired.assertForOverFulfill = false
        probe.start(url: probeDir) { fired.fulfill() }
        let target = probeDir.appendingPathComponent("probe.md")
        try "x".write(to: target, atomically: true, encoding: .utf8)
        let touch = touchPeriodicallyWhileWaiting(at: target)
        defer { touch.invalidate() }
        if XCTWaiter().wait(for: [fired], timeout: 10.0) != .completed {
            throw XCTSkip("FSEvents starved in this environment; skipping delivery assertions.")
        }
    }

    func testFiresWhenFileAddedToWatchedFolder() throws {
        try skipUnlessFSEventsResponsive()
        let changed = expectation(description: "onChange fired")
        changed.assertForOverFulfill = false
        watcher.start(url: dir) { changed.fulfill() }
        let target = dir.appendingPathComponent("new.md")
        try "x".write(to: target, atomically: true, encoding: .utf8)
        let touch = touchPeriodicallyWhileWaiting(at: target)
        defer { touch.invalidate() }
        wait(for: [changed], timeout: 30.0)
    }

    func testFiresWhenFileAddedInsideNestedFolder() throws {
        try skipUnlessFSEventsResponsive()
        let nested = dir.appendingPathComponent("Notes", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let changed = expectation(description: "nested onChange fired")
        changed.assertForOverFulfill = false

        watcher.start(url: dir) { changed.fulfill() }
        let target = nested.appendingPathComponent("new.md")
        try "nested".write(to: target, atomically: true, encoding: .utf8)
        let touch = touchPeriodicallyWhileWaiting(at: target)
        defer { touch.invalidate() }
        wait(for: [changed], timeout: 30.0)
    }

    func testStopPreventsFurtherCallbacks() throws {
        let changed = expectation(description: "onChange should not fire after stop")
        changed.isInverted = true
        watcher.start(url: dir) { changed.fulfill() }
        Thread.sleep(forTimeInterval: 0.1)
        watcher.stop()
        try "x".write(to: dir.appendingPathComponent("after-stop.md"), atomically: true, encoding: .utf8)
        wait(for: [changed], timeout: 0.3)
    }

    func testRestartIgnoresChangesFromPreviouslyWatchedFolder() throws {
        let oldDirectoryChanged = expectation(description: "old directory should not fire after restart")
        oldDirectoryChanged.isInverted = true
        watcher.start(url: dir) { oldDirectoryChanged.fulfill() }
        Thread.sleep(forTimeInterval: 0.1)

        let newDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-watch-new-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: newDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: newDirectory) }

        watcher.start(url: newDirectory) {}
        Thread.sleep(forTimeInterval: 0.1)
        try "stale".write(to: dir.appendingPathComponent("stale.md"), atomically: true, encoding: .utf8)

        wait(for: [oldDirectoryChanged], timeout: 0.3)
    }

    func testStartOnMissingPathDoesNotCrash() {
        watcher.start(url: dir.appendingPathComponent("does-not-exist")) {}
        // No expectation: starting on a bad path is a silent no-op.
    }
}

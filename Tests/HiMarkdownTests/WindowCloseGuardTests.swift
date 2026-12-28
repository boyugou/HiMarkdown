import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class WindowCloseGuardTests: XCTestCase {
    func testWindowShouldCloseUsesInjectedDecision() {
        var didAsk = false
        let delegate = WindowCloseGuardDelegate {
            didAsk = true
            return nil
        }

        XCTAssertFalse(delegate.windowShouldClose(NSWindow()))
        XCTAssertTrue(didAsk)
    }

    /// SwiftUI saves the identity of a window through its delegate; without
    /// this the windows would come back without their documents.
    func testSystemDelegateKeepsReceivingWhatTheGuardDoesNotHandle() throws {
        let system = SystemWindowDelegate()
        let window = NSWindow()
        window.isReleasedWhenClosed = false
        window.delegate = system
        var events: [String] = []
        system.record = { events.append($0) }
        let guardDelegate = WindowCloseGuardDelegate(willClose: { events.append("guard") }, planClose: { nil })
        let view = WindowCloseGuardNSView()
        view.delegate = guardDelegate
        window.contentView?.addSubview(view)
        view.installDelegateIfNeeded()

        XCTAssertTrue(window.delegate === guardDelegate)
        XCTAssertTrue(guardDelegate.systemDelegate === system, "installing twice must not lose it")
        window.delegate?.window?(window, willEncodeRestorableState: NSKeyedArchiver(requiringSecureCoding: true))
        XCTAssertFalse(guardDelegate.responds(to: #selector(NSWindowDelegate.windowDidMove(_:))))

        window.close()
        XCTAssertEqual(events, ["encode", "guard", "close"])
    }
}

private final class SystemWindowDelegate: NSObject, NSWindowDelegate {
    var record: (String) -> Void = { _ in }

    func window(_ window: NSWindow, willEncodeRestorableState state: NSCoder) { record("encode") }
    func windowWillClose(_ notification: Notification) { record("close") }
}

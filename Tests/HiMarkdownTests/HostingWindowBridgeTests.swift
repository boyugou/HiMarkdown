import AppKit
import XCTest
@testable import HiMarkdown

/// The window gate/filter for app-global notifications. Key-window state
/// can't be exercised headlessly (no window becomes key without app
/// activation), so these tests pin the deterministic halves: the open-gate
/// rules that keep headless behavior working, and the posted-object window
/// filtering.
final class HostingWindowBridgeTests: XCTestCase {
    @MainActor
    func testGateOpensWithoutAWindowAndWithoutAnyKeyWindow() {
        let box = HostingWindowBox()
        XCTAssertTrue(box.isCommandTargetWindow, "nil window (headless / pre-attachment) opens the gate")

        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        box.window = window
        XCTAssertNil(NSApp.keyWindow)
        XCTAssertTrue(box.isCommandTargetWindow, "no key window anywhere keeps the gate open")
    }

    @MainActor
    func testNotificationFilterComparesThePostingViewsWindow() {
        func makeWindow() -> NSWindow {
            NSWindow(
                contentRect: .init(x: 0, y: 0, width: 100, height: 100),
                styleMask: [.titled],
                backing: .buffered,
                defer: true
            )
        }
        let mine = makeWindow()
        let other = makeWindow()
        let box = HostingWindowBox()
        box.window = mine

        let viewInMine = NSView()
        mine.contentView?.addSubview(viewInMine)
        let viewInOther = NSView()
        other.contentView?.addSubview(viewInOther)

        XCTAssertTrue(box.isFromHostedWindow(Notification(name: .hiMarkdownSelectionDidChange, object: viewInMine)))
        XCTAssertFalse(box.isFromHostedWindow(Notification(name: .hiMarkdownSelectionDidChange, object: viewInOther)))
        XCTAssertTrue(
            box.isFromHostedWindow(Notification(name: .hiMarkdownSelectionDidChange, object: nil)),
            "a non-view post stays unfiltered"
        )
    }

    /// Right after a window closed, no window is key for a moment.
    @MainActor
    func testACommandRunsInOneWindowWhileNoneIsKey() {
        let windows = (0..<2).map { _ in
            NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        }
        let boxes = windows.map { window in
            let box = HostingWindowBox(receivesExternalFiles: true)
            box.window = window
            return box
        }
        let utility = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        withExtendedLifetime(boxes) {
            let ordered = [utility, windows[1], windows[0]]
            XCTAssertEqual(
                windows.map { HostingWindowBox.isCommandTarget($0, key: nil, ordered: ordered) }, [false, true]
            )
            XCTAssertEqual(
                windows.map { HostingWindowBox.isCommandTarget($0, key: windows[0], ordered: ordered) }, [true, false]
            )
            XCTAssertEqual(
                windows.map { HostingWindowBox.isCommandTarget($0, key: utility, ordered: ordered) }, [false, false]
            )
        }
    }
}

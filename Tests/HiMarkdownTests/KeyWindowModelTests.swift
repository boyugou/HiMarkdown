import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class KeyWindowModelTests: XCTestCase {
    private var key: NSWindow?

    /// Settings and Acknowledgements are windows like any other here.
    func testFollowsTheKeyWindowIncludingTheMomentBetweenTwo() async {
        let center = NotificationCenter()
        key = NSWindow()
        let model = KeyWindowModel(center: center, keyWindow: { self.key })
        XCTAssertFalse(model.isAvailable)

        center.post(name: NSWindow.didBecomeKeyNotification, object: key)
        await turn()
        XCTAssertTrue(model.isAvailable)

        let next = NSWindow()
        key = nil
        center.post(name: NSWindow.didResignKeyNotification, object: nil)
        key = next
        await turn()
        XCTAssertTrue(model.isAvailable)

        key = nil
        center.post(name: NSWindow.didResignKeyNotification, object: nil)
        await turn()
        XCTAssertFalse(model.isAvailable)
    }

    private func turn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }
}

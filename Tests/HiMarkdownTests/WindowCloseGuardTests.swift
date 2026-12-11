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
}

import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownLinkActivationPerformanceTests: XCTestCase {
    func testLinkActivationFallsBackWhenItsRenderedAddressIsStale() throws {
        var opened: [URL] = []
        let host = makeMarkdownTextViewFocusedEditor { opened.append($0) }
        let container = host.container
        let source = "**[map](https://example.com/old)**"
        container.updateText(source)
        XCTAssertEqual(container.lastRenderedTextVersion, container.textVersion)
        let storage = try XCTUnwrap(container.textView.textStorage)
        let address = (source as NSString).range(of: "old")
        storage.replaceCharacters(in: address, with: "new")
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "map").location))
        XCTAssertEqual(opened.map(\.absoluteString), ["https://example.com/new"])
    }

    func testCommandClickUsesTheCachedNestedLinkList() {
        var opened: [URL] = []
        let host = makeMarkdownTextViewFocusedEditor { opened.append($0) }
        let container = host.container
        let source = "**[map](https://example.com/maps)**"
        container.updateText(source)
        let location = (source as NSString).range(of: "map").location
        XCTAssertEqual(container.lastRenderedTextVersion, container.textVersion)
        XCTAssertTrue(container.openLink(at: location))
        XCTAssertEqual(opened.count, 1)

        // An empty cached list is a finished scan, not a reason to reparse.
        container.lastRenderedNestedLinkSpans = []
        XCTAssertFalse(container.openLink(at: location))
        XCTAssertEqual(opened.count, 1)
    }
}

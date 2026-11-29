import XCTest
@testable import PlatformKit

final class MarkdownHandoffPayloadTests: XCTestCase {
    func testRoundTripPreservesNameAndContents() {
        let payload = MarkdownHandoffPayload(fileName: "Notes.md", contents: "# Title\n\nBody with $E=mc^2$.\n")
        let decoded = MarkdownHandoffPayload.decode(payload.encoded())
        XCTAssertEqual(decoded, payload)
    }

    func testRoundTripPreservesUnicodeAndEmptyContents() {
        let payload = MarkdownHandoffPayload(fileName: "日本語 — café.md", contents: "")
        let decoded = MarkdownHandoffPayload.decode(payload.encoded())
        XCTAssertEqual(decoded?.fileName, "日本語 — café.md")
        XCTAssertEqual(decoded?.contents, "")
    }

    func testRoundTripPreservesLargeContents() {
        let big = String(repeating: "The quick brown fox. 🦊\n", count: 5000)
        let payload = MarkdownHandoffPayload(fileName: "Big.md", contents: big)
        XCTAssertEqual(MarkdownHandoffPayload.decode(payload.encoded()), payload)
    }

    func testDecodeRejectsTruncatedFrame() {
        let encoded = MarkdownHandoffPayload(fileName: "A.md", contents: "x").encoded()
        XCTAssertNil(MarkdownHandoffPayload.decode(encoded.prefix(3)))   // shorter than the length prefix
        XCTAssertNil(MarkdownHandoffPayload.decode(encoded.prefix(5)))   // name truncated
    }

    func testDecodeRejectsEmptyData() {
        XCTAssertNil(MarkdownHandoffPayload.decode(Data()))
    }
}

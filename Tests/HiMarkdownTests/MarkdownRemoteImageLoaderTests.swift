import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The remote-image loader's scheme gate is the single security boundary that
/// keeps the fetch path on `http`/`https` only. Network fetches themselves are
/// not exercised here (they need a live host and a run loop); the size/timeout/
/// redirect/decode caps are asserted by code review against the documented
/// constants below.
final class MarkdownRemoteImageLoaderTests: XCTestCase {
    func testAcceptsHTTPAndHTTPS() {
        XCTAssertNotNil(MarkdownRemoteImageLoader.remoteURL(from: "http://example.com/a.png"))
        XCTAssertNotNil(MarkdownRemoteImageLoader.remoteURL(from: "https://example.com/a.png"))
        XCTAssertNotNil(MarkdownRemoteImageLoader.remoteURL(from: "HTTPS://Example.com/a.png"))
    }

    func testRejectsNonHTTPSchemes() {
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "file:///etc/passwd"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "data:image/png;base64,AAAA"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "ftp://example.com/a.png"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "javascript:alert(1)"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "mailto:a@b.com"))
    }

    func testRejectsSchemelessAndHostlessValues() {
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "example.com/a.png"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "/local/path.png"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: "http://"))
        XCTAssertNil(MarkdownRemoteImageLoader.remoteURL(from: ""))
    }

    func testCapsAreSane() {
        XCTAssertEqual(MarkdownRemoteImageLoader.maxResponseBytes, 10 * 1024 * 1024)
        XCTAssertEqual(MarkdownRemoteImageLoader.requestTimeout, 15)
    }

    @MainActor
    func testProbeReturnsNilForNonRemoteSchemeWithoutEnqueue() {
        // A non-http(s) destination must never enqueue a fetch; the probe
        // returns nil immediately. (data: and file: keep their own pipelines.)
        let loader = MarkdownRemoteImageLoader()
        XCTAssertNil(loader.image(for: "data:image/png;base64,AAAA"))
        XCTAssertNil(loader.image(for: "file:///tmp/x.png"))
    }
}

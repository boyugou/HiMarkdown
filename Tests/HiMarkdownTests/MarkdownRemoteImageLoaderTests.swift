import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The remote-image loader's scheme gate is the single security boundary that
/// keeps the fetch path on `http`/`https` only. `MissingPictureTests` answers
/// requests in place of the network.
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
}

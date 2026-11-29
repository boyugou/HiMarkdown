import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownFileDropResolverTests: XCTestCase {
    func testResolvesFirstMarkdownFileURLFromPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("HiMarkdownDropResolverTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([
            URL(fileURLWithPath: "/tmp/Notes.md") as NSURL,
            URL(fileURLWithPath: "/tmp/Other.txt") as NSURL
        ])

        XCTAssertEqual(
            MarkdownFileDropResolver.fileURL(from: pasteboard),
            URL(fileURLWithPath: "/tmp/Notes.md")
        )
    }

    func testIgnoresUnsupportedFileURLFromPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("HiMarkdownDropResolverTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([
            URL(fileURLWithPath: "/tmp/Image.png") as NSURL
        ])

        XCTAssertNil(MarkdownFileDropResolver.fileURL(from: pasteboard))
    }

    func testSupportsMarkdownAndPlainTextExtensions() {
        XCTAssertTrue(MarkdownFileDropResolver.isSupportedFileURL(URL(fileURLWithPath: "/tmp/A.md")))
        XCTAssertTrue(MarkdownFileDropResolver.isSupportedFileURL(URL(fileURLWithPath: "/tmp/A.markdown")))
        XCTAssertTrue(MarkdownFileDropResolver.isSupportedFileURL(URL(fileURLWithPath: "/tmp/A.txt")))
        XCTAssertFalse(MarkdownFileDropResolver.isSupportedFileURL(URL(fileURLWithPath: "/tmp/A.pdf")))
    }
}

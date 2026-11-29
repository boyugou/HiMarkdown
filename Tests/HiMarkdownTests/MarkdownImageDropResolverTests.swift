import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageDropResolverTests: XCTestCase {
    func testResolvesFirstImageFileURLFromPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("HiMarkdownImageDropResolverTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([
            URL(fileURLWithPath: "/tmp/diagram.png") as NSURL,
            URL(fileURLWithPath: "/tmp/notes.md") as NSURL
        ])

        XCTAssertEqual(
            MarkdownImageDropResolver.imageURL(from: pasteboard),
            URL(fileURLWithPath: "/tmp/diagram.png")
        )
    }

    func testIgnoresUnsupportedFileURLFromPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("HiMarkdownImageDropResolverTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([
            URL(fileURLWithPath: "/tmp/notes.md") as NSURL
        ])

        XCTAssertNil(MarkdownImageDropResolver.imageURL(from: pasteboard))
    }

    func testSupportsCommonLocalImageExtensions() {
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.png")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.jpg")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.jpeg")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.gif")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.tiff")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.webp")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.bmp")))
        XCTAssertTrue(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.svg")))
        XCTAssertFalse(MarkdownImageDropResolver.isSupportedImageURL(URL(fileURLWithPath: "/tmp/A.md")))
        XCTAssertFalse(MarkdownImageDropResolver.isSupportedImageURL(URL(string: "https://example.com/A.png")!))
    }

    func testBuildsRelativeImageMarkupAgainstDocumentDirectory() {
        let imageURL = URL(fileURLWithPath: "/Users/me/Notes/images/diagram one (final).png")
        let documentURL = URL(fileURLWithPath: "/Users/me/Notes/post.md")

        XCTAssertEqual(
            MarkdownImageDropResolver.markdownImageMarkup(for: imageURL, documentURL: documentURL),
            "![diagram one (final)](images/diagram%20one%20%28final%29.png)"
        )
    }

    func testBuildsAbsoluteImageMarkupWhenDocumentIsUnsaved() {
        let imageURL = URL(fileURLWithPath: "/Users/me/Images/diagram one (final).png")

        XCTAssertEqual(
            MarkdownImageDropResolver.markdownImageMarkup(for: imageURL, documentURL: nil),
            "![diagram one (final)](/Users/me/Images/diagram%20one%20%28final%29.png)"
        )
    }

    func testBuildsImageMarkupWithExplicitAltText() {
        let imageURL = URL(fileURLWithPath: "/Users/me/Notes/images/chart.png")
        let documentURL = URL(fileURLWithPath: "/Users/me/Notes/post.md")

        XCTAssertEqual(
            MarkdownImageDropResolver.markdownImageMarkup(
                for: imageURL,
                documentURL: documentURL,
                altText: "Revenue chart"
            ),
            "![Revenue chart](images/chart.png)"
        )
    }

    func testBuildsImageMarkupWithMarkdownSafeAltText() {
        let imageURL = URL(fileURLWithPath: "/Users/me/Notes/images/chart.png")
        let documentURL = URL(fileURLWithPath: "/Users/me/Notes/post.md")

        XCTAssertEqual(
            MarkdownImageDropResolver.markdownImageMarkup(
                for: imageURL,
                documentURL: documentURL,
                altText: "Revenue\n[chart]\\final"
            ),
            #"![Revenue \[chart\]\\final](images/chart.png)"#
        )
    }

    func testBuildsImageMarkupFallsBackToFileNameWhenAltTextIsWhitespace() {
        let imageURL = URL(fileURLWithPath: "/Users/me/Notes/images/chart.png")
        let documentURL = URL(fileURLWithPath: "/Users/me/Notes/post.md")

        XCTAssertEqual(
            MarkdownImageDropResolver.markdownImageMarkup(
                for: imageURL,
                documentURL: documentURL,
                altText: " \n\t "
            ),
            "![chart](images/chart.png)"
        )
    }
}

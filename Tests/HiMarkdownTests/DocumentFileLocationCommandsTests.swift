import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentFileLocationCommandsTests: XCTestCase {
    func testRevealInFinderRevealsSavedDocumentURL() {
        let url = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        var revealedURLs: [URL] = []

        let didReveal = DocumentFileLocationCommands.revealInFinder(documentURL: url) { revealedURLs = $0 }

        XCTAssertTrue(didReveal)
        XCTAssertEqual(revealedURLs, [url])
    }

    func testRevealInFinderNoOpsForUnsavedDocument() {
        var didCallReveal = false

        let didReveal = DocumentFileLocationCommands.revealInFinder(documentURL: nil) { _ in
            didCallReveal = true
        }

        XCTAssertFalse(didReveal)
        XCTAssertFalse(didCallReveal)
    }

    func testShareSharesSavedDocumentURL() {
        let url = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        var sharedURL: URL?

        let didShare = DocumentFileLocationCommands.share(documentURL: url) { sharedURL = $0 }

        XCTAssertTrue(didShare)
        XCTAssertEqual(sharedURL, url)
    }

    func testShareNoOpsForUnsavedDocument() {
        var didCallShare = false

        let didShare = DocumentFileLocationCommands.share(documentURL: nil) { _ in
            didCallShare = true
        }

        XCTAssertFalse(didShare)
        XCTAssertFalse(didCallShare)
    }
}

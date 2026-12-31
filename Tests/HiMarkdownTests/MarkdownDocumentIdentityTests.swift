import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDocumentIdentityTests: XCTestCase {
    func testDocumentsWithDifferentSessionsAreNotEqual() {
        let first = document(sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let second = document(sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)

        XCTAssertNotEqual(first, second)
    }

    func testOriginalFileBytesDistinguishReopenedDocumentsWithTheSameText() throws {
        let baseline = document(sessionID: UUID())
        let text = Data(baseline.text.utf8)
        let first = try XCTUnwrap(baseline.reopened(
            from: text, as: .utf8, fileModificationDate: baseline.loadedFileModificationDate, identity: nil
        ))
        let second = try XCTUnwrap(baseline.reopened(
            from: try XCTUnwrap(baseline.text.data(using: .utf16)), as: .utf16,
            fileModificationDate: baseline.loadedFileModificationDate, identity: nil
        ))
        XCTAssertEqual(first.text, second.text)
        XCTAssertNotEqual(first, baseline)
        XCTAssertNotEqual(first, second)
    }

    private func document(sessionID: UUID) -> MarkdownDocument {
        MarkdownDocument(
            sessionID: sessionID,
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/Draft.md"),
            savedText: "# Draft\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 1),
            lineEnding: .lf,
            textEncoding: .utf8
        )
    }
}

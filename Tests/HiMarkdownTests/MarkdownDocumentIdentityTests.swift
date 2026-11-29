import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDocumentIdentityTests: XCTestCase {
    func testDocumentsWithDifferentSessionsAreNotEqual() {
        let first = document(sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let second = document(sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)

        XCTAssertNotEqual(first, second)
    }

    func testComparesExternalChangesByDateAffectsEquality() {
        // The external-change comparison mode is set when a document is reopened
        // with a manual encoding; it changes the save path's behavior, so it is
        // document state and must affect equality (else an update keyed on `==`
        // can't see the switch).
        let id = UUID()
        let baseline = document(sessionID: id)
        var withDateComparison = document(sessionID: id)
        withDateComparison.comparesExternalChangesByDate = true
        XCTAssertNotEqual(baseline, withDateComparison)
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

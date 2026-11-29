import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DroppedImageFileHandlingTests: XCTestCase {
    func testUnsupportedFilesAreIgnored() {
        let decision = DroppedImageFileHandling.decision(
            for: [URL(fileURLWithPath: "/tmp/notes.md")],
            documentURL: URL(fileURLWithPath: "/tmp/note.md")
        )

        XCTAssertEqual(decision, .ignore)
    }

    func testSavedDocumentImportsSupportedImageFiles() {
        let imageURL = URL(fileURLWithPath: "/tmp/diagram.png")
        let decision = DroppedImageFileHandling.decision(
            for: [imageURL],
            documentURL: URL(fileURLWithPath: "/tmp/note.md")
        )

        XCTAssertEqual(decision, .importFiles([imageURL]))
    }

    func testUnsavedDocumentPromptsForSaveInsteadOfInsertingAbsoluteImagePath() {
        let imageURL = URL(fileURLWithPath: "/tmp/diagram.png")
        let decision = DroppedImageFileHandling.decision(
            for: [imageURL],
            documentURL: nil
        )

        XCTAssertEqual(decision, .promptForSave)
    }

    func testUnsavedDocumentStillImportsWhenBehaviorNeedsNoAnchor() {
        // Base64 embedding and in-place references work without a saved document,
        // so a drop should import rather than demand a save first.
        let imageURL = URL(fileURLWithPath: "/tmp/diagram.png")
        XCTAssertEqual(
            DroppedImageFileHandling.decision(for: [imageURL], documentURL: nil, behavior: .embedAsBase64),
            .importFiles([imageURL])
        )
        XCTAssertEqual(
            DroppedImageFileHandling.decision(for: [imageURL], documentURL: nil, behavior: .referenceInPlace),
            .importFiles([imageURL])
        )
        // A copy behavior still needs the on-disk anchor.
        XCTAssertEqual(
            DroppedImageFileHandling.decision(for: [imageURL], documentURL: nil, behavior: .copyToDocumentFolder),
            .promptForSave
        )
    }
}

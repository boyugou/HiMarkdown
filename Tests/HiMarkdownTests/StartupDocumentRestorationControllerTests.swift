import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class StartupDocumentRestorationControllerTests: XCTestCase {
    func testRecoveredDraftWinsOverRecentDocumentRestore() {
        let draft = document(displayName: "Recovered Draft.md", text: "# Draft\n")
        let recentURL = URL(fileURLWithPath: "/tmp/Recent.md")
        var openedURLs = [URL]()
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { true },
            recentDocumentURLs: { [recentURL] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(document: draft, alert: nil) },
            openDocument: { [self] url in
                openedURLs.append(url)
                return DocumentOpenResult(document: document(displayName: "Recent.md", text: "# Recent\n"), alert: nil)
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertEqual(result.document, draft)
        XCTAssertEqual(result.documents, [draft])
        XCTAssertNil(result.alert)
        XCTAssertEqual(openedURLs, [])
    }

    func testRestoresMultipleRecoveredDraftsAndSkipsRecentDocuments() {
        let first = document(displayName: "Recovered One.md", text: "# One\n")
        let second = document(displayName: "Recovered Two.md", text: "# Two\n")
        var didOpenRecent = false
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { true },
            recentDocumentURLs: { [URL(fileURLWithPath: "/tmp/Recent.md")] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(documents: [first, second], alert: nil) },
            openDocument: { _ in
                didOpenRecent = true
                return DocumentOpenResult(document: nil, alert: nil)
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertEqual(result.documents, [first, second])
        XCTAssertNil(result.alert)
        XCTAssertFalse(didOpenRecent)
    }

    func testRestoresMostRecentDocumentWhenPreferenceAllowsAndNoDraftExists() {
        let recentURL = URL(fileURLWithPath: "/tmp/Recent.md")
        let recentDocument = document(displayName: "Recent.md", text: "# Recent\n", fileURL: recentURL)
        var openedURLs = [URL]()
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { true },
            recentDocumentURLs: { [recentURL] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(document: nil, alert: nil) },
            openDocument: { url in
                openedURLs.append(url)
                return DocumentOpenResult(document: recentDocument, alert: nil)
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertEqual(result.document, recentDocument)
        XCTAssertNil(result.alert)
        XCTAssertEqual(openedURLs, [recentURL])
    }

    func testDoesNotRestoreRecentDocumentWhenPreferenceDisablesIt() {
        var didOpenRecent = false
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { false },
            recentDocumentURLs: { [URL(fileURLWithPath: "/tmp/Recent.md")] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(document: nil, alert: nil) },
            openDocument: { _ in
                didOpenRecent = true
                return DocumentOpenResult(document: nil, alert: nil)
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertNil(result.document)
        XCTAssertNil(result.alert)
        XCTAssertFalse(didOpenRecent)
    }

    func testRecentDocumentOpenFailureReturnsAlert() {
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { true },
            recentDocumentURLs: { [URL(fileURLWithPath: "/tmp/Missing.md")] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(document: nil, alert: nil) },
            openDocument: { _ in
                DocumentOpenResult(document: nil, alert: .documentError("Could not open Missing.md"))
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertNil(result.document)
        XCTAssertEqual(result.alert, .documentError("Could not open Missing.md"))
    }

    func testSkipsFailedRecentDocumentAndRestoresNextAvailableDocument() {
        let missingURL = URL(fileURLWithPath: "/tmp/Missing.md")
        let availableURL = URL(fileURLWithPath: "/tmp/Available.md")
        let availableDocument = document(displayName: "Available.md", text: "# Available\n", fileURL: availableURL)
        var openedURLs = [URL]()
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { true },
            recentDocumentURLs: { [missingURL, availableURL] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(document: nil, alert: nil) },
            openDocument: { url in
                openedURLs.append(url)
                if url == availableURL {
                    return DocumentOpenResult(document: availableDocument, alert: nil)
                }
                return DocumentOpenResult(document: nil, alert: .documentError("Could not open Missing.md"))
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertEqual(result.document, availableDocument)
        XCTAssertNil(result.alert)
        XCTAssertEqual(openedURLs, [missingURL, availableURL])
    }

    func testReturnsFirstRecentDocumentAlertWhenNoRecentDocumentCanOpen() {
        let firstURL = URL(fileURLWithPath: "/tmp/Missing.md")
        let secondURL = URL(fileURLWithPath: "/tmp/AlsoMissing.md")
        let controller = StartupDocumentRestorationController(
            shouldRestoreLastDocument: { true },
            recentDocumentURLs: { [firstURL, secondURL] },
            restoreRecoveryDraft: { RecoveryDraftRestoreResult(document: nil, alert: nil) },
            openDocument: { url in
                if url == firstURL {
                    return DocumentOpenResult(document: nil, alert: .documentError("Could not open Missing.md"))
                }
                return DocumentOpenResult(document: nil, alert: .documentError("Could not open AlsoMissing.md"))
            }
        )

        let result = controller.restoreStartupDocument()

        XCTAssertNil(result.document)
        XCTAssertEqual(result.alert, .documentError("Could not open Missing.md"))
    }

    private func document(displayName: String, text: String, fileURL: URL? = nil) -> MarkdownDocument {
        MarkdownDocument(
            displayName: displayName,
            text: text,
            fileURL: fileURL,
            savedText: text,
            loadedFileModificationDate: nil
        )
    }
}

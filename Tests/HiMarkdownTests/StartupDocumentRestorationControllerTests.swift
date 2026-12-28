import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class StartupDocumentRestorationControllerTests: XCTestCase {
    @MainActor
    func testReadsRecoveryDraftsAndRecentFilesOffTheMainThread() async {
        let url = URL(fileURLWithPath: "/tmp/Recent.md")
        let result = await StartupDocumentRestorationController.restoreInBackground {
            StartupDocumentRestorationController(
                shouldRestoreLastDocument: { true },
                recentDocumentURLs: {
                    XCTAssertFalse(Thread.isMainThread)
                    return [url]
                },
                restoreRecoveryDraft: {
                    XCTAssertFalse(Thread.isMainThread)
                    return RecoveryDraftRestoreResult(documents: [], alert: nil)
                },
                openDocument: { url in
                    XCTAssertFalse(Thread.isMainThread)
                    return DocumentOpenResult(document: MarkdownDocument(
                        displayName: url.lastPathComponent, text: "# Recent", fileURL: url,
                        savedText: "# Recent", loadedFileModificationDate: nil
                    ), alert: nil)
                }
            )
        }

        XCTAssertEqual(result.document?.fileURL, url)
    }

    func testLateRecentRestoreDoesNotReplaceWorkStartedWhileReading() {
        let open = document(displayName: "Active.md", text: "Active work")
        let recent = document(
            displayName: "Recent.md", text: "Saved work", fileURL: URL(fileURLWithPath: "/tmp/Recent.md")
        )
        var workspace = MarkdownDocumentWorkspace(initial: open)
        let result = StartupDocumentRestorationResult(documents: [recent], alert: nil, source: .recent)

        XCTAssertFalse(workspace.applyStartupRestoration(result, canActivateRestoredDocument: false))
        XCTAssertEqual(workspace.documents, [open])
        XCTAssertEqual(workspace.activeDocument, open)
    }

    func testLateRecoveryAddsDraftsWithoutStealingTheActiveTab() {
        let active = document(displayName: "Active.md", text: "Active work")
        let draft = document(displayName: "Recovered.md", text: "Recovered work")
        var workspace = MarkdownDocumentWorkspace(initial: active)
        let result = StartupDocumentRestorationResult(documents: [draft], alert: nil, source: .recovery)

        XCTAssertTrue(workspace.applyStartupRestoration(result, canActivateRestoredDocument: false))
        XCTAssertEqual(workspace.activeDocument, active)
        XCTAssertEqual(workspace.documents, [active, draft])
    }

    @MainActor
    func testAnotherWindowCanClaimDraftsWhenTheOriginalWindowCloses() async {
        let restoreStarted = expectation(description: "Recovery drafts are being read")
        let release = DispatchSemaphore(value: 0)
        let draft = document(displayName: "Recovered.md", text: "Recovered work")
        let coordinator = StartupDocumentRestoreCoordinator()
        let first = Task {
            await coordinator.claimResult {
                StartupDocumentRestorationController(
                    shouldRestoreLastDocument: { false },
                    recentDocumentURLs: { [] },
                    restoreRecoveryDraft: {
                        restoreStarted.fulfill()
                        _ = release.wait(timeout: .now() + 5)
                        return RecoveryDraftRestoreResult(document: draft, alert: nil)
                    },
                    openDocument: { _ in DocumentOpenResult(document: nil, alert: nil) }
                )
            }
        }
        await fulfillment(of: [restoreStarted], timeout: 10)
        first.cancel()
        let second = Task {
            await coordinator.claimResult {
                XCTFail("The in-flight restore should be reused")
                return StartupDocumentRestorationController(
                    shouldRestoreLastDocument: { false },
                    recentDocumentURLs: { [] },
                    restoreRecoveryDraft: { RecoveryDraftRestoreResult(documents: [], alert: nil) },
                    openDocument: { _ in DocumentOpenResult(document: nil, alert: nil) }
                )
            }
        }
        release.signal()

        let cancelledResult = await first.value
        let acceptedResult = await second.value
        XCTAssertNil(cancelledResult)
        XCTAssertEqual(acceptedResult?.documents, [draft])
    }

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

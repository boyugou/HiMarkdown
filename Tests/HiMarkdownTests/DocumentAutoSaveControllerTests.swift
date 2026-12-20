import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentAutoSaveControllerTests: XCTestCase {
    /// Regression: with "Save Untitled By Default" on, sustained typing in an
    /// untitled document used to orphan one autosave file PER tick. Each ~1s
    /// write claimed a fresh timestamped/probed destination, and because the
    /// user kept typing during the round trip, `shouldApply` rejected the write
    /// (its snapshot no longer matched the live text) so the produced `fileURL`
    /// never attached back to the live document — leaving `fileURL == nil` and
    /// picking yet another new file on the next tick.
    ///
    /// The destination now derives from `sessionID`, so every tick of the SAME
    /// untitled document resolves to the SAME file regardless of whether any
    /// individual write's metadata application is accepted.
    func testRepeatedUntitledAutoSaveTargetsOneFileWhenLiveTextKeepsChanging() throws {
        let directory = try makeTemporaryDirectory().appendingPathComponent("Autosaved Untitled", isDirectory: true)
        let destination = UntitledDocumentAutosaveDestination(autosaveDirectory: { directory })
        let controller = DocumentAutoSaveController(
            saveDocument: { document, url in
                // Mirror MarkdownFileService.save: write the bytes and claim the URL.
                try document.text.write(to: url, atomically: true, encoding: .utf8)
                document.fileURL = url
                document.savedText = document.text
            },
            untitledAutosaveURL: { try destination.url(forSessionID: $0.sessionID) }
        )

        let sessionID = UUID()
        var claimedURLs: Set<URL> = []
        // Each tick: the live document has kept typing (fileURL still nil, new
        // text), and the write's completion is rejected by `shouldApply`
        // because the live text has moved past the just-saved snapshot.
        for tick in 0..<8 {
            let liveDocument = MarkdownDocument(
                sessionID: sessionID,
                displayName: "Untitled.md",
                text: "# Draft line \(tick)\n",
                fileURL: nil,
                savedText: "",
                loadedFileModificationDate: nil
            )

            let result = controller.autoSave(liveDocument)
            let savedDocument = try XCTUnwrap(result.document)
            claimedURLs.insert(try XCTUnwrap(savedDocument.fileURL))

            // The user typed on: the live text is now past the saved snapshot,
            // so applying the result's metadata is rejected — the live document
            // stays fileURL == nil for the next tick.
            XCTAssertFalse(controller.shouldApply(
                savedDocument,
                to: liveDocumentAfterMoreTyping(sessionID: sessionID, tick: tick)
            ))
        }

        XCTAssertEqual(claimedURLs.count, 1, "Every autosave tick must reuse ONE session-derived destination.")
        let filesOnDisk = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(filesOnDisk.count, 1, "Repeated autosave must leave ONE file on disk, not one per tick.")
    }

    func testAutoSaveReturnsSavedDocumentWithoutMutatingInput() throws {
        let expectedModificationDate = Date(timeIntervalSince1970: 42)
        let controller = DocumentAutoSaveController(saveDocument: { document, _ in
            document.savedText = document.text
            document.loadedFileModificationDate = expectedModificationDate
        })
        let document = dirtyDocument(text: "# Draft\n")

        let result = controller.autoSave(document)

        let savedDocument = try XCTUnwrap(result.document)
        XCTAssertNil(result.alert)
        XCTAssertFalse(savedDocument.isDirty)
        XCTAssertEqual(savedDocument.loadedFileModificationDate, expectedModificationDate)
        XCTAssertEqual(savedDocument.sessionID, document.sessionID)
        XCTAssertTrue(document.isDirty)
    }

    func testAutoSaveSkipsUnsavedDocumentsWithoutDestinationProvider() {
        let controller = DocumentAutoSaveController(saveDocument: { _, _ in
            XCTFail("Unsaved documents should not be auto-saved without a file URL.")
        })
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let result = controller.autoSave(document)

        XCTAssertNil(result.document)
        XCTAssertNil(result.alert)
    }

    func testAutoSaveAssignsDestinationForUntitledDocumentsWhenProviderReturnsURL() throws {
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md")
        let controller = DocumentAutoSaveController(
            saveDocument: { document, destinationURL in
                XCTAssertEqual(destinationURL, autosaveURL)
                document.fileURL = destinationURL
                document.displayName = destinationURL.lastPathComponent
                document.savedText = document.text
                document.loadedFileModificationDate = Date(timeIntervalSince1970: 7)
            },
            untitledAutosaveURL: { _ in autosaveURL }
        )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let result = controller.autoSave(document)

        let savedDocument = try XCTUnwrap(result.document)
        XCTAssertNil(result.alert)
        XCTAssertEqual(savedDocument.fileURL, autosaveURL)
        XCTAssertEqual(savedDocument.displayName, "Untitled.md")
        XCTAssertTrue(savedDocument.isAutosavedUntitled)
        XCTAssertEqual(savedDocument.savedText, "# Draft\n")
        XCTAssertFalse(savedDocument.isDirty)
        XCTAssertEqual(savedDocument.sessionID, document.sessionID)
    }

    func testFileBackedAutoSaveDoesNotMarkDocumentAsAutosavedUntitled() throws {
        let fileURL = URL(fileURLWithPath: "/tmp/Draft.md")
        let controller = DocumentAutoSaveController(saveDocument: { document, destinationURL in
            XCTAssertEqual(destinationURL, fileURL)
            document.savedText = document.text
        })
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: fileURL,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let result = controller.autoSave(document)

        let savedDocument = try XCTUnwrap(result.document)
        XCTAssertFalse(savedDocument.isAutosavedUntitled)
    }

    func testUntitledAutoSavePreservesUserFacingDisplayNameWhenDestinationIsGenerated() throws {
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled 2026-05-24 13.10.00.md")
        let controller = DocumentAutoSaveController(
            saveDocument: { document, destinationURL in
                document.fileURL = destinationURL
                document.displayName = destinationURL.lastPathComponent
                document.savedText = document.text
                document.loadedFileModificationDate = Date(timeIntervalSince1970: 8)
            },
            untitledAutosaveURL: { _ in autosaveURL }
        )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let result = controller.autoSave(document)

        let savedDocument = try XCTUnwrap(result.document)
        XCTAssertEqual(savedDocument.fileURL, autosaveURL)
        XCTAssertEqual(savedDocument.displayName, "Untitled.md")
        XCTAssertEqual(WindowDocumentState(document: savedDocument).title, "Untitled.md")
    }

    func testRepeatedUntitledAutoSavePreservesUntitledIdentity() throws {
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled 2026-05-24 13.10.00.md")
        let controller = DocumentAutoSaveController(
            saveDocument: { document, destinationURL in
                XCTAssertEqual(destinationURL, autosaveURL)
                document.fileURL = destinationURL
                document.displayName = destinationURL.lastPathComponent
                document.savedText = document.text
                document.loadedFileModificationDate = Date(timeIntervalSince1970: 9)
                document.isAutosavedUntitled = false
            },
            untitledAutosaveURL: { _ in
                XCTFail("Existing autosaved untitled documents should keep using their autosave URL.")
                return nil
            }
        )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n\nSecond pass\n",
            fileURL: autosaveURL,
            savedText: "# Draft\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 8),
            isAutosavedUntitled: true
        )

        let result = controller.autoSave(document)

        let savedDocument = try XCTUnwrap(result.document)
        XCTAssertNil(result.alert)
        XCTAssertEqual(savedDocument.fileURL, autosaveURL)
        XCTAssertEqual(savedDocument.displayName, "Untitled.md")
        XCTAssertTrue(savedDocument.isAutosavedUntitled)
        XCTAssertFalse(savedDocument.isDirty)
        XCTAssertEqual(WindowDocumentState(document: savedDocument).representedURL, nil)
    }

    func testUntitledAutoSaveDestinationFailureReturnsAlert() {
        let controller = DocumentAutoSaveController(
            saveDocument: { _, _ in
                XCTFail("Autosave should not run when the untitled destination cannot be created.")
            },
            untitledAutosaveURL: { _ in
                throw CocoaError(.fileWriteNoPermission)
            }
        )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let result = controller.autoSave(document)

        XCTAssertNil(result.document)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Could not prepare autosave for Untitled.md:") == true)
    }

    func testAutoSaveFailureReturnsDocumentAlert() {
        let controller = DocumentAutoSaveController(saveDocument: { _, _ in
            throw TestSaveError.denied
        })

        let result = controller.autoSave(dirtyDocument(displayName: "Draft.md", text: "# Draft\n"))

        XCTAssertNil(result.document)
        XCTAssertEqual(
            result.alert,
            .documentError("Could not save Draft.md: Save denied")
        )
    }

    func testShouldApplySavedDocumentOnlyWhenCurrentDocumentStillMatchesSavedSnapshot() {
        let controller = DocumentAutoSaveController(saveDocument: { _, _ in })
        let sessionID = UUID()
        let fileURL = URL(fileURLWithPath: "/tmp/Draft.md")
        let savedDocument = cleanDocument(
            sessionID: sessionID,
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: fileURL
        )

        XCTAssertTrue(
            controller.shouldApply(
                savedDocument,
                to: dirtyDocument(sessionID: sessionID, displayName: "Draft.md", text: "# Draft\n", fileURL: fileURL)
            )
        )
        XCTAssertFalse(
            controller.shouldApply(
                savedDocument,
                to: dirtyDocument(
                    sessionID: sessionID,
                    displayName: "Draft.md",
                    text: "# New edits\n",
                    fileURL: fileURL
                )
            )
        )
        XCTAssertFalse(
            controller.shouldApply(
                savedDocument,
                to: dirtyDocument(
                    sessionID: sessionID,
                    displayName: "Other.md",
                    text: "# Draft\n",
                    fileURL: URL(fileURLWithPath: "/tmp/Other.md")
                )
            )
        )
    }

    func testShouldNotApplyAutosaveResultToDifferentUnsavedDocumentWithSameText() {
        let controller = DocumentAutoSaveController(saveDocument: { _, _ in })
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md")
        let savedDocument = MarkdownDocument(
            sessionID: UUID(),
            displayName: "Untitled.md",
            text: "# Same\n",
            fileURL: autosaveURL,
            savedText: "# Same\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 2),
            isAutosavedUntitled: true
        )
        let currentDocument = MarkdownDocument(
            sessionID: UUID(),
            displayName: "Untitled.md",
            text: "# Same\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertFalse(controller.shouldApply(savedDocument, to: currentDocument))
    }

    func testShouldApplyUntitledAutosaveResultToSameDocumentSession() {
        let controller = DocumentAutoSaveController(saveDocument: { _, _ in })
        let sessionID = UUID()
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md")
        let savedDocument = MarkdownDocument(
            sessionID: sessionID,
            displayName: "Untitled.md",
            text: "# Same\n",
            fileURL: autosaveURL,
            savedText: "# Same\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 2),
            isAutosavedUntitled: true
        )
        let currentDocument = MarkdownDocument(
            sessionID: sessionID,
            displayName: "Untitled.md",
            text: "# Same\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertTrue(controller.shouldApply(savedDocument, to: currentDocument))
    }

    func testShouldNotApplyFileBackedAutosaveAfterDocumentMovedToDifferentURL() {
        let controller = DocumentAutoSaveController(saveDocument: { _, _ in })
        let sessionID = UUID()
        let savedDocument = cleanDocument(
            sessionID: sessionID,
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/Draft.md")
        )
        let currentDocument = dirtyDocument(
            sessionID: sessionID,
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/Moved.md")
        )

        XCTAssertFalse(controller.shouldApply(savedDocument, to: currentDocument))
    }

    private func liveDocumentAfterMoreTyping(sessionID: UUID, tick: Int) -> MarkdownDocument {
        MarkdownDocument(
            sessionID: sessionID,
            displayName: "Untitled.md",
            text: "# Draft line \(tick) with more typing\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func dirtyDocument(
        sessionID: UUID = UUID(),
        displayName: String = "Draft.md",
        text: String,
        fileURL: URL = URL(fileURLWithPath: "/tmp/Draft.md")
    ) -> MarkdownDocument {
        MarkdownDocument(
            sessionID: sessionID,
            displayName: displayName,
            text: text,
            fileURL: fileURL,
            savedText: "# Previous\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 1)
        )
    }

    private func cleanDocument(
        sessionID: UUID = UUID(),
        displayName: String,
        text: String,
        fileURL: URL
    ) -> MarkdownDocument {
        MarkdownDocument(
            sessionID: sessionID,
            displayName: displayName,
            text: text,
            fileURL: fileURL,
            savedText: text,
            loadedFileModificationDate: Date(timeIntervalSince1970: 2)
        )
    }
}

private enum TestSaveError: LocalizedError {
    case denied

    var errorDescription: String? {
        "Save denied"
    }
}

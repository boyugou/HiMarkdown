import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ExternalChangeControllerTests: XCTestCase {
    func testSkipsUnsavedDocuments() throws {
        let controller = ExternalChangeController(hasExternalChanges: { _ in
            XCTFail("Unsaved documents should not check the file system.")
            return true
        })

        let result = try controller.check(document: document(fileURL: nil), lastWarningURL: nil)

        XCTAssertNil(result.warningURL)
        XCTAssertNil(result.alert)
    }

    func testChecksAlreadyWarnedFileButSuppressesAlertForSameFingerprint() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        var checkedDocuments: [MarkdownDocument] = []
        let warning = ExternalChangeWarning(url: url, fingerprint: .missing)
        let controller = ExternalChangeController(hasExternalChanges: { document in
            checkedDocuments.append(document)
            return true
        })

        let result = try controller.check(document: document(fileURL: url), lastWarning: warning)

        XCTAssertEqual(checkedDocuments.map(\.fileURL), [url])
        XCTAssertTrue(result.preservesExistingWarning)
        XCTAssertNil(result.warning)
        XCTAssertNil(result.alert)
    }

    func testReturnsNoAlertWhenFileHasNoExternalChanges() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let controller = ExternalChangeController(hasExternalChanges: { receivedDocument in
            XCTAssertEqual(receivedDocument.fileURL, url)
            return false
        })

        let result = try controller.check(document: document(fileURL: url), lastWarningURL: nil)

        XCTAssertFalse(result.preservesExistingWarning)
        XCTAssertNil(result.warningURL)
        XCTAssertNil(result.alert)
    }

    func testReturnsDocumentAlertAndWarningURLForExternalChanges() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let fingerprint = ExternalFileFingerprint(
            exists: true,
            modificationDate: Date(timeIntervalSince1970: 10),
            fileSize: 42
        )
        let controller = ExternalChangeController(
            hasExternalChanges: { _ in true },
            externalChangeWarning: { document in
                ExternalChangeWarning(url: document.fileURL!, fingerprint: fingerprint)
            }
        )

        let result = try controller.check(document: document(fileURL: url), lastWarning: nil)

        XCTAssertEqual(result.warningURL, url)
        XCTAssertEqual(result.warning?.fingerprint, fingerprint)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Notes.md changed on disk") == true)
    }

    func testReturnsDeletedFileAlertWhenExternalFingerprintIsMissing() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let controller = ExternalChangeController(
            hasExternalChanges: { _ in true },
            externalChangeWarning: { document in
                ExternalChangeWarning(url: document.fileURL!, fingerprint: .missing)
            }
        )

        let result = try controller.check(document: document(fileURL: url), lastWarning: nil)

        XCTAssertEqual(result.warningURL, url)
        XCTAssertEqual(result.warning?.fingerprint, .missing)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Notes.md was deleted on disk") == true)
        XCTAssertTrue(result.alert?.message.contains("will not recreate") == true)
        XCTAssertTrue(result.alert?.message.contains("Save As") == true)
        XCTAssertFalse(result.alert?.message.contains("reload the disk version") == true)
    }

    func testSuppressesRepeatedAlertForSameExternalFileFingerprint() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let warning = ExternalChangeWarning(
            url: url,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 10),
                fileSize: 42
            )
        )
        let controller = ExternalChangeController(
            hasExternalChanges: { _ in true },
            externalChangeWarning: { _ in warning }
        )

        let result = try controller.check(document: document(fileURL: url), lastWarning: warning)

        XCTAssertTrue(result.preservesExistingWarning)
        XCTAssertNil(result.warning)
        XCTAssertNil(result.alert)
    }

    func testPreservesPreviousWarningWhenExternalChangeWarningIsUnavailable() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let previousWarning = ExternalChangeWarning(url: url, fingerprint: .missing)
        let controller = ExternalChangeController(
            hasExternalChanges: { _ in true },
            externalChangeWarning: { _ in nil }
        )

        let result = try controller.check(document: document(fileURL: url), lastWarning: previousWarning)

        XCTAssertTrue(result.preservesExistingWarning)
        XCTAssertNil(result.warning)
        XCTAssertNil(result.alert)
    }

    func testWarnsAgainWhenSameFileGetsANewExternalFingerprint() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let previousWarning = ExternalChangeWarning(
            url: url,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 10),
                fileSize: 42
            )
        )
        let nextWarning = ExternalChangeWarning(
            url: url,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 20),
                fileSize: 80
            )
        )
        let controller = ExternalChangeController(
            hasExternalChanges: { _ in true },
            externalChangeWarning: { _ in nextWarning }
        )

        let result = try controller.check(document: document(fileURL: url), lastWarning: previousWarning)

        XCTAssertEqual(result.warning, nextWarning)
        XCTAssertTrue(result.alert?.message.contains("Notes.md changed on disk") == true)
    }

    func testReturnsDocumentAlertForExternalChangeCheckFailure() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let controller = ExternalChangeController(hasExternalChanges: { _ in
            throw CocoaError(.fileReadNoPermission)
        })

        let result = controller.alertForFailedCheck(
            document: document(fileURL: url),
            error: CocoaError(.fileReadNoPermission)
        )

        XCTAssertEqual(result.title, "Document Error")
        XCTAssertTrue(result.message.contains("Could not check Notes.md for external changes"))
    }

    private func document(fileURL: URL?) -> MarkdownDocument {
        MarkdownDocument(
            displayName: fileURL?.lastPathComponent ?? "Untitled.md",
            text: "# Notes\n",
            fileURL: fileURL,
            savedText: "# Notes\n",
            loadedFileModificationDate: .distantPast
        )
    }
}

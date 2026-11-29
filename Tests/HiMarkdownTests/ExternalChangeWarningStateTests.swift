import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ExternalChangeWarningStateTests: XCTestCase {
    func testRecordsWarnedURLFromExternalChangeResult() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let warning = ExternalChangeWarning(
            url: url,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 10),
                fileSize: 42
            )
        )
        var state = ExternalChangeWarningState()

        state.record(ExternalChangeCheckResult(warning: warning, alert: .documentError("Changed")))

        XCTAssertEqual(state.lastWarningURL, url)
        XCTAssertEqual(state.lastWarning, warning)
    }

    func testIgnoresResultsWithoutWarningURL() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        var state = ExternalChangeWarningState(lastWarningURL: url)

        state.record(ExternalChangeCheckResult(warning: nil, alert: nil, preservesExistingWarning: true))

        XCTAssertEqual(state.lastWarningURL, url)
    }

    func testClearsPreviousWarningWhenExternalChangeCheckFindsNoCurrentChange() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        var state = ExternalChangeWarningState(lastWarningURL: url)

        state.record(ExternalChangeCheckResult(warning: nil, alert: nil))

        XCTAssertNil(state.lastWarningURL)
    }

    func testClearsWhenCurrentDocumentMovesToDifferentFile() {
        let oldURL = URL(fileURLWithPath: "/tmp/Old.md")
        let newURL = URL(fileURLWithPath: "/tmp/New.md")
        var state = ExternalChangeWarningState(lastWarningURL: oldURL)

        state.update(for: document(fileURL: newURL))

        XCTAssertNil(state.lastWarningURL)
    }

    func testKeepsWarningWhenCurrentDocumentIsSameFile() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        var state = ExternalChangeWarningState(lastWarningURL: url)

        state.update(for: document(fileURL: url))

        XCTAssertEqual(state.lastWarningURL, url)
    }

    func testKeepsWarningWhenSameFileBecomesDirty() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let warning = ExternalChangeWarning(
            url: url,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 10),
                fileSize: 42
            )
        )
        var state = ExternalChangeWarningState()
        state.record(ExternalChangeCheckResult(warning: warning, alert: .documentError("Changed")))

        state.update(for: document(fileURL: url, text: "# Local edits\n", savedText: "# Notes\n"))

        XCTAssertEqual(state.lastWarningURL, url)
        XCTAssertEqual(state.lastWarning, warning)
    }

    func testKeepsFingerprintForSameCleanDocument() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let warning = ExternalChangeWarning(
            url: url,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 10),
                fileSize: 42
            )
        )
        var state = ExternalChangeWarningState(lastWarning: warning)

        state.update(for: document(fileURL: url))

        XCTAssertEqual(state.lastWarning, warning)
    }

    func testCanBeClearedAfterSuccessfulOpenSaveOrRevert() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        var state = ExternalChangeWarningState(lastWarningURL: url)

        state.clear()

        XCTAssertNil(state.lastWarningURL)
    }

    func testRestoresWarningWhenSwitchingBackToWarnedDocumentTab() {
        let firstURL = URL(fileURLWithPath: "/tmp/First.md")
        let secondURL = URL(fileURLWithPath: "/tmp/Second.md")
        let first = document(fileURL: firstURL)
        let second = document(fileURL: secondURL)
        let warning = ExternalChangeWarning(
            url: firstURL,
            fingerprint: ExternalFileFingerprint(
                exists: true,
                modificationDate: Date(timeIntervalSince1970: 10),
                fileSize: 42
            )
        )
        var state = ExternalChangeWarningState()

        state.record(ExternalChangeCheckResult(warning: warning, alert: .documentError("Changed")), for: first)
        state.update(for: second)
        XCTAssertNil(state.lastWarning)

        state.update(for: first)

        XCTAssertEqual(state.lastWarning, warning)
        XCTAssertEqual(state.warning(for: first), warning)
    }

    func testPerDocumentRecordClearsOnlyThatDocumentWarning() {
        let firstURL = URL(fileURLWithPath: "/tmp/First.md")
        let secondURL = URL(fileURLWithPath: "/tmp/Second.md")
        let first = document(fileURL: firstURL)
        let second = document(fileURL: secondURL)
        let firstWarning = ExternalChangeWarning(url: firstURL, fingerprint: .missing)
        let secondWarning = ExternalChangeWarning(url: secondURL, fingerprint: .missing)
        var state = ExternalChangeWarningState()
        state.record(ExternalChangeCheckResult(warning: firstWarning, alert: .documentError("Changed")), for: first)
        state.record(ExternalChangeCheckResult(warning: secondWarning, alert: .documentError("Changed")), for: second)

        state.record(ExternalChangeCheckResult(warning: nil, alert: nil), for: second)
        state.update(for: first)

        XCTAssertEqual(state.lastWarning, firstWarning)
        XCTAssertEqual(state.warning(for: first), firstWarning)
        XCTAssertNil(state.warning(for: second))
    }

    private func document(
        fileURL: URL?,
        text: String = "# Notes\n",
        savedText: String = "# Notes\n"
    ) -> MarkdownDocument {
        MarkdownDocument(
            displayName: fileURL?.lastPathComponent ?? "Untitled.md",
            text: text,
            fileURL: fileURL,
            savedText: savedText,
            loadedFileModificationDate: .distantPast
        )
    }
}

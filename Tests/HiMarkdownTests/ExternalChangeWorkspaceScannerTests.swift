import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ExternalChangeWorkspaceScannerTests: XCTestCase {
    func testScansPastActiveDocumentAndReturnsChangedInactiveTab() {
        let active = document(named: "Active.md")
        let inactive = document(named: "Inactive.md")
        var checked: [String] = []
        var state = ExternalChangeWarningState()
        let scanner = ExternalChangeWorkspaceScanner { document, _ in
            checked.append(document.displayName)
            if document.sessionID == inactive.sessionID {
                return ExternalChangeCheckResult(
                    warning: ExternalChangeWarning(url: document.fileURL!, fingerprint: .missing),
                    alert: .documentError("Inactive changed")
                )
            }
            return ExternalChangeCheckResult(warning: nil, alert: nil)
        }

        let outcome = scanner.scan(documents: [active, inactive], warningState: &state)

        XCTAssertEqual(checked, ["Active.md", "Inactive.md"])
        XCTAssertEqual(outcome?.document.sessionID, inactive.sessionID)
        XCTAssertEqual(outcome?.alert?.message, "Inactive changed")
        XCTAssertEqual(state.lastWarningURL, inactive.fileURL)
        XCTAssertEqual(state.warning(for: inactive)?.fingerprint, .missing)
    }

    func testSuppressesRepeatedAlertForPreviouslyWarnedInactiveTab() {
        let active = document(named: "Active.md")
        let inactive = document(named: "Inactive.md")
        let warning = ExternalChangeWarning(url: inactive.fileURL!, fingerprint: .missing)
        var state = ExternalChangeWarningState()
        state.record(
            ExternalChangeCheckResult(warning: warning, alert: .documentError("Inactive changed")),
            for: inactive
        )
        let scanner = ExternalChangeWorkspaceScanner { document, lastWarning in
            if document.sessionID == inactive.sessionID {
                XCTAssertEqual(lastWarning, warning)
                return ExternalChangeCheckResult(warning: nil, alert: nil, preservesExistingWarning: true)
            }
            return ExternalChangeCheckResult(warning: nil, alert: nil)
        }

        let outcome = scanner.scan(documents: [active, inactive], warningState: &state)

        XCTAssertNil(outcome)
        XCTAssertEqual(state.warning(for: inactive), warning)
    }

    func testReturnsFailureForTheDocumentThatCouldNotBeChecked() {
        let active = document(named: "Active.md")
        let inactive = document(named: "Inactive.md")
        var state = ExternalChangeWarningState()
        let scanner = ExternalChangeWorkspaceScanner { document, _ in
            if document.sessionID == inactive.sessionID {
                throw CocoaError(.fileReadNoPermission)
            }
            return ExternalChangeCheckResult(warning: nil, alert: nil)
        }

        let outcome = scanner.scan(documents: [active, inactive], warningState: &state)

        XCTAssertEqual(outcome?.document.sessionID, inactive.sessionID)
        XCTAssertNotNil(outcome?.error)
        XCTAssertNil(outcome?.alert)
    }

    private func document(named name: String) -> MarkdownDocument {
        let url = URL(fileURLWithPath: "/tmp/\(name)")
        return MarkdownDocument(
            displayName: name,
            text: "# \(name)\n",
            fileURL: url,
            savedText: "# \(name)\n",
            loadedFileModificationDate: .distantPast
        )
    }
}

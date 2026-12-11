import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AppAlertStateTests: XCTestCase {
    func testInitialStateIsNotPresentedAndUsesFallbackCopy() {
        let state = AppAlertState()

        XCTAssertFalse(state.isPresented)
        XCTAssertEqual(state.title, "Document Error")
        XCTAssertEqual(state.message, "")
    }

    func testPresentStoresAlertPresentationCopy() {
        var state = AppAlertState()

        state.present(.documentError("Could not save Draft.md."))

        XCTAssertTrue(state.isPresented)
        XCTAssertEqual(state.title, "Document Error")
        XCTAssertEqual(state.message, "Could not save Draft.md.")
    }

    func testPresentingNilClearsExistingAlert() {
        var state = AppAlertState()
        state.present(.documentError("Could not open Notes.md."))

        state.present(nil)

        XCTAssertFalse(state.isPresented)
        XCTAssertEqual(state.message, "")
    }

    func testPresentIfNotNilKeepsExistingAlertWhenNewPresentationIsNil() {
        var state = AppAlertState()
        state.present(.crashRecoveryError("Draft could not be restored."))

        state.presentIfNotNil(nil)

        XCTAssertTrue(state.isPresented)
        XCTAssertEqual(state.title, "Crash Recovery Error")
        XCTAssertEqual(state.message, "Draft could not be restored.")
    }

    func testPresentIfNotNilReplacesExistingAlertWhenNewPresentationExists() {
        var state = AppAlertState()
        state.present(.crashRecoveryError("Draft could not be restored."))

        state.presentIfNotNil(.documentError("Could not autosave Draft.md."))

        XCTAssertTrue(state.isPresented)
        XCTAssertEqual(state.title, "Document Error")
        XCTAssertEqual(state.message, "Could not autosave Draft.md.")
    }

    func testDismissOnlyClearsWhenPresentationBindingTurnsFalse() {
        var state = AppAlertState()
        state.present(.crashRecoveryError("Draft could not be restored."))

        state.updatePresentation(isPresented: true)

        XCTAssertTrue(state.isPresented)
        XCTAssertEqual(state.title, "Crash Recovery Error")

        state.updatePresentation(isPresented: false)

        XCTAssertFalse(state.isPresented)
    }

    func testBatchOpenReportsEveryFailureAfterTheActiveAlertIsDismissed() {
        var state = AppAlertState()
        let existing = AppAlertPresentation.crashRecoveryError("Could not restore a draft.")
        state.present(existing)
        state.reportDocumentOpenErrors([
            .documentError("Could not open First.md."),
            .documentError("Could not open Second.md.")
        ])
        XCTAssertEqual(state.presentation, existing)

        state.updatePresentation(isPresented: false)
        state.presentPendingOpenErrors()
        XCTAssertEqual(state.message, "Could not open First.md.\n\nCould not open Second.md.")

        state.updatePresentation(isPresented: false)
        state.presentPendingOpenErrors()
        XCTAssertFalse(state.isPresented)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AlertConfirmationPresentationTests: XCTestCase {
    func testConfirmationPresentationUsesWarningStyleAndButtonTitles() {
        let presentation = AlertConfirmationPresentation(
            message: "Discard imported image?",
            informative: "The Markdown source will stay unchanged.",
            primaryButton: "Discard",
            secondaryButton: "Keep"
        )

        XCTAssertEqual(presentation.message, "Discard imported image?")
        XCTAssertEqual(presentation.informativeText, "The Markdown source will stay unchanged.")
        XCTAssertEqual(presentation.primaryButtonTitle, "Discard")
        XCTAssertEqual(presentation.secondaryButtonTitle, "Keep")
        XCTAssertEqual(presentation.alertStyle, .warning)
    }

    @MainActor
    func testMakeConfirmationAlertAppliesPresentationWithoutPresenting() {
        let alert = AlertPresenter.makeConfirmationAlert(
            message: "Replace document?",
            informative: "The current Markdown file has unsaved changes.",
            primaryButton: "Replace",
            secondaryButton: "Cancel"
        )

        XCTAssertEqual(alert.messageText, "Replace document?")
        XCTAssertEqual(alert.informativeText, "The current Markdown file has unsaved changes.")
        XCTAssertEqual(alert.alertStyle, .warning)
        XCTAssertEqual(alert.buttons.map(\.title), ["Replace", "Cancel"])
    }
}

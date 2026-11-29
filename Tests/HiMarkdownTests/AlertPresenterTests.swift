import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class AlertPresenterTests: XCTestCase {
    func testMakeAlertUsesLocalizedDescriptionByDefault() {
        let error = NSError(
            domain: "Test",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Disk is full"]
        )

        let alert = AlertPresenter.makeAlert(for: error)

        XCTAssertEqual(alert.messageText, "Disk is full")
        XCTAssertEqual(alert.informativeText, "")
    }

    func testMessageOverrideReplacesMessageTextAndKeepsLocalizedDescriptionAsInformative() {
        let error = NSError(
            domain: "Test",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Permission denied"]
        )

        let alert = AlertPresenter.makeAlert(
            for: error,
            messageOverride: "Couldn’t export PDF"
        )

        XCTAssertEqual(alert.messageText, "Couldn’t export PDF")
        XCTAssertEqual(alert.informativeText, "Permission denied")
    }

    func testInformativeOverrideReplacesInformativeText() {
        let error = NSError(
            domain: "Test",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "Underlying failure"]
        )

        let alert = AlertPresenter.makeAlert(
            for: error,
            messageOverride: "Save your document first",
            informativeOverride: "Hi Markdown saves dropped images next to the document file."
        )

        XCTAssertEqual(alert.messageText, "Save your document first")
        XCTAssertEqual(
            alert.informativeText,
            "Hi Markdown saves dropped images next to the document file."
        )
    }

    func testAlertStyleIsWarning() {
        let error = NSError(domain: "Test", code: 4, userInfo: nil)

        let alert = AlertPresenter.makeAlert(for: error)

        XCTAssertEqual(alert.alertStyle, .warning)
    }

    func testMakeMessageAlertUsesProvidedTitleAndInformativeText() {
        let alert = AlertPresenter.makeMessageAlert(
            title: "Could not read the file",
            informativeText: "Permission denied"
        )

        XCTAssertEqual(alert.messageText, "Could not read the file")
        XCTAssertEqual(alert.informativeText, "Permission denied")
        XCTAssertEqual(alert.alertStyle, .warning)
    }
}

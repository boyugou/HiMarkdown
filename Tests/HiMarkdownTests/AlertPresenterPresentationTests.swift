import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AlertPresenterPresentationTests: XCTestCase {
    func testDefaultErrorPresentationUsesLocalizedDescriptionAsMessage() {
        let error = NSError(
            domain: "Test",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Disk is full"]
        )

        let presentation = AlertPresenterPresentation(
            error: error,
            messageOverride: nil,
            informativeOverride: nil
        )

        XCTAssertEqual(presentation.message, "Disk is full")
        XCTAssertEqual(presentation.informativeText, "")
        XCTAssertEqual(presentation.primaryButtonTitle, "OK")
        XCTAssertEqual(presentation.alertStyle, .warning)
    }

    func testMessageOverrideKeepsUnderlyingErrorAsInformativeText() {
        let error = NSError(
            domain: "Test",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Permission denied"]
        )

        let presentation = AlertPresenterPresentation(
            error: error,
            messageOverride: "Couldn’t save document",
            informativeOverride: nil
        )

        XCTAssertEqual(presentation.message, "Couldn’t save document")
        XCTAssertEqual(presentation.informativeText, "Permission denied")
    }

    func testInformativeOverrideReplacesUnderlyingErrorDetail() {
        let error = NSError(
            domain: "Test",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "Underlying failure"]
        )

        let presentation = AlertPresenterPresentation(
            error: error,
            messageOverride: "Save your document first",
            informativeOverride: "Hi Markdown saves dropped images next to the document file."
        )

        XCTAssertEqual(presentation.message, "Save your document first")
        XCTAssertEqual(
            presentation.informativeText,
            "Hi Markdown saves dropped images next to the document file."
        )
    }
}

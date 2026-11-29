import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AppAlertPresentationTests: XCTestCase {
    func testDocumentErrorUsesGenericDocumentTitle() {
        let alert = AppAlertPresentation.documentError("Could not open Draft.md.")

        XCTAssertEqual(alert.title, "Document Error")
        XCTAssertEqual(alert.message, "Could not open Draft.md.")
    }

    func testExportErrorKeepsExportTitleSeparateFromMessage() {
        let notification = HiMarkdownExportErrorNotification(
            format: "HTML",
            url: URL(fileURLWithPath: "/tmp/Export.html"),
            error: CocoaError(.fileWriteNoPermission)
        )

        let alert = AppAlertPresentation.exportError(notification)

        XCTAssertEqual(alert.title, notification.title)
        XCTAssertEqual(alert.message, notification.message)
        XCTAssertFalse(alert.message.contains(notification.title))
    }
}

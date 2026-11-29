import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class AppDiagnosticsTests: XCTestCase {
    func testLifecycleEventsDoNotContainDocumentPathsOrSourceText() {
        let recorder = AppDiagnosticsRecorder()
        let diagnostics = AppDiagnostics(record: recorder.record)

        diagnostics.record(.openedExternalDocument)
        diagnostics.record(.terminationCancelledForUnsavedWindow)
        diagnostics.record(.terminationAllowed)

        XCTAssertEqual(
            recorder.events,
            [
                "openedExternalDocument",
                "terminationCancelledForUnsavedWindow",
                "terminationAllowed"
            ]
        )
        XCTAssertFalse(recorder.events.contains { $0.contains("/tmp") || $0.contains("# ") })
    }
}

private final class AppDiagnosticsRecorder {
    private(set) var events: [String] = []

    func record(_ eventName: String) {
        events.append(eventName)
    }
}

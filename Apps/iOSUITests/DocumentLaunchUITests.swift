import XCTest

final class DocumentLaunchUITests: EditorUITestCase {
    func testRequestedFixtureWinsOverRestoredDocument() throws {
        let first = "First launch fixture."
        let app = try launchEditor(source: first, caret: first.utf16.count)
        app.typeText(" Edited.")
        XCTAssertTrue(waitForValue(first + " Edited.", in: app.textViews.firstMatch))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.terminate()

        let second = try launchEditor(source: "Second launch fixture.")
        XCTAssertEqual(second.textViews.firstMatch.value as? String, "Second launch fixture.")
    }
}

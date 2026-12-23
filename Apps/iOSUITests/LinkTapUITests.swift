import XCTest

final class LinkTapUITests: EditorUITestCase {
    private let source = "[Open example](https://example.com)\n\nAfter link."

    func testTappingALinkWhileNotEditingOpensIt() throws {
        let app = try launchEditor(source: source, caret: source.utf16.count)
        dismissKeyboard(in: app)
        capture("link-reading", app: app)
        textPoint(app.textViews.firstMatch, x: 48, y: 38).tap()
        // In the background, the app is suspended soon.
        let left = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.state != .runningForeground }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [left], timeout: 8), .completed, "the link opens through the system")
    }

    func testTappingALinkWhileEditingKeepsTheEditorOpen() throws {
        let app = try launchEditor(source: source, caret: source.utf16.count)
        let textView = app.textViews.firstMatch
        textPoint(textView, x: 48, y: 38).tap()
        app.typeText("X")
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue((textView.value as? String ?? "").contains("X"))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
    }
}

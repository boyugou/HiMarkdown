import XCTest

final class LinkTapUITests: EditorUITestCase {
    private let source = "[Open example](https://example.com)\n\nAfter link."

    func testTappingALinkWhileNotEditingOpensIt() throws {
        // An iPad with a hardware keyboard goes on writing after "Hide keyboard".
        let app = try launchEditor(source: source)
        capture("link-reading", app: app)
        textPoint(app.textViews.firstMatch, x: 48, y: 38).tap()
        let browser = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(browser.wait(for: .runningForeground, timeout: 20), "the link opens through the system")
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

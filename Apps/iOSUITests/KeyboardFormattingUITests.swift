import XCTest

/// The system keyboard reaches the document through entry points a unit test
/// cannot call, so the edits that protect hidden markup are checked here too.
final class KeyboardFormattingUITests: EditorUITestCase {
    private func toolbar(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews.containing(.button, identifier: "Bold").firstMatch
    }

    /// Link sits at the end of the row, past the visible edge on most devices.
    private func tapLink(in app: XCUIApplication) {
        let link = toolbar(app).buttons["Link"]
        for _ in 0..<4 where !link.isHittable { toolbar(app).swipeLeft(velocity: .slow) }
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: link)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
        link.tap()
    }

    func testBoldChosenOnAnEmptyLineAppliesToTheNextWord() throws {
        let source = "Intro\n\n"
        let app = try launchEditor(source: source, caret: source.utf16.count)
        let editor = app.textViews.firstMatch
        let bold = toolbar(app).buttons["Bold"]
        bold.tap()
        XCTAssertTrue(waitForValue(source, in: editor), "Choosing Bold leaves the document alone")
        XCTAssertTrue(bold.isSelected)
        capture("bold-chosen-on-an-empty-line", app: app)
        app.typeText("x")
        XCTAssertTrue(waitForValue("Intro\n\n**x**", in: editor))
        app.typeText("\n")
        app.typeText("a")
        XCTAssertTrue(waitForValue("Intro\n\n**x**\n\na", in: editor))
        XCTAssertFalse(bold.isSelected)
    }

    func testTypingAndDeletingAcrossABoldEdgeKeepsItsMarkersPaired() throws {
        let source = "One **bold words** and after"
        let selection = (source as NSString).range(of: "words** and")
        for (key, expected) in [
            ("Z", "One **bold** Z after"),
            (XCUIKeyboardKey.delete.rawValue, "One **bold**  after")
        ] {
            let app = try launchEditor(source: source, selection: selection)
            app.typeText(key)
            XCTAssertTrue(
                waitForValue(expected, in: app.textViews.firstMatch),
                String(describing: app.textViews.firstMatch.value)
            )
            app.terminate()
        }
    }

    func testEditingALinkAddressFromTheToolbar() throws {
        let source = "Read the [guide](https://example.com/old) today"
        let app = try launchEditor(source: source, caret: (source as NSString).range(of: "guide").location + 2)
        let editor = app.textViews.firstMatch
        tapLink(in: app)
        let address = app.descendants(matching: .any)["link.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertEqual(address.value as? String, "https://example.com/old")
        capture("link-editor", app: app)
        address.typeText("er")
        app.navigationBars["Edit Link"].buttons["Save"].tap()
        XCTAssertTrue(waitForValue(source.replacingOccurrences(of: "/old", with: "/older"), in: editor))

        tapLink(in: app)
        let remove = app.buttons["link.remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(waitForValue("Read the guide today", in: editor))
    }

    func testFormattingIsUnavailableInsideCode() throws {
        let source = "Before\n\n```swift\nlet count = 6\n```\n"
        let app = try launchEditor(
            source: source, caret: (source as NSString).range(of: "count").location,
            spokenValue: "Before\n\nswift code block: let count = 6\n"
        )
        XCTAssertFalse(toolbar(app).buttons["Bold"].isEnabled)
        XCTAssertFalse(toolbar(app).buttons["Heading"].isEnabled)
        XCTAssertTrue(toolbar(app).buttons["Undo"].exists)
        capture("toolbar-inside-code", app: app)
    }
}

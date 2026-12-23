import XCTest

/// The system keyboard reaches the document through entry points a unit test
/// cannot call, so the edits that protect hidden markup are checked here too.
final class KeyboardFormattingUITests: EditorUITestCase {
    private func choose(_ command: String, from menu: String, in app: XCUIApplication) {
        app.buttons[menu].tap()
        let item = app.buttons[command].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    func testBoldChosenOnAnEmptyLineAppliesToTheNextWord() throws {
        let source = "Intro\n\n"
        let app = try launchEditor(source: source, caret: source.utf16.count)
        let editor = app.textViews.firstMatch
        tapBold(in: app)
        XCTAssertTrue(waitForValue(source, in: editor), "Choosing Bold leaves the document alone")
        XCTAssertTrue(isBoldOn(in: app))
        capture("bold-chosen-on-an-empty-line", app: app)
        app.typeText("x")
        XCTAssertTrue(waitForValue("Intro\n\n**x**", in: editor))
        app.typeText("\n")
        app.typeText("a")
        XCTAssertTrue(waitForValue("Intro\n\n**x**\n\na", in: editor))
        XCTAssertFalse(isBoldOn(in: app))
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
        choose("Link", from: "editor.insert", in: app)
        let address = app.descendants(matching: .any)["link.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertEqual(address.value as? String, "https://example.com/old")
        capture("link-editor", app: app)
        address.typeText("er")
        app.navigationBars["Edit Link"].buttons["Save"].tap()
        XCTAssertTrue(waitForValue(source.replacingOccurrences(of: "/old", with: "/older"), in: editor))

        choose("Link", from: "editor.insert", in: app)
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
        // Bold is in the menu of Text Styles on an iPad with the keys on the screen.
        let bold = app.buttons["editor.bold"]
        XCTAssertFalse(bold.exists && bold.isEnabled)
        XCTAssertFalse(app.buttons["editor.list"].isEnabled)
        capture("controls-inside-code", app: app)
    }

    /// The keyboard has to load its settings again at the edge of the code
    /// without moving the controls above it.
    func testTheKeyboardCorrectsProseAndLeavesCodeAlone() throws {
        let app = try launchEditor(source: "Run it. ", caret: 8)
        let editor = app.textViews.firstMatch
        try XCTSkipUnless(app.keys["T"].waitForExistence(timeout: 5), "Needs the English software keyboard")
        tapKeys(["T", "e", "h", "space"], in: app)
        XCTAssertTrue(waitForValue("Run it. The ", in: editor), String(describing: editor.value))
        let control = app.buttons["editor.styles"]
        let place = control.frame
        app.typeText("`")
        XCTAssertTrue(app.keys["t"].waitForExistence(timeout: 5), "No capital letter in code")
        tapKeys(["t", "e", "h", "space", "space"], in: app)
        XCTAssertTrue(waitForValue("Run it. The `teh  `", in: editor), String(describing: editor.value))
        XCTAssertEqual(control.frame, place)
    }

    func testTheStylePanelTakesThePlaceOfTheKeyboard() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "An iPad has a menu instead")
        let app = try launchEditor(source: "Trail", caret: 5)
        let editor = app.textViews.firstMatch
        let styles = app.buttons["editor.styles"]
        let place = styles.frame
        styles.tap()
        let heading = app.buttons["Heading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertFalse(app.keys["space"].exists)
        XCTAssertEqual(styles.frame.minY, place.minY, accuracy: 1)
        heading.tap()
        app.buttons["Quote"].tap()
        XCTAssertTrue(app.buttons["Quote"].isSelected)
        capture("style-panel", app: app)
        styles.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 5))
        app.typeText("s")
        XCTAssertTrue(waitForValue("> ## Trails", in: editor), String(describing: editor.value))
    }

    func testAddingALinkToTheSelectedWords() throws {
        let source = "Read our site today"
        let app = try launchEditor(source: source, selection: (source as NSString).range(of: "our site"))
        choose("Link", from: "editor.insert", in: app)
        let address = app.descendants(matching: .any)["link.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["link.text"].value as? String, "our site")
        let add = app.navigationBars["Add Link"].buttons["Add"]
        XCTAssertFalse(add.isEnabled)
        address.typeText("example.com")
        capture("new-link", app: app)
        add.tap()
        XCTAssertTrue(waitForValue("Read [our site](https://example.com) today", in: app.textViews.firstMatch))
    }

    private func tapKeys(_ keys: [String], in app: XCUIApplication) {
        for key in keys { app.keys[key].tap() }
    }
}

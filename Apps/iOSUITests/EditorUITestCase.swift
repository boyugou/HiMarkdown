import XCTest

/// On an iPad simulator, turn on Reduce Motion before running these tests:
/// `simctl spawn <device> defaults write com.apple.Accessibility ReduceMotionEnabled -bool true`,
/// then restart the simulator. Without it, the system's glass controls can
/// keep an animation that never ends after the keyboard toolbar changes, and
/// every step then waits a minute for the app to become idle.
@MainActor
class EditorUITestCase: XCTestCase {
    /// The widest text column at the default text size.
    static let columnWidth: CGFloat = 680

    /// A test that fails while the device lies on its side leaves it like that.
    override func setUp() async throws {
        try await super.setUp()
        XCUIDevice.shared.orientation = .portrait
    }

    func application(bodyFontSize: Int = 17) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += ["-himarkdown.bodyFontSize", String(bodyFontSize), "-himarkdown.outlineVisible", "NO"]
        app.launchEnvironment["HIMARKDOWN_ISOLATED_STORE"] = "1"
        return app
    }

    func launchEditor(
        source: String,
        caret: Int? = nil,
        selection: NSRange? = nil,
        spokenValue: String? = nil,
        smartPunctuation: Bool? = nil,
        clipboard: String? = nil,
        isReading: Bool = false
    ) throws -> XCUIApplication {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("editor-fixture-\(UUID().uuidString).md")
        try Data(source.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let app = application()
        if let smartPunctuation {
            app.launchArguments += ["-himarkdown.smartPunctuation", smartPunctuation ? "YES" : "NO"]
        }
        app.launchEnvironment["HIMARKDOWN_OPEN_SAMPLE"] = isReading ? "reading" : "1"
        app.launchEnvironment["HIMARKDOWN_SAMPLE_FILE"] = url.path
        if let clipboard { app.launchEnvironment["HIMARKDOWN_SAMPLE_CLIPBOARD"] = clipboard }
        if let caret { app.launchEnvironment["HIMARKDOWN_CARET"] = String(caret) }
        if let selection { app.launchEnvironment["HIMARKDOWN_SELECT"] = "\(selection.location),\(selection.length)" }
        app.launch()
        let textView = app.textViews.firstMatch
        let expected = spokenValue ?? source
        guard textView.waitForExistence(timeout: 10), waitForValue(expected, in: textView, timeout: 20) else {
            capture("unexpected-launch-content", app: app)
            XCTFail("Expected fixture value \(expected.debugDescription), got \(String(describing: textView.value))")
            throw FixtureError.unexpectedContent
        }
        return app
    }

    @discardableResult
    func waitForValue(_ source: String, in textView: XCUIElement, timeout: TimeInterval = 15) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", source),
            object: textView
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// An iPad with a hardware keyboard shows no keys, so nothing covers the page.
    func dismissKeyboard(in app: XCUIApplication) {
        guard UIDevice.current.userInterfaceIdiom == .phone || app.keyboards.firstMatch.exists else { return }
        // The iPad's keyboard has a key of its own for this.
        let dismiss = UIDevice.current.userInterfaceIdiom == .pad
            ? app.keyboards.buttons["Hide keyboard"]
            : app.buttons["editor.hideKeyboard"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: dismiss)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        dismiss.tap()
        let hidden = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: app.keyboards.firstMatch
        )
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
    }

    func capture(_ name: String, app: XCUIApplication) {
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The short fixtures stay at the top; account for the centered iPad column. `y` counts from
    /// the lower edge of the navigation bar, under which the page goes on.
    func textPoint(_ textView: XCUIElement, x: CGFloat, y: CGFloat) -> XCUICoordinate {
        let gutter = max(12, (textView.frame.width - Self.columnWidth) / 2)
        let bar = XCUIApplication().buttons["editor.options"].frame.maxY + 16
        let top = max(0, bar - textView.frame.minY)
        return textView.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: gutter + x, dy: top + y))
    }

    /// Beside the word suggestions of an iPad, the styles for words are in a menu.
    func tapBold(in app: XCUIApplication) {
        let styles = app.buttons["editor.styles"]
        XCTAssertTrue(styles.waitForExistence(timeout: 5))
        let bold = app.buttons["editor.bold"]
        if bold.exists { return bold.tap() }
        styles.tap()
        let item = app.buttons["Bold"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    func isBoldOn(in app: XCUIApplication) -> Bool {
        let bold = app.buttons["editor.bold"]
        return (bold.exists ? bold : app.buttons["editor.styles"]).isSelected
    }

    /// An iPad has room for fewer controls while the keys are on the screen, and
    /// keeps its bar hidden after "Hide keyboard" and a key of a hardware keyboard.
    func press(
        _ control: XCUIElement, orType key: String, _ modifiers: XCUIElement.KeyModifierFlags = [],
        in field: XCUIElement
    ) {
        if control.exists { control.tap() } else { field.typeKey(key, modifierFlags: modifiers) }
    }

    private enum FixtureError: Error { case unexpectedContent }
}

import XCTest

/// On an iPad simulator, turn on Reduce Motion before running these tests:
/// `simctl spawn <device> defaults write com.apple.Accessibility ReduceMotionEnabled -bool true`,
/// then restart the simulator. Without it, the system's glass controls can
/// keep an animation that never ends after the keyboard toolbar changes, and
/// every step then waits a minute for the app to become idle.
@MainActor
class EditorUITestCase: XCTestCase {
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
        clipboard: String? = nil
    ) throws -> XCUIApplication {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("editor-fixture-\(UUID().uuidString).md")
        try Data(source.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let app = application()
        if let smartPunctuation {
            app.launchArguments += ["-himarkdown.smartPunctuation", smartPunctuation ? "YES" : "NO"]
        }
        app.launchEnvironment["HIMARKDOWN_OPEN_SAMPLE"] = "1"
        app.launchEnvironment["HIMARKDOWN_SAMPLE_FILE"] = url.path
        if let clipboard { app.launchEnvironment["HIMARKDOWN_SAMPLE_CLIPBOARD"] = clipboard }
        if let caret { app.launchEnvironment["HIMARKDOWN_CARET"] = String(caret) }
        if let selection { app.launchEnvironment["HIMARKDOWN_SELECT"] = "\(selection.location),\(selection.length)" }
        app.launch()
        let textView = app.textViews.firstMatch
        let expected = spokenValue ?? source
        guard textView.waitForExistence(timeout: 10), waitForValue(expected, in: textView) else {
            capture("unexpected-launch-content", app: app)
            XCTFail("Expected fixture value \(expected.debugDescription), got \(String(describing: textView.value))")
            throw FixtureError.unexpectedContent
        }
        return app
    }

    @discardableResult
    func waitForValue(_ source: String, in textView: XCUIElement) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", source),
            object: textView
        )
        return XCTWaiter.wait(for: [expectation], timeout: 5) == .completed
    }

    func dismissKeyboard(in app: XCUIApplication) {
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

    /// The short fixtures stay at the top; account for the centered iPad column.
    func textPoint(_ textView: XCUIElement, x: CGFloat, y: CGFloat) -> XCUICoordinate {
        let gutter = max(12, (textView.frame.width - 760) / 2)
        return textView.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: gutter + x, dy: y))
    }

    private enum FixtureError: Error { case unexpectedContent }
}

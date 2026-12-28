import XCTest

/// Headless visual captures for three roadmap "(verify live)" questions that can
/// only be answered by looking at the running app, not by reading code:
///
///  1. My Files row text scaling at a large Dynamic Type size (do the list-cell
///     labels grow with the accessibility content-size category, or stay fixed?).
///  2. The Settings and Statistics sheets on a large iPad (does `.formSheet` with
///     `[.medium(), .large()]` detents render as a cramped centered card, or fill
///     enough of the screen to read well?).
///  3. The keyboard formatting toolbar at the narrowest supported width (iPhone
///     SE): is the scrollable accessory bar laid out cleanly with nothing clipped
///     or overlapping, versus the roomier width where the same actions fit
///     without scrolling?
///
/// Each test drives an existing `HIMARKDOWN_*` launch seam, waits for the surface
/// to settle, and attaches a full-window screenshot (kept always) so the PNG can
/// be pulled out of the `.xcresult` bundle with
/// `xcrun xcresulttool export attachments`. These are capture-only: they assert
/// the surface presented, and the visual judgement is made from the extracted
/// image (a pixel oracle for "does it look good" would be brittle and is not the
/// point here).
final class LiveVisualCheckUITests: XCTestCase {
    private func attach(_ name: String, _ app: XCUIApplication) {
        // Let the presentation animation, overlay glyphs, and any scroll settle.
        Thread.sleep(forTimeInterval: 2.0)
        let shot = app.windows.firstMatch.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func baseLaunch(_ extraEnv: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        for (k, v) in extraEnv { app.launchEnvironment[k] = v }
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        return app
    }

    // MARK: - 1. My Files Dynamic Type

    /// Seeds demo documents and captures the browser list, so its row layout can
    /// be inspected. Dynamic Type scaling of the rows is verified out of band by
    /// driving the *system* content-size category with
    /// `xcrun simctl ui <device> content_size accessibility-extra-extra-extra-large`
    /// and re-capturing — the standard XCUITest `-UIPreferredContentSizeCategoryName`
    /// launch argument does not reliably take effect on the simulator, whereas the
    /// system override does and shows the `UIListContentConfiguration` rows growing
    /// (name + date), confirming they are already Dynamic-Type-aware.
    func testMyFilesRowLayout() {
        let app = baseLaunch(["HIMARKDOWN_SEED_DEMO": "1"])
        app.launch()
        let row = app.staticTexts["Meeting Notes"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "the seeded browser list presents")
        attach("myfiles-row-layout", app)
    }

    // MARK: - 2. iPad Settings / Statistics form sheet

    func testSettingsSheetPresentation() {
        let app = baseLaunch(["HIMARKDOWN_OPEN_SAMPLE": "1", "HIMARKDOWN_PRESENT_SETTINGS": "1"])
        app.launch()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 15), "the editor presents")
        attach("settings-sheet", app)
    }

    func testStatisticsSheetPresentation() {
        let app = baseLaunch(["HIMARKDOWN_OPEN_SAMPLE": "1", "HIMARKDOWN_PRESENT_STATISTICS": "1"])
        app.launch()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 15), "the editor presents")
        attach("statistics-sheet", app)
    }

    // MARK: - 3. Keyboard formatting toolbar at the narrowest width

    /// Opens the sample document, which auto-focuses the editor and raises the
    /// keyboard, so the format accessory bar is on screen. On an iPhone SE this
    /// captures the toolbar at the narrowest supported width; run on a Pro Max
    /// (or iPad) it captures the wider layout for comparison.
    func testKeyboardToolbarLayout() {
        let app = baseLaunch(["HIMARKDOWN_OPEN_SAMPLE": "1"])
        app.launch()
        let textView = app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 15), "the editor presents")
        // The sample auto-focuses; confirm the toolbar is up before shooting.
        // Beside the word suggestions of an iPad, Bold is in the menu of the styles.
        XCTAssertTrue(app.buttons["editor.styles"].waitForExistence(timeout: 10), "the keyboard toolbar shows")
        attach("keyboard-toolbar", app)
    }
}

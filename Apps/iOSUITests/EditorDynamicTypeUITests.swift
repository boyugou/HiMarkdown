import XCTest

/// Live capture for the roadmap "editor text ignores Dynamic Type" residual:
/// the effective-font-size composition (stored slider value composed with
/// `UIFontMetrics(forTextStyle: .body).scaledValue(for:compatibleWith:)`) and
/// the `traitCollectionDidChange` re-render trigger are headlessly tested, but
/// the actual pixel result at large accessibility text sizes was never seen on
/// a simulator.
///
/// This test opens a body-text-rich document in the editor and attaches a
/// full-window screenshot (kept always) so the PNG can be pulled out of the
/// `.xcresult` bundle with `xcrun xcresulttool export attachments`. The system
/// content-size category is driven out of band between two runs with
/// `xcrun simctl ui <device> content_size <category>` — the standard XCUITest
/// `-UIPreferredContentSizeCategoryName` launch argument does not reliably take
/// effect on the simulator, whereas the system override does and is what the
/// editor's `UIFontMetrics` composition reads. Comparing the default-size and
/// accessibility-extra-extra-extra-large captures shows whether the editor body
/// text grows and stays legible / well-wrapped at the largest sizes.
final class EditorDynamicTypeUITests: XCTestCase {

    /// A document with enough plain body prose (plus a heading and a list) that
    /// line wrapping and vertical rhythm are visible, so a size change is easy
    /// to judge — not a one-liner where growth is ambiguous.
    private static let sampleDocument = """
    # Dynamic Type Check

    This paragraph carries enough plain body prose to wrap across several lines
    at the reading width, so a change in the effective font size is obvious from
    the number of lines it occupies and the height of each line.

    The editor composes the stored body size with the system text-size setting,
    so raising the accessibility content-size category should visibly enlarge
    every line here and reflow the wrapping accordingly.

    - A first list item, short.
    - A second list item that runs long enough to wrap on its own at a large size.
    - A third list item.

    A closing paragraph, so there is text below the list to confirm the whole
    document scales together rather than only the first block.
    """

    private func writeSampleDocument() throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dynamictype-check-\(UUID().uuidString).md")
        try Data(Self.sampleDocument.utf8).write(to: url)
        return url.path
    }

    private func attach(_ name: String, _ app: XCUIApplication) {
        // Let the editor's first-frame render and any overlay glyphs settle.
        Thread.sleep(forTimeInterval: 2.0)
        let shot = app.windows.firstMatch.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Opens the body-text-rich document in the editor and captures it. The
    /// active system content-size category (set out of band via
    /// `simctl ui content_size`) is what the capture reflects, so running this
    /// test at the default size and again at a large accessibility size yields
    /// the two frames to compare. The auto-focus keyboard is dismissed and the
    /// document scrolled to the top before the shot, so the body prose and list
    /// (not just the heading) are on screen and their wrapping is judgeable.
    func testEditorBodyTextAtCurrentContentSize() throws {
        let path = try writeSampleDocument()
        let app = XCUIApplication()
        app.launchEnvironment["HIMARKDOWN_OPEN_SAMPLE"] = "1"
        app.launchEnvironment["HIMARKDOWN_SAMPLE_FILE"] = path
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let textView = app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 30), "the editor presents")

        // The sample auto-focuses (keyboard up, covering the body). Dismiss it so
        // the paragraphs below the heading are visible in the capture.
        if app.keyboards.firstMatch.exists {
            let dismiss = app.buttons["Hide Keyboard"].firstMatch
            if dismiss.exists { dismiss.tap() } else { textView.swipeDown() }
        }
        // Bring the top of the document (heading + first paragraphs) into view.
        textView.swipeDown()

        attach("editor-body-text", app)
    }
}

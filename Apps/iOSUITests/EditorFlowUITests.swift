import XCTest

final class EditorFlowUITests: EditorUITestCase {
    func testTextSizeMenuReflectsTheReaderSizeLimits() {
        for size in [13, 17, 28] {
            let app = application(bodyFontSize: size)
            app.launchEnvironment["HIMARKDOWN_OPEN_SAMPLE"] = "1"
            app.launch()
            let options = app.buttons["editor.options"]
            XCTAssertTrue(options.waitForExistence(timeout: 10))
            options.tap()
            app.buttons["Text Size"].tap()
            let larger = app.buttons["Larger Text"]
            XCTAssertTrue(larger.waitForExistence(timeout: 5))
            XCTAssertEqual(larger.isEnabled, size < 28)
            XCTAssertEqual(app.buttons["Smaller Text"].isEnabled, size > 13)
            XCTAssertEqual(app.buttons["Reset Text Size"].isEnabled, size != 17)
            app.terminate()
        }
    }

    func testUndoAndRedoAListContinuationFromTheKeyboardToolbar() throws {
        let source = "- first"
        let app = try launchEditor(source: source, caret: source.utf16.count)
        let editor = app.textViews.firstMatch
        app.typeText("\n")
        let continued = source + "\n- "
        XCTAssertTrue(waitForValue(continued, in: editor))
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(waitForValue(source, in: editor))
        // An iPhone keeps Redo behind a touch and hold.
        if UIDevice.current.userInterfaceIdiom == .phone { app.buttons["editor.undo"].press(forDuration: 1) }
        let redo = app.buttons["Redo"].firstMatch
        XCTAssertTrue(redo.waitForExistence(timeout: 5))
        redo.tap()
        XCTAssertTrue(waitForValue(continued, in: editor))
    }

    func testTypingAListContinuesOnReturn() throws {
        let source = "A paragraph.\n"
        let app = try launchEditor(source: source, caret: source.utf16.count)
        app.typeText("\n- alpha\nbeta")
        XCTAssertTrue(waitForValue(source + "\n- alpha\n- beta", in: app.textViews.firstMatch))
    }

    func testKeyboardPreservesCodeFlagsAndUsesSmartQuotesInProse() throws {
        let source = "Use `tool -flag`."
        let caret = NSMaxRange((source as NSString).range(of: "-"))
        let code = try launchEditor(source: source, caret: caret, smartPunctuation: true)
        code.typeText("-")
        XCTAssertTrue(waitForValue("Use `tool --flag`.", in: code.textViews.firstMatch))
        code.terminate()

        let prose = try launchEditor(source: "Say ", caret: 4, smartPunctuation: true)
        prose.typeText("\"hello\"")
        XCTAssertTrue(waitForValue("Say “hello”", in: prose.textViews.firstMatch))
    }

    func testCopyAsPlainTextFromSelectionMenu() throws {
        let source = "Build notes\n\nUse **Release** and `-O` for benchmarks."
        let app = try launchEditor(source: source, selection: NSRange(location: 0, length: source.utf16.count))
        let editor = app.textViews.firstMatch
        let selection = textPoint(editor, x: 28, y: 38)
        selection.tap()
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Copy as Plain Text"))
            .firstMatch
        // The narrow menu has a second page. Paste belongs on the first one.
        let lastItem = app.menuItems["Paste"]
        if !copy.waitForExistence(timeout: 2), lastItem.exists {
            // The arrow to the next page has no accessibility element.
            lastItem.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 17, dy: 0))
                .tap()
        }
        guard copy.waitForExistence(timeout: 3) else {
            capture("selection-menu", app: app)
            XCTFail("Plain-text copy missing from selection menu: \(app.debugDescription)")
            return
        }
        capture("copy-as-plain-text-menu", app: app)
        copy.tap()
        XCTAssertTrue(waitForValue(source, in: editor))

        // Paste the payload produced by the menu action into the same selection.
        selection.tap()
        let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Paste")).firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 4), app.debugDescription)
        paste.tap()
        XCTAssertTrue(waitForValue("Build notes\n\nUse Release and -O for benchmarks.", in: editor))
    }

    func testKeyboardToolbarBoldWrapsSelection() throws {
        let app = try launchEditor(source: "plainword", caret: 9)
        let textView = app.textViews.firstMatch
        textPoint(textView, x: 28, y: 38).doubleTap()
        let bold = app.buttons["Bold"]
        XCTAssertTrue(bold.waitForExistence(timeout: 5))
        bold.tap()
        XCTAssertTrue(waitForValue("**plainword**", in: textView))
    }
}

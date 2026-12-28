import XCTest

final class ShareCaptureUITests: EditorUITestCase {
    func testShareACopyThroughTheSystemSheetAndOpenItFromMyFiles() throws {
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEED_DEMO"] = "1"
        app.launch()
        let original = app.collectionViews.staticTexts["Meeting Notes"].firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        let source = "# Meeting Notes\n\nDiscuss the roadmap and a short list of next steps.\n"
        XCTAssertTrue(waitForValue(source, in: app.textViews.firstMatch))
        app.navigationBars.buttons["Share"].tap()
        app.buttons["Markdown Document"].tap()
        let target = app.cells.matching(NSPredicate(format: "label == %@", "Hi Markdown")).firstMatch
        // The sheet fills in after its frame has opened. "More" would cover the app that then appears.
        if !target.waitForExistence(timeout: 20) || !target.isHittable {
            let more = app.cells.matching(NSPredicate(format: "label == %@", "More")).firstMatch
            if more.exists { more.tap() }
        }
        XCTAssertTrue(target.waitForExistence(timeout: 6), app.debugDescription)
        target.tap()
        let field = app.textFields.firstMatch
        // The first launch of the extension takes eight seconds on a slow machine.
        XCTAssertTrue(field.waitForExistence(timeout: 30), app.debugDescription)
        capture("share-extension-document", app: app)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        app.typeText(" Copy")
        app.buttons["Save"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 30), .completed)
        let copy = app.collectionViews.staticTexts["Meeting Notes Copy"].firstMatch
        if !copy.exists || !copy.isHittable {
            let done = app.navigationBars.buttons["editor.files"].firstMatch
            let available = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: done)
            if XCTWaiter.wait(for: [available], timeout: 5) == .completed { done.tap() }
        }
        XCTAssertTrue(copy.waitForExistence(timeout: 8), app.debugDescription)
        copy.tap()
        XCTAssertTrue(waitForValue(source, in: app.textViews.firstMatch))
    }
}

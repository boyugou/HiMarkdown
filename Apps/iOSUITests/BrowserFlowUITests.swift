import XCTest

final class BrowserFlowUITests: EditorUITestCase {
    func testSwitchingDocumentsKeepsEachFilesEdits() {
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEED_DEMO"] = "1"
        app.launch()
        func open(_ title: String) {
            let done = app.navigationBars.buttons["Done"]
            if done.exists, done.isHittable { done.tap() }
            let row = app.collectionViews.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        }
        let text = app.textViews.firstMatch
        func contains(_ phrase: String) -> Bool {
            let predicate = NSPredicate(format: "value CONTAINS %@", phrase)
            return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: text)],
                                  timeout: 5) == .completed
        }
        open("Meeting Notes")
        XCTAssertTrue(contains("roadmap"))
        textPoint(text, x: 85, y: 98).tap()
        app.typeText(" saved edit ")
        XCTAssertTrue(contains("saved edit"))
        open("Trip Plan")
        XCTAssertTrue(contains("Flights"))
        XCTAssertFalse((text.value as? String)?.contains("saved edit") ?? true)
        open("Meeting Notes")
        XCTAssertTrue(contains("saved edit"))
        capture("reopened-edited-document", app: app)
    }

    func testCreateDocumentOpensTheEditor() {
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launch()
        let add = app.navigationBars.buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "My Files exposes a labeled Add menu")
        capture("myfiles-browser", app: app)
        add.tap()
        let create = app.buttons["New Document"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        let textView = app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForValue("# \n", in: textView))
        app.typeText("A new document")
        XCTAssertTrue(waitForValue("# A new document\n", in: textView))
        capture("new-document-editing", app: app)
    }
}

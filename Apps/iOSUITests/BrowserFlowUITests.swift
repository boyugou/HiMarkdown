import XCTest
import UIKit

final class BrowserFlowUITests: EditorUITestCase {
    func testEmptyFolderScrollsBelowSearchWhileEditingOnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = application()
        app.launchArguments += ["-himarkdown.didSeedWelcome", "YES"]
        app.launchEnvironment["HIMARKDOWN_OPEN_SAMPLE"] = "1"
        app.launch()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 10))
        let search = app.searchFields.firstMatch
        let title = app.staticTexts["No Documents Yet"].firstMatch
        let files = app.collectionViews.containing(.staticText, identifier: "No Documents Yet").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(search.isHittable)
        XCTAssertTrue(app.navigationBars.buttons["Add"].firstMatch.isHittable)
        XCTAssertGreaterThanOrEqual(title.frame.minY, search.frame.maxY)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists)
        XCTAssertLessThanOrEqual(files.frame.maxY, keyboard.frame.minY + 1)
        capture("empty-files-sidebar", app: app)
        let hint = files.staticTexts["Tap + to create your first Markdown document or a folder."].firstMatch
        // The collection extends under the search bar. Start in visible content
        // directly above the keyboard, as someone scrolling the sidebar would.
        let start = files.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
        let end = files.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        for _ in 0..<3 where hint.frame.maxY > files.frame.maxY + 2 {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertLessThanOrEqual(hint.frame.maxY, files.frame.maxY + 2)
        XCTAssertGreaterThan(hint.frame.maxY, app.navigationBars["My Files"].frame.maxY)
        capture("empty-files-sidebar-scrolled", app: app)
        XCTAssertTrue(waitForValue("# Hi Markdown\n\nSample document.\n", in: app.textViews.firstMatch))
    }

    func testEmptySearchNamesTheQuery() {
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEARCH_QUERY"] = "Missing notes"
        app.launch()
        XCTAssertTrue(app.staticTexts["No Results"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No documents match “Missing notes”."].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["No Documents Yet"].exists)
    }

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

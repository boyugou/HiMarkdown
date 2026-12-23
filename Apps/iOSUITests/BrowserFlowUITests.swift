import UIKit
import XCTest

final class BrowserFlowUITests: EditorUITestCase {
    func testOpeningABodySearchResultLandsInTheMatchingSection() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if isPad { XCUIDevice.shared.orientation = .portrait } }
        let app = application()
        app.launchArguments += ["-himarkdown.didSeedWelcome", "NO"]
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("language label")
        let preview = app.collectionViews.staticTexts["Fenced blocks keep a monospaced style and a language label:"]
            .firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        capture("body-search-preview", app: app)
        preview.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        capture("opened-search-result", app: app)
        app.buttons["Outline"].tap()
        let code = app.collectionViews["document.outline"].cells["Code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(code.isSelected, "Open the section that supplied the preview")
        if !isPad {
            app.navigationBars["Outline"].buttons["Done"].tap()
            app.navigationBars["Welcome"].buttons["editor.files"].tap()
        } else {
            app.buttons["Outline"].tap()
        }
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "language label")
    }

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

    func testSavedEditRefreshesTheCurrentSearchResults() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if isPad { XCUIDevice.shared.orientation = .portrait } }
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEED_DEMO"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEARCH_QUERY"] = "list"
        app.launch()
        let preview = app.collectionViews.staticTexts["Discuss the roadmap and a short list of next steps."].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        preview.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        textPoint(editor, x: 40, y: 46).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("fresh list ")
        let savedText = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "fresh list"),
            object: editor
        )
        XCTAssertEqual(XCTWaiter.wait(for: [savedText], timeout: 5), .completed)
        let edited = try XCTUnwrap(editor.value as? String)
        let newHit = try XCTUnwrap(edited.range(of: "fresh list"))
        let oldHit = try XCTUnwrap(edited.range(of: "short list"))
        XCTAssertLessThan(newHit.lowerBound, oldHit.lowerBound)
        if isPad {
            dismissKeyboard(in: app)
            app.collectionViews.staticTexts["Trip Plan"].firstMatch.tap()
        } else {
            app.navigationBars["Meeting Notes"].buttons["editor.files"].tap()
        }
        XCTAssertTrue(app.collectionViews.staticTexts["Grocery List"].firstMatch.waitForExistence(timeout: 5))
        let updated = app.collectionViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "fresh list"))
            .firstMatch
        XCTAssertTrue(updated.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.exists)
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "list")
    }

    func testAnEmptyFolderLeadsBackToItsParent() {
        let app = application()
        app.launchArguments += ["-himarkdown.didSeedWelcome", "YES"]
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launch()
        XCTAssertTrue(app.navigationBars["My Files"].waitForExistence(timeout: 10))
        app.navigationBars["My Files"].buttons["Add"].tap()
        app.buttons["New Folder"].tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Surveys")
        app.alerts.buttons["Done"].tap()
        let folder = app.collectionViews.staticTexts["Surveys"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.tap()
        let bar = app.navigationBars["Surveys"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        XCTAssertTrue(bar.buttons["Select"].exists)
        capture("empty-folder", app: app)
        let back = bar.buttons["BackButton"].exists ? bar.buttons["BackButton"] : bar.buttons["My Files"]
        XCTAssertTrue(back.isHittable, bar.debugDescription)
        back.tap()
        XCTAssertTrue(app.navigationBars["My Files"].waitForExistence(timeout: 5))
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
    }

    /// A long word for "Select" once made the system move Add into an overflow menu.
    func testAddStaysInTheToolbarInALanguageWithLongWords() {
        let app = application()
        app.launchArguments += ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-himarkdown.didSeedWelcome", "YES"]
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launch()
        let bar = app.navigationBars["Meine Dateien"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        for name in ["Auswählen", "Sortieren nach", "Hinzufügen"] {
            XCTAssertTrue(bar.buttons[name].isHittable, bar.debugDescription)
        }
        let placeholder = app.staticTexts["Kein Dokument geöffnet"]
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertGreaterThan(placeholder.frame.minX, bar.frame.maxX, "The file list covers the placeholder")
        }
        capture("browser-german", app: app)
    }

    func testSwitchingDocumentsKeepsEachFilesEdits() {
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEED_DEMO"] = "1"
        app.launch()
        func open(_ title: String) {
            let done = app.navigationBars.buttons["editor.files"]
            if done.exists, done.isHittable { done.tap() }
            let row = app.collectionViews.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        }
        let text = app.textViews.firstMatch
        func contains(_ phrase: String) -> Bool {
            let predicate = NSPredicate(format: "value CONTAINS %@", phrase)
            return XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: predicate, object: text)],
                timeout: 5
            ) == .completed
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

    /// Leaving a document while one of its table cells is being edited keeps
    /// the edit and opens the other document.
    func testOpeningAnotherDocumentKeepsAnUnfinishedCellEdit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = application()
        app.launchArguments += ["-himarkdown.didSeedWelcome", "NO"]
        app.launchEnvironment["HIMARKDOWN_OPEN_BROWSER"] = "1"
        app.launchEnvironment["HIMARKDOWN_SEED_DEMO"] = "1"
        app.launch()
        let welcome = app.collectionViews.staticTexts["Welcome"].firstMatch
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        welcome.tap()
        XCTAssertTrue(app.navigationBars["Welcome"].waitForExistence(timeout: 5))
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        app.buttons["Outline"].tap()
        let tables = app.collectionViews["document.outline"].cells["Tables"]
        XCTAssertTrue(tables.waitForExistence(timeout: 5))
        tables.tap()
        app.buttons["Outline"].tap()
        let field = app.textViews["table-cell.editor"]
        let gutter = max(12, (editor.frame.width - EditorUITestCase.columnWidth) / 2)
        capture("table-section", app: app)
        for y in stride(from: CGFloat(200), through: 560, by: 30) where !field.exists {
            editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: gutter + 48, dy: y)).tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 3), "The sample needs a table to edit")
        app.typeText("Zed")
        // The first row is the only one above the keyboard on the smallest iPad.
        app.collectionViews.staticTexts["Grocery List"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Grocery List"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.state, .runningForeground)
        welcome.tap()
        XCTAssertTrue(app.navigationBars["Welcome"].waitForExistence(timeout: 5))
        let kept = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'Zed'"), object: editor)
        XCTAssertEqual(XCTWaiter.wait(for: [kept], timeout: 5), .completed, "The unfinished edit is kept")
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

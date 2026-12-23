import XCTest

/// Opening a document in the Files app while Hi Markdown is not running.
final class OpenFromFilesUITests: XCTestCase {
    func testOpensAndEditsTheOriginal() throws {
        guard let path = ProcessInfo.processInfo.environment["FILES_FOLDER"] else {
            throw XCTSkip("Needs the storage folder of the simulator's Files app")
        }
        let name = "Shared walk \(Int.random(in: 1000...9999))"
        let file = URL(fileURLWithPath: path).appendingPathComponent("\(name).md")
        try Data("# Shared walk\n\nAlong the river.".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let app = XCUIApplication()
        app.terminate()
        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.terminate()
        files.launch()
        let browse = files.tabBars.buttons["Browse"]
        if browse.waitForExistence(timeout: 20) { browse.tap(); browse.tap() }
        let local = files.cells.containing(.staticText, identifier: "On My iPhone").firstMatch
        if local.waitForExistence(timeout: 10) { local.tap() }
        let search = files.searchFields.firstMatch
        let cell = files.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        if !cell.waitForExistence(timeout: 15), search.exists {
            search.tap(); search.typeText(name)
        }
        capture("files")
        XCTAssertTrue(cell.waitForExistence(timeout: 15), files.debugDescription)
        cell.tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        let isRead = NSPredicate(format: "value CONTAINS %@", "Along the river.")
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation(for: isRead, evaluatedWith: editor)], timeout: 20), .completed
        )
        capture("opened")
        editor.tap()
        app.typeText("Edited. ")
        let deadline = Date().addingTimeInterval(20)
        app.navigationBars.buttons.firstMatch.tap()
        while try !String(contentsOf: file, encoding: .utf8).contains("Edited. "), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("Edited. "))
        let row = app.staticTexts[name]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        capture("list")
        row.swipeLeft()
        app.buttons["Remove from List"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

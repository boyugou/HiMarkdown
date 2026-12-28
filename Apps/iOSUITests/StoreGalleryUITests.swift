import XCTest

/// Pictures of the app for the store gallery, in every language that has a
/// folder in `Packaging/Gallery`. `script/store_gallery.sh` runs these; without
/// `HIMARKDOWN_GALLERY_OUTPUT` they do nothing.
final class StoreGalleryUITests: EditorUITestCase {
    private struct Card: Decodable {
        let notebook, survey, forecast, cell, typed: String
    }

    private static let gallery = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packaging/Gallery")

    private let output = ProcessInfo.processInfo.environment["HIMARKDOWN_GALLERY_OUTPUT"] ?? ""
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    func testEnglish() throws { try captureCards(language: "en-US", locale: "en_US") }

    func testSimplifiedChinese() throws { try captureCards(language: "zh-Hans", locale: "zh_CN") }

    private func captureCards(language: String, locale: String) throws {
        guard !output.isEmpty else { return }
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        let folder = Self.gallery.appendingPathComponent(language)
        let card = try JSONDecoder().decode(Card.self, from: Data(contentsOf: folder.appendingPathExtension("json")))
        func open(_ document: String, outline: Bool = false, dark: Bool = false) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launchArguments += ["-himarkdown.didSeedWelcome", "YES"]
            app.launchArguments += ["-himarkdown.outlineVisible", outline ? "YES" : "NO"]
            app.launchEnvironment["HIMARKDOWN_ISOLATED_STORE"] = "1"
            app.launchEnvironment["HIMARKDOWN_SAMPLE_FOLDER"] = folder.path
            app.launchEnvironment["HIMARKDOWN_SAMPLE_FILE"] = document
            app.launchEnvironment["HIMARKDOWN_HIDE_KEYBOARD"] = isPad ? "1" : "0"
            app.launchEnvironment["HIMARKDOWN_DARK"] = dark ? "1" : "0"
            app.launch()
            XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 20))
            return app
        }

        var app = open(card.notebook)
        // The same point is inside the cell in both languages.
        let cell = isPad ? CGVector(dx: 0.65, dy: 0.386) : CGVector(dx: 0.53, dy: 0.53)
        app.coordinate(withNormalizedOffset: cell).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(waitForValue(card.cell, in: field))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(card.typed)
        save("edit", language: language)

        app = open(card.survey, outline: isPad)
        if !isPad { app.buttons["editor.outline"].tap() }
        XCTAssertTrue(app.collectionViews["document.outline"].waitForExistence(timeout: 5))
        save("outline", language: language)

        app = open(card.forecast, dark: true)
        // The first diagram also starts the web view that draws it.
        Thread.sleep(forTimeInterval: 8)
        save("diagrams", language: language)
    }

    private func save(_ card: String, language: String) {
        Thread.sleep(forTimeInterval: 2)
        let device = isPad ? "ipad" : "iphone"
        let file = URL(fileURLWithPath: output).appendingPathComponent("\(language)-\(device)-\(card).png")
        XCTAssertNoThrow(try XCUIScreen.main.screenshot().pngRepresentation.write(to: file))
    }
}

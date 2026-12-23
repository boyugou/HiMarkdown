import UIKit
import XCTest

final class ReadingViewportUITests: EditorUITestCase {
    func testOutlineRowsExposeTheirRenderedTitlesAndCurrentSection() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if isPad { XCUIDevice.shared.orientation = .portrait } }
        let title = "阅读与编辑 The accessibility guide for snake_case and long section names"
        let source = "###### **阅读与编辑** The [accessibility guide](https://example.com/docs) for `snake_case` and long section names\n\nBody.\n\n##"
        let app = try launchEditor(source: source, caret: 0)
        app.buttons["Outline"].tap()
        let list = app.collectionViews["document.outline"]
        let row = list.cells[title]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.isSelected)
        XCTAssertGreaterThan(row.frame.height, 44)
        // With a hardware keyboard there are no keys.
        let keyboard = app.keyboards.firstMatch
        if isPad, keyboard.exists { XCTAssertLessThanOrEqual(list.frame.maxY, keyboard.frame.minY + 1) }
        let unnamed = list.cells["Heading 2"]
        capture("outline-accessible-titles", app: app)
        if !unnamed.isHittable { list.swipeUp() }
        XCTAssertTrue(unnamed.isHittable)
        unnamed.tap()
        if isPad { XCTAssertTrue(unnamed.isSelected) }
        XCTAssertTrue(waitForValue(source, in: app.textViews.firstMatch))
    }

    func testReadASectionFromTheOutlineThenEditItsBody() throws {
        let sections = (0..<12).map { index in
            "# Section \(index)\n\n" + String(
                repeating: "A paragraph in section \(index).\n\n",
                count: index < 5
                    ? 125
                    : 12
            )
        }
        let source = sections.joined()
        let app = try launchEditor(source: source, caret: 0)
        dismissKeyboard(in: app)
        app.buttons["Outline"].tap()
        let title = app.collectionViews["document.outline"].cells["Section 5"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        let editor = app.textViews.firstMatch
        capture("outline-target", app: app)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        // A tap below the heading should edit a paragraph in the chosen section.
        textPoint(editor, x: 50, y: 175).tap()
        app.typeText("Q")
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let result = editor.value as? String, let marker = result.firstIndex(of: "Q") else { return false }
            let prefix = String(result[..<marker])
            return prefix.range(of: "# Section 5\n") != nil && !prefix.contains("# Section 6\n")
                && result.replacingOccurrences(of: "Q", with: "") == source
        }, object: nil)
        let outcome = XCTWaiter.wait(for: [expectation], timeout: 5)
        let offset = ((editor.value as? String ?? "") as NSString).range(of: "Q").location
        XCTAssertEqual(
            outcome,
            .completed,
            "Insertion at \(offset), expected inside \((source as NSString).range(of: sections[5]))"
        )
    }

    func testOpenOutlineFollowsTheAvailableSpaceAcrossIPadRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = try launchEditor(source: "# First\n\nNotes.\n\n# Second\n\nMore notes.", caret: 0)
        dismissKeyboard(in: app)
        let toggle = app.buttons["Outline"]
        let row = app.collectionViews["document.outline"].cells["Second"].firstMatch
        let sheet = app.navigationBars["Outline"]
        toggle.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(sheet.exists)
        XCUIDevice.shared.orientation = .portrait
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
        toggle.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: sheet)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 5), .completed)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    func testReadingImageKeepsItsAspectRatioAcrossRotation() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 500)).image { context in
            UIColor(red: 0.25, green: 0.55, blue: 0.75, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 500))
            UIColor(red: 0.85, green: 0.68, blue: 0.40, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 300, width: 1000, height: 200))
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 100, y: 70, width: 120, height: 120))
        }
        let data = try XCTUnwrap(image.pngData()).base64EncodedString()
        let source = "![Panorama](data:image/png;base64,\(data))\n\nProse below the image stays readable after rotation."
        let spoken = "Panorama\n\nProse below the image stays readable after rotation."
        XCUIDevice.shared.orientation = .portrait
        let app = try launchEditor(source: source, caret: 0, spokenValue: spoken)
        dismissKeyboard(in: app)
        capture("reading-image-portrait", app: app)
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, label): (UIDeviceOrientation, String) in [
            (.landscapeLeft, "landscape"),
            (.portrait, "portrait-return")
        ] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(waitForValue(spoken, in: app.textViews.firstMatch))
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            capture("reading-image-\(label)", app: app)
            if orientation == .landscapeLeft {
                app.textViews.firstMatch.swipeUp()
                XCTAssertTrue(waitForValue(spoken, in: app.textViews.firstMatch))
                XCTAssertFalse(app.keyboards.firstMatch.exists)
                capture("reading-image-landscape-scrolled", app: app)
            }
        }
    }

    func testReadingTableResizesAndItsFarColumnRemainsEditable() throws {
        let detail = String(repeating: "Readable words follow the width of this column. ", count: 5)
            .trimmingCharacters(in: .whitespaces)
        let source = "| Name | Value |\n| --- | ---: |\n| \(detail) | 1 |\n\nProse below the table follows the same text column."
        let spoken = "Table, 1 rows, 2 columns. Row 1: Name: \(detail), Value: 1\n\nProse below the table follows the same text column."
        XCUIDevice.shared.orientation = .portrait
        let app = try launchEditor(source: source, caret: 0, spokenValue: spoken)
        dismissKeyboard(in: app)
        let textView = app.textViews.firstMatch
        capture("reading-table-portrait", app: app)
        defer { XCUIDevice.shared.orientation = .portrait }
        var rotations: [(UIDeviceOrientation, String)] = [(.landscapeLeft, "landscape")]
        if UIDevice.current.userInterfaceIdiom == .pad {
            rotations.append((.portraitUpsideDown, "portrait-upside-down"))
        }
        rotations.append((.portrait, "portrait-return"))
        for (orientation, label) in rotations {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(waitForValue(spoken, in: textView))
            if orientation == .portraitUpsideDown {
                let portrait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    app.frame.height > app.frame.width
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 5), .completed)
            }
            capture("reading-table-\(label)", app: app)
            // The header's far edge moves with the reading grid. A stale raster
            // leaves this tap outside the visible table after a wider rotation.
            let columnWidth = min(Self.columnWidth, textView.frame.width - 24)
            textPoint(textView, x: columnWidth - 24, y: 46).tap()
            let field = app.textViews["table-cell.editor"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Value")
            app.buttons["table-cell.cancel"].tap()
            XCTAssertTrue(waitForValue(spoken, in: textView))
            XCTAssertFalse(field.exists)
        }
    }
}

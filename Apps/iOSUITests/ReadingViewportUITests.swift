import XCTest
import UIKit

final class ReadingViewportUITests: EditorUITestCase {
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
        for (orientation, label): (UIDeviceOrientation, String) in [(.landscapeLeft, "landscape"), (.portrait, "portrait-return")] {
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
            let columnWidth = min(760, textView.frame.width - 24)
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

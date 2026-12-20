import CoreGraphics
import ImageIO
import XCTest

/// Captures the editor with a selection spanning a rendered block-image
/// construct (a table, then a display-math block), so a headless screenshot can
/// answer whether UITextView's TextKit selection rendering leaves an
/// un-tinted gap over the block-image glyph — the iOS analogue of the AppKit
/// `drawBlockImageSelectionTint` bug (a selected table/math reading as
/// unselected because the selection band paints behind the drawn image only).
///
/// Finding: iOS does NOT have the bug. TextKit 1 fills the selection over the
/// block carrier's line fragment, and the glyph is drawn over that same
/// fragment, so the tint covers the whole block automatically —
/// `testSelectionAcrossTableBlockIsUniformlyTinted` pins this by asserting the
/// selection tint is continuous across the rendered table with no wide gap.
///
/// The document and the selection range are injected through launch seams
/// (`HIMARKDOWN_SAMPLE_FILE`, `HIMARKDOWN_SELECT`), so the capture is
/// deterministic and needs no touch-drag choreography. The selection is set
/// programmatically on the real `UITextView`; TextKit paints the selection
/// highlight identically whether the range came from a drag or an API set, so
/// the screenshot faithfully shows the production selection-rendering path.
final class BlockImageSelectionTintUITests: EditorUITestCase {
    private static let sampleDocument = """
    # Selection Tint Check

    Text line before the table block.

    | Feature   | Where it shows  |
    | --------- | --------------- |
    | Headings  | Larger, bolder  |
    | Emphasis  | Right in a line |

    Text line after the table block.

    Text line before the math block.

    $$
    \\int_0^1 x^2 \\, dx = \\frac{1}{3}
    $$

    Text line after the math block.
    """

    /// UTF-16 (NSString) offset,length ranges into `sampleDocument` that span
    /// each block plus a plain text line on either side. Computed once so a doc
    /// edit that shifts them is caught by the range-vs-string assertion below.
    private static let tableSelectRange = "24,196"
    private static let mathSelectRange = "222,105"

    private func writeSampleDocument() throws -> String {
        // Sanity-check the precomputed ranges still land where intended, so a
        // future doc edit can't silently select the wrong region.
        let ns = Self.sampleDocument as NSString
        let table = Self.rangeComponents(Self.tableSelectRange)
        XCTAssertTrue(
            ns.substring(with: table).hasPrefix("Text line before the table"),
            "table range start drifted"
        )
        XCTAssertTrue(
            ns.substring(with: table).hasSuffix("Text line after the table block."),
            "table range end drifted"
        )
        let math = Self.rangeComponents(Self.mathSelectRange)
        XCTAssertTrue(
            ns.substring(with: math).hasPrefix("Text line before the math"),
            "math range start drifted"
        )
        XCTAssertTrue(
            ns.substring(with: math).hasSuffix("Text line after the math block."),
            "math range end drifted"
        )

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tint-check-\(UUID().uuidString).md")
        try Data(Self.sampleDocument.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url.path
    }

    private static func rangeComponents(_ raw: String) -> NSRange {
        let parts = raw.split(separator: ",").compactMap { Int($0) }
        return NSRange(location: parts[0], length: parts[1])
    }

    private func launch(selecting range: String, samplePath: String) -> XCUIApplication {
        let app = application()
        app.launchEnvironment["HIMARKDOWN_OPEN_SAMPLE"] = "1"
        app.launchEnvironment["HIMARKDOWN_SAMPLE_FILE"] = samplePath
        app.launchEnvironment["HIMARKDOWN_SELECT"] = range
        app.launch()
        return app
    }

    /// Attaches the full window for visual inspection. Deliberately does NOT touch the text
    /// view: the launch seam set the selection and scrolled it into view, and
    /// any tap/swipe here would collapse the selection (a drag repositions the
    /// caret) — the selection highlight is the whole subject of the capture, so
    /// it must survive to draw time. The block is scrolled above the auto-focus
    /// keyboard by the seam's `scrollRangeToVisible`, so it is on screen without
    /// dismissing anything.
    @discardableResult
    private func captureSelection(named name: String, app: XCUIApplication) -> XCUIScreenshot {
        let textView = app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 15), "editor presents")

        // Let the selection highlight, overlay glyphs, and the scroll settle
        // before the shot; the text view keeps first responder (keyboard up),
        // so the selection is painted.
        Thread.sleep(forTimeInterval: 2.0)

        let screenshot = app.windows.firstMatch.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return screenshot
    }

    /// Selection over a rendered table (a block-image glyph on the same draw
    /// path as math and diagrams) must be tinted continuously across the whole
    /// grid, with no un-tinted band — the iOS analogue of the AppKit
    /// `drawBlockImageSelectionTint` bug. A gap here would mean TextKit left the
    /// block-image glyph reading as unselected. The assertion scans the
    /// screenshot for the selection tint's horizontal extent and rejects any
    /// wide interior gap, so a regression that reintroduces the AppKit bug on
    /// iOS fails the test rather than only showing up in the attached image.
    func testSelectionAcrossTableBlockIsUniformlyTinted() throws {
        let path = try writeSampleDocument()
        let app = launch(selecting: Self.tableSelectRange, samplePath: path)
        let shot = captureSelection(named: "table-selection", app: app)

        let windowImage = try Self.cgImage(from: shot)
        // Scope the scan to the actual editor column. Sidebar file icons use
        // the same accent color, and element screenshots can include the window.
        let windowFrame = app.windows.firstMatch.frame
        let editorFrame = app.textViews.firstMatch.frame.intersection(windowFrame)
        let scaleX = CGFloat(windowImage.width) / windowFrame.width
        let scaleY = CGFloat(windowImage.height) / windowFrame.height
        let editorPixels = CGRect(
            x: (editorFrame.minX - windowFrame.minX) * scaleX,
            y: (editorFrame.minY - windowFrame.minY) * scaleY,
            width: editorFrame.width * scaleX,
            height: editorFrame.height * scaleY
        )
        let image = try XCTUnwrap(windowImage.cropping(to: editorPixels), "the editor has a visible image region")
        // Scan every row of the selection band and record each row's tint span.
        // The table body and the fully-selected interior text lines span the full
        // text column; the trailing line ends at the selection grabber and is
        // narrower, and the keyboard region has no wide tint. So the WIDEST tint
        // spans in the image are the full-column rows (table + interior lines) —
        // layout-independent, no need to guess the table's y. Assert continuity
        // only on those maximal-width rows: an un-tinted band over the table's
        // block-image glyph (the AppKit bug) would show up as a wide interior gap
        // on exactly those rows.
        var spans: [(y: Int, lo: Int, hi: Int, width: Int)] = []
        for y in stride(from: 0, to: image.height, by: 6) {
            guard let span = Self.tintSpan(in: image, y: y), span.width > image.width / 3 else { continue }
            spans.append((y, span.lo, span.hi, span.width))
        }
        let maxWidth = spans.map(\.width).max() ?? 0
        XCTAssertGreaterThan(
            maxWidth,
            image.width / 2,
            "no wide selection-tinted row found; the selection may not have painted"
        )

        // Rows within 5% of the widest span are full-column rows.
        let fullWidth = spans.filter { $0.width >= maxWidth - image.width / 20 }
        XCTAssertFalse(fullWidth.isEmpty, "no full-column selected row (table / interior line) to check")
        for span in fullWidth {
            let gap = Self.widestInteriorGap(in: image, y: span.y, from: span.lo, to: span.hi)
            XCTAssertLessThanOrEqual(
                gap, image.width / 20,
                "selection tint has a \(gap)px interior gap at y=\(span.y) (span \(span.lo)..\(span.hi)); a wide gap over a full-column row is the AppKit block-image-selection bug reappearing on iOS"
            )
        }
    }

    func testSelectionAcrossMathBlock() throws {
        let path = try writeSampleDocument()
        let app = launch(selecting: Self.mathSelectRange, samplePath: path)
        captureSelection(named: "math-selection", app: app)
    }

    // MARK: - Pixel helpers

    private static func cgImage(from shot: XCUIScreenshot) throws -> CGImage {
        let data = shot.pngRepresentation as CFData
        guard let source = CGImageSourceCreateWithData(data, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw XCTSkip("screenshot PNG could not be decoded in this environment")
        }
        return image
    }

    /// True for the muted-cyan dark-theme selection fill (measured ~ RGB
    /// (27,65,70)…(45,84,89)): green and blue each clearly above red — a real
    /// cyan bias, not a neutral gray. The bias test excludes gray keyboard keys,
    /// toolbar chrome, and near-black background (all with g≈b≈r), so only the
    /// selection band and the brighter cyan-biased glyphs sitting on it count.
    private static func isTint(_ r: Int, _ g: Int, _ b: Int) -> Bool {
        g - r >= 15 && b - r >= 15 && b >= 45
    }

    /// Reads one row of RGBA pixels once and returns a per-x tint mask.
    private static func tintMask(in image: CGImage, y: Int) -> [Bool]? {
        let width = image.width, height = image.height
        guard y >= 0, y < height else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: info
        ) else { return nil }
        // Draw only the target row into a 1-px-tall context.
        ctx.draw(image, in: CGRect(x: 0, y: -CGFloat(height - 1 - y), width: CGFloat(width), height: CGFloat(height)))
        return (0..<width).map { x in
            let o = x * 4
            return isTint(Int(pixels[o]), Int(pixels[o + 1]), Int(pixels[o + 2]))
        }
    }

    private static func tintSpan(in image: CGImage, y: Int) -> (lo: Int, hi: Int, width: Int)? {
        guard let mask = tintMask(in: image, y: y) else { return nil }
        let xs = mask.enumerated().filter { $0.element }.map { $0.offset }
        guard let lo = xs.first, let hi = xs.last else { return nil }
        return (lo, hi, hi - lo)
    }

    private static func widestInteriorGap(in image: CGImage, y: Int, from lo: Int, to hi: Int) -> Int {
        guard let mask = tintMask(in: image, y: y) else { return 0 }
        var widest = 0, run = 0
        for x in lo...hi {
            if mask[x] { run = 0 } else { run += 1; widest = max(widest, run) }
        }
        return widest
    }
}

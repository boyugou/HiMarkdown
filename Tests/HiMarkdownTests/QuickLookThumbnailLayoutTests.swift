import XCTest
import CoreGraphics
import MarkdownExport

/// The Quick Look thumbnail's page layout is pure geometry (rectangles + font
/// sizes for a canvas), so it is verified here without a graphics context.
final class QuickLookThumbnailLayoutTests: XCTestCase {
    private let canvas = CGSize(width: 512, height: 662)

    private func assertContained(_ inner: CGRect, in outer: CGRect, _ label: String) {
        XCTAssertGreaterThanOrEqual(inner.minX, outer.minX - 0.5, "\(label) minX")
        XCTAssertGreaterThanOrEqual(inner.minY, outer.minY - 0.5, "\(label) minY")
        XCTAssertLessThanOrEqual(inner.maxX, outer.maxX + 0.5, "\(label) maxX")
        XCTAssertLessThanOrEqual(inner.maxY, outer.maxY + 0.5, "\(label) maxY")
    }

    func testPageCardAndContentContainedInCanvas() {
        let layout = QuickLookThumbnailLayout.compute(canvasSize: canvas, requestedBodyLines: 6)
        let canvasRect = CGRect(origin: .zero, size: canvas)
        assertContained(layout.pageRect, in: canvasRect, "page")
        assertContained(layout.titleRect, in: layout.pageRect, "title")
        assertContained(layout.accentRuleRect, in: layout.pageRect, "accent")
        for (i, rect) in layout.bodyLineRects.enumerated() {
            assertContained(rect, in: layout.pageRect, "body[\(i)]")
        }
    }

    func testVerticalOrderingTitleAboveAccentAboveBody() {
        let layout = QuickLookThumbnailLayout.compute(canvasSize: canvas, requestedBodyLines: 5)
        XCTAssertLessThanOrEqual(layout.titleRect.maxY, layout.accentRuleRect.minY + 0.5)
        if let first = layout.bodyLineRects.first {
            XCTAssertLessThanOrEqual(layout.accentRuleRect.maxY, first.minY + 0.5)
        }
        // Body lines strictly descend and do not overlap.
        for pair in zip(layout.bodyLineRects, layout.bodyLineRects.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.maxY, pair.1.minY + 0.5, "body lines must not overlap")
        }
    }

    func testBodyLineCountClampedToRequested() {
        let layout = QuickLookThumbnailLayout.compute(canvasSize: canvas, requestedBodyLines: 3)
        XCTAssertLessThanOrEqual(layout.bodyLineRects.count, 3)
    }

    func testZeroRequestedLinesProducesNoBodyRects() {
        let layout = QuickLookThumbnailLayout.compute(canvasSize: canvas, requestedBodyLines: 0)
        XCTAssertTrue(layout.bodyLineRects.isEmpty)
    }

    func testExcessiveRequestClampedToWhatFits() {
        let layout = QuickLookThumbnailLayout.compute(canvasSize: canvas, requestedBodyLines: 100)
        XCTAssertLessThan(layout.bodyLineRects.count, 100)
        XCTAssertGreaterThan(layout.bodyLineRects.count, 0)
    }

    func testTinyCanvasDoesNotCrashOrEscape() {
        let tiny = CGSize(width: 16, height: 16)
        let layout = QuickLookThumbnailLayout.compute(canvasSize: tiny, requestedBodyLines: 6)
        assertContained(layout.pageRect, in: CGRect(origin: .zero, size: tiny), "tiny page")
        XCTAssertGreaterThan(layout.titleFontSize, 0)
        XCTAssertGreaterThan(layout.bodyFontSize, 0)
    }

    func testPageCanvasSizeIsPortraitAndFits() {
        let size = QuickLookThumbnailLayout.pageCanvasSize(fitting: CGSize(width: 512, height: 512))
        XCTAssertLessThanOrEqual(size.width, 512)
        XCTAssertLessThanOrEqual(size.height, 512)
        XCTAssertLessThan(size.width, size.height, "a document page is portrait")
        // Aspect near US-Letter (8.5 / 11 ≈ 0.773).
        XCTAssertEqual(size.width / size.height, 8.5 / 11.0, accuracy: 0.02)
    }
}

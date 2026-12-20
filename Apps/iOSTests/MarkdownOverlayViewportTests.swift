import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownOverlayViewportTests: XCTestCase {
    func testClippedDecorationsMatchWholeDocumentDrawingAtTheSameScrollPosition() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 210)
        let quotes = String(repeating: "> First level\n>> Second level\n", count: 12)
        let code = "```swift\n" + String(repeating: "let value = 42\n", count: 16) + "```\n"
        let items = String(
            repeating: "- text `a code span wraps around the edge of the reading column` here\n",
            count: 8
        )
        let table = "| Name | Value |\n| --- | --- |\n" + String(repeating: "| cell | 42 |\n", count: 12)
        let header = "# Reading\n\n[toc]\n\n- [ ] Task\n\n---\n\n> [!NOTE]\n> With inline $a + b$.\n\n"
        controller
            .source = header + items + "\n" + quotes + "\n" + code + "\n## Table\n\n" + table + "\n$$\na + b\n$$\n\n" +
            items
        view.layoutIfNeeded()
        view.layoutManager.ensureLayout(for: view.textContainer)
        let end = view.layoutManager.usedRect(for: view.textContainer).maxY + view.textContainerInset.top
        let size = CGSize(width: 245, height: 105)
        let passes: [(String, (CGRect) -> Void)] = [
            ("inline code", view.drawInlineCodeBackgrounds), ("bullets", view.drawBulletGlyphs),
            ("code panels", view.drawCodeBlockPanels), ("quotes", view.drawBlockquoteBars),
            ("contents", view.drawTableOfContents), ("checkboxes", view.drawCheckboxGlyphs),
            ("rules", view.drawThematicBreaks), ("headings", view.drawHeadingDividers),
            ("block images", view.drawBlockImageGlyphs), ("inline images", view.drawInlineImageGlyphs),
            ("alerts", view.drawAlertBackgrounds)
        ]
        func pixels(in viewport: CGRect, drawing requested: CGRect, pass: (CGRect) -> Void) throws -> Data {
            // UIKit chooses different surface formats when an offscreen drawing
            // operation was skipped. Compare sRGB pixels with a fixed stride.
            let width = Int(size.width), height = Int(size.height)
            var result = Data(count: width * height * 4)
            try result.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(
                    data: bytes.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ))
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                context.translateBy(x: -viewport.minX, y: -viewport.minY)
                UIGraphicsPushContext(context)
                defer { UIGraphicsPopContext() }
                pass(requested)
            }
            return result
        }
        XCTAssertGreaterThan(end, view.bounds.height * 4)
        var painted: Set<String> = []
        for y in stride(from: CGFloat.zero, to: end, by: 81) {
            let viewport = CGRect(origin: CGPoint(x: 5, y: y), size: size)
            for (name, pass) in passes {
                let actual = try pixels(in: viewport, drawing: viewport, pass: pass)
                let expected = try pixels(in: viewport, drawing: .infinite, pass: pass)
                if expected.contains(where: { $0 != 0 }) { painted.insert(name) }
                XCTAssertEqual(actual, expected, "\(name) at scroll offset \(y)")
            }
        }
        XCTAssertEqual(painted, Set(passes.map { $0.0 }), "Each decoration must appear in at least one reference crop")
    }
}

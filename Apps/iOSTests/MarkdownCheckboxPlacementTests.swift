import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownCheckboxPlacementTests: XCTestCase {
    func testCheckboxIsCenteredOnItsTextWithEveryLineSpacing() throws {
        for (fontName, lineHeight) in [(nil as String?, 1.0), (nil, 1.25), (nil, 1.7), ("Georgia", 1.5)] {
            let context = "\(fontName ?? "system font"), \(lineHeight)"
            let controller = MarkdownEditorController()
            let view = controller.textView
            view.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
            controller.updateRenderSettings(EditorRenderSettings(
                bodyFontSize: 17, lineHeightMultiple: lineHeight, bodyFontName: fontName
            ))
            controller.source = "- [ ] Photographs\n"
            view.layoutIfNeeded()
            view.layoutManager.ensureLayout(for: view.textContainer)

            let title = (controller.source as NSString).range(of: "Photographs").location
            let font = try XCTUnwrap(view.textStorage.attribute(.font, at: title, effectiveRange: nil) as? UIFont)
            let glyph = view.layoutManager.glyphIndexForCharacter(at: title)
            let baseline = view.textContainerInset.top
                + view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                + view.layoutManager.location(forGlyphAt: glyph).y
            let rows = try inkedRows(of: view)
            let center = CGFloat(try XCTUnwrap(rows.first) + XCTUnwrap(rows.last) + 1) / 4
            XCTAssertLessThan(center, baseline - font.xHeight / 2 + 1, context)
            XCTAssertGreaterThan(center, baseline - font.capHeight / 2 - 1, context)
        }
    }

    /// The rows that the checkboxes paint, two for each point.
    private func inkedRows(of view: MarkdownTextView) throws -> [Int] {
        let width = Int(view.bounds.width) * 2, height = Int(view.bounds.height) * 2
        var alpha = [UInt8](repeating: 0, count: width * height)
        try alpha.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ))
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 2, y: -2)
            UIGraphicsPushContext(context)
            defer { UIGraphicsPopContext() }
            view.drawCheckboxGlyphs(in: view.bounds)
        }
        return (0..<height).filter { row in alpha[(row * width)..<((row + 1) * width)].contains { $0 > 64 } }
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTaskListGeometryTests: XCTestCase {
    func testCheckboxesAlignWithTaskTextAcrossFontsAndLineSpacing() throws {
        let source = "- [x] Charge the camera\n- [ ] Pack the hand lens\n- [ ] Print the tide chart"
        for (theme, fontName, lineHeight) in [(EditorTheme.daylight, nil as String?, 1.18), (.midnight, "Georgia", 1.55)] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.renderSettings = EditorRenderSettings(bodyFontSize: 18, lineHeightMultiple: lineHeight,
                                                                 bodyFontName: fontName, palette: ThemePalette(theme: theme))
            host.container.updateText(source)
            host.container.layoutSubtreeIfNeeded()
            let storage = try XCTUnwrap(view.textStorage)
            let layoutManager = try XCTUnwrap(view.layoutManager)
            layoutManager.ensureLayout(for: try XCTUnwrap(view.textContainer))

            var placed: [NSRect] = []
            for (marker, title) in [("[x]", "Charge"), ("[ ]", "Pack")] {
                let markerIndex = (source as NSString).range(of: marker).location
                let markerRange = NSRange(location: markerIndex, length: 1)
                let glyph = try XCTUnwrap(storage.attribute(.hiMarkdownCheckboxGlyph, at: markerIndex, effectiveRange: nil) as? MarkdownCheckboxGlyph)
                let placement = try XCTUnwrap(view.checkboxPlacement(glyph, markerRange: markerRange))
                let titleIndex = (source as NSString).range(of: title).location
                let titleGlyph = layoutManager.glyphIndexForCharacter(at: titleIndex)
                let fragment = layoutManager.lineFragmentRect(forGlyphAt: titleGlyph, effectiveRange: nil)
                let baseline = view.textContainerOrigin.y + fragment.minY + layoutManager.location(forGlyphAt: titleGlyph).y
                let font = try XCTUnwrap(storage.attribute(.font, at: titleIndex, effectiveRange: nil) as? NSFont)
                let lowercaseCenter = baseline - font.xHeight / 2
                let capitalCenter = baseline - font.capHeight / 2
                XCTAssertEqual(placement.rect.midY, (lowercaseCenter + capitalCenter) / 2, accuracy: 0.25)
                let strike = storage.attribute(.strikethroughStyle, at: titleIndex, effectiveRange: nil) as? Int ?? 0
                XCTAssertEqual(strike, glyph.isChecked ? NSUnderlineStyle.single.rawValue : 0)
                placed.append(placement.rect)
            }
            let capture = NSRect(x: 20, y: 8, width: view.bounds.width - 40,
                                 height: min(view.bounds.height - 8, (placed.last?.maxY ?? 0) + 55))
            try captureAffordance(view, rect: capture, name: "task-list-\(theme.name.lowercased())")
        }
    }

    func testCheckboxMouseClickUsesPaintedPositionInsideAQuote() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "> - [ ] Pack the hand lens"
        host.container.updateText(source)
        host.container.layoutSubtreeIfNeeded()
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))

        let index = (source as NSString).range(of: "[ ]").location
        let range = NSRange(location: index, length: 1)
        let glyph = try XCTUnwrap(view.textStorage?.attribute(.hiMarkdownCheckboxGlyph, at: index, effectiveRange: nil) as? MarkdownCheckboxGlyph)
        let target = try XCTUnwrap(view.checkboxTarget(glyph, markerRange: range))
        let point = NSPoint(x: target.maxX - 0.5, y: target.midY)
        XCTAssertEqual(view.checkboxLocation(at: point), index)
        XCTAssertNil(view.checkboxLocation(at: NSPoint(x: target.maxX + 1, y: target.midY)))
        let selection = view.selectedRange()
        XCTAssertTrue(view.handleTaskCheckboxClick(at: point))
        XCTAssertEqual(view.string, "> - [x] Pack the hand lens")
        XCTAssertEqual(view.selectedRange(), selection)
    }
}

@MainActor
func captureAffordance(_ view: NSView, rect: NSRect, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_AFFORDANCES"] else { return }
    let rect = view.bounds.intersection(rect).integral
    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
    view.cacheDisplay(in: rect, to: bitmap)
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
}

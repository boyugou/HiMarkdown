import XCTest
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownActiveLineHighlightRenderingTests: XCTestCase {
    private let renderer = MarkdownAttributeRenderer()
    private let source = "line 1\nline 2\nline 3"

    func testHighlightShadesParagraphContainingCaret() {
        let nsSource = source as NSString
        let line2Location = nsSource.range(of: "line 2").location
        let caret = NSRange(location: line2Location, length: 0)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [caret],
            activeLineHighlight: true
        )

        let line1Bg = rendered.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? NSColor
        let line2Bg = rendered.attribute(.backgroundColor, at: line2Location, effectiveRange: nil) as? NSColor
        let line3Location = nsSource.range(of: "line 3").location
        let line3Bg = rendered.attribute(.backgroundColor, at: line3Location, effectiveRange: nil) as? NSColor

        XCTAssertNotNil(line2Bg)
        XCTAssertNil(line1Bg)
        XCTAssertNil(line3Bg)
    }

    func testHighlightUsesSubtleThemeTintInsteadOfSystemSelectionColor() {
        let nsSource = source as NSString
        let line2Location = nsSource.range(of: "line 2").location
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        let renderer = MarkdownAttributeRenderer(settings: settings)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: line2Location, length: 0)],
            activeLineHighlight: true
        )

        let line2Bg = rendered.attribute(.backgroundColor, at: line2Location, effectiveRange: nil) as? NSColor
        XCTAssertEqual(line2Bg, settings.palette.color(.text).withAlphaComponent(0.07))
        XCTAssertNotEqual(line2Bg, NSColor.unemphasizedSelectedTextBackgroundColor.withAlphaComponent(0.4))
    }

    func testHighlightDisabledLeavesNoBackground() {
        let nsSource = source as NSString
        let line2Location = nsSource.range(of: "line 2").location
        let caret = NSRange(location: line2Location, length: 0)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [caret],
            activeLineHighlight: false
        )

        let line2Bg = rendered.attribute(.backgroundColor, at: line2Location, effectiveRange: nil) as? NSColor
        XCTAssertNil(line2Bg)
    }

    func testMultiLineSelectionSkipsHighlight() {
        let nsSource = source as NSString
        let line1Location = nsSource.range(of: "line 1").location
        let line2End = nsSource.range(of: "line 2").location + ("line 2" as NSString).length
        let selection = NSRange(location: line1Location, length: line2End - line1Location)

        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [selection],
            activeLineHighlight: true
        )

        let line1Bg = rendered.attribute(.backgroundColor, at: line1Location, effectiveRange: nil) as? NSColor
        let line2Bg = rendered.attribute(
            .backgroundColor,
            at: nsSource.range(of: "line 2").location,
            effectiveRange: nil
        ) as? NSColor

        XCTAssertNil(line1Bg)
        XCTAssertNil(line2Bg)
    }

    func testEmptyActiveRangesAppliesNoHighlight() {
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [],
            activeLineHighlight: true
        )

        let bg = rendered.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertNil(bg)
    }

    func testHighlightSkipsFencedCodeBlockLines() {
        let source = "```swift\nlet value = 1\n```"
        let nsSource = source as NSString
        let codeLocation = nsSource.range(of: "let value").location
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: codeLocation, length: 0)],
            activeLineHighlight: true
        )

        XCTAssertNil(rendered.attribute(.backgroundColor, at: codeLocation, effectiveRange: nil))
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: codeLocation, effectiveRange: nil))
    }
}

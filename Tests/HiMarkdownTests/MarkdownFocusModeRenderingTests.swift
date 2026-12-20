import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownFocusModeRenderingTests: XCTestCase {
    private let renderer = MarkdownAttributeRenderer()

    func testFocusModeDimsNonActiveParagraph() {
        let source = "Para 1\n\nPara 2"
        let activeRange = NSRange(location: 0, length: 6) // "Para 1"
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [activeRange],
            focusMode: true
        )

        let activeColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let nsSource = source as NSString
        let para2Location = nsSource.range(of: "Para 2").location
        let dimmedColor = rendered.attribute(.foregroundColor, at: para2Location, effectiveRange: nil) as? NSColor

        XCTAssertEqual(activeColor, NSColor.labelColor)
        XCTAssertEqual(dimmedColor, ThemePalette(theme: .system).color(.secondaryText).withAlphaComponent(0.68))
    }

    func testFocusModeDimmingUsesCurrentThemePalette() {
        let source = "Para 1\n\nPara 2"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 6)],
            focusMode: true
        )

        let para2Location = (source as NSString).range(of: "Para 2").location
        let dimmedColor = rendered.attribute(.foregroundColor, at: para2Location, effectiveRange: nil) as? NSColor

        XCTAssertEqual(dimmedColor, palette.color(.secondaryText).withAlphaComponent(0.68))
    }

    func testFocusModeOffLeavesParagraphsAtNormalColor() {
        let source = "Para 1\n\nPara 2"
        let activeRange = NSRange(location: 0, length: 6)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [activeRange],
            focusMode: false
        )

        let nsSource = source as NSString
        let para2Location = nsSource.range(of: "Para 2").location
        let color1 = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let color2 = rendered.attribute(.foregroundColor, at: para2Location, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color1, NSColor.labelColor)
        XCTAssertEqual(color2, NSColor.labelColor)
    }

    func testFocusModeWithEmptyActiveRangesAppliesNoDimming() {
        let source = "Para 1\n\nPara 2"
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [],
            focusMode: true
        )

        let nsSource = source as NSString
        let para2Location = nsSource.range(of: "Para 2").location
        let color1 = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let color2 = rendered.attribute(.foregroundColor, at: para2Location, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color1, NSColor.labelColor)
        XCTAssertEqual(color2, NSColor.labelColor)
    }

    func testRestrictedFocusModeDimmingOnlyTouchesRestrictedParagraphs() {
        let source = "Active paragraph\n\nDim this paragraph\n\nUntouched paragraph"
        let document = renderer.parse(source)
        let nsSource = source as NSString
        let activeRange = nsSource.range(of: "Active paragraph")
        let restrictedRange = nsSource.paragraphRange(for: nsSource.range(of: "Dim this paragraph"))
        let untouchedLocation = nsSource.range(of: "Untouched paragraph").location

        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [activeRange],
            focusMode: true,
            restrictedTo: restrictedRange,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks),
            sourceOrderedSpans: MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
        )

        let dimmedColor = rendered.attribute(
            .foregroundColor,
            at: restrictedRange.location,
            effectiveRange: nil
        ) as? NSColor
        let untouchedColor = rendered.attribute(
            .foregroundColor,
            at: untouchedLocation,
            effectiveRange: nil
        ) as? NSColor

        XCTAssertEqual(dimmedColor, ThemePalette(theme: .system).color(.secondaryText).withAlphaComponent(0.68))
        XCTAssertNil(
            untouchedColor,
            "partial focus-mode renders should not scan or write attributes outside the restricted range"
        )
    }

    func testFocusModeDimmingReceivesPartialRenderRestriction() throws {
        let rendererSource = try String(
            contentsOfFile: "Sources/MarkdownRender/MarkdownAttributeRenderer.swift",
            encoding: .utf8
        )
        let focusSource = try String(
            contentsOfFile: "Sources/MarkdownRender/MarkdownAttributeRenderer+FocusMode.swift",
            encoding: .utf8
        )

        XCTAssertTrue(rendererSource.contains("restrictedTo: restrictedTo"))
        XCTAssertTrue(focusSource.contains("restrictedTo: NSRange? = nil"))
        XCTAssertTrue(focusSource.contains("let scanRange = restrictedTo.map"))
        XCTAssertTrue(focusSource.contains("while location < NSMaxRange(scanRange)"))
    }
}

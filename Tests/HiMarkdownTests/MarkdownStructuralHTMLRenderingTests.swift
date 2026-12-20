import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Known structural raw-HTML blocks render richly in the editor: `<figure>` /
/// `<figcaption>` style their caption while concealing the tags, `<details>` /
/// `<summary>` keep their disclosure styling, and arbitrary raw HTML (`<div>`)
/// still shows as dim source. Blank lines adjacent to a raw HTML block collapse
/// like blanks between two visible blocks, so raw HTML leaves no full-height
/// empty gaps. Source fidelity holds throughout — only attributes are added.
final class MarkdownStructuralHTMLRenderingTests: XCTestCase {
    /// The example document the feature targets: a `<details>` disclosure, then a
    /// `<figure>` with a caption, each emitted verbatim on export.
    private static let example = """
    A collapsible section passes through verbatim to HTML export:

    <details>
    <summary>**Click to expand implementation notes**</summary>

    Inside the details block you can write more prose. On HTML export this becomes a native disclosure widget.

    </details>

    <figure>
      <figcaption>A figure with a caption, emitted verbatim on export.</figcaption>
    </figure>

    """

    private func render(_ source: String) -> NSAttributedString {
        MarkdownAttributeRenderer().render(source, width: 800)
    }

    /// A character is concealed when drawn clear or at a near-zero font size.
    private func isConcealed(_ rendered: NSAttributedString, at location: Int) -> Bool {
        let color = rendered.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
        let font = rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont
        let clearColor = (color?.alphaComponent ?? 1) == 0
        let tinyFont = (font?.pointSize ?? 99) < 1
        return clearColor || tinyFont
    }

    /// A line is collapsed when its paragraph style pins `maximumLineHeight` to a
    /// positive-but-tiny cap (the structural-line / blank-separator collapse). A
    /// visible line either leaves `maximumLineHeight` unbounded (`0`) or sets a
    /// full body cap, so a strictly-positive cap under 1 uniquely marks a collapse.
    private func isCollapsedLine(_ rendered: NSAttributedString, at location: Int) throws -> Bool {
        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        return para.maximumLineHeight > 0 && para.maximumLineHeight < 1
    }

    // MARK: figure / figcaption

    func testFigureAndFigcaptionTagsAreConcealed() {
        let source = "<figure>\n  <figcaption>A caption.</figcaption>\n</figure>\n"
        let rendered = render(source)
        let ns = source as NSString

        XCTAssertTrue(
            isConcealed(rendered, at: ns.range(of: "<figure>").location),
            "the `<figure>` opener should conceal"
        )
        XCTAssertTrue(
            isConcealed(rendered, at: ns.range(of: "<figcaption>").location),
            "the `<figcaption>` open tag should conceal"
        )
        XCTAssertTrue(
            isConcealed(rendered, at: ns.range(of: "</figcaption>").location),
            "the `</figcaption>` close tag should conceal"
        )
        XCTAssertTrue(
            isConcealed(rendered, at: ns.range(of: "</figure>").location),
            "the `</figure>` closer should conceal"
        )
    }

    func testFigcaptionInnerTextRendersAsCaption() throws {
        let source = "<figure>\n  <figcaption>A caption.</figcaption>\n</figure>\n"
        let rendered = render(source)
        let captionLocation = (source as NSString).range(of: "A caption.").location

        let font = try XCTUnwrap(rendered.attribute(.font, at: captionLocation, effectiveRange: nil) as? NSFont)
        XCTAssertGreaterThan(font.pointSize, 1, "the caption text stays readable, not concealed")
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.italic), "the caption renders italic")

        let color = try XCTUnwrap(rendered.attribute(
            .foregroundColor,
            at: captionLocation,
            effectiveRange: nil
        ) as? NSColor)
        let secondary = MarkdownAttributeRenderer().settings.palette.color(.secondaryText)
        XCTAssertEqual(color, secondary, "the caption uses the secondary text color")

        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: captionLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertEqual(para.alignment, .center, "the caption is centered")

        // TextKit reads a line's alignment from its FIRST character, so the centered
        // paragraph style must span the whole line (leading indent + concealed open
        // tag), not just the inner text, or the line renders left-aligned.
        let lineStart = (source as NSString).range(of: "  <figcaption>").location
        let linePara = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: lineStart,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertEqual(linePara.alignment, .center, "the caption line centers from its first character")
    }

    func testFigureStructuralLinesCollapseButCaptionKeepsHeight() throws {
        let source = "<figure>\n  <figcaption>A caption.</figcaption>\n</figure>\n"
        let rendered = render(source)
        let ns = source as NSString

        XCTAssertTrue(
            try isCollapsedLine(rendered, at: ns.range(of: "<figure>").location),
            "the `<figure>` opener line collapses"
        )
        XCTAssertTrue(
            try isCollapsedLine(rendered, at: ns.range(of: "</figure>").location),
            "the `</figure>` closer line collapses"
        )
        XCTAssertFalse(
            try isCollapsedLine(rendered, at: ns.range(of: "A caption.").location),
            "the caption line keeps height"
        )
    }

    func testFigcaptionMarkdownNotReparsed() throws {
        // `**bold**` inside a figcaption stays literal — no inline reparse, matching
        // the summary behavior. The asterisks render in the caption font, not concealed.
        let source = "<figure>\n  <figcaption>**bold** caption</figcaption>\n</figure>\n"
        let rendered = render(source)
        let asterisk = (source as NSString).range(of: "**bold**").location

        XCTAssertFalse(isConcealed(rendered, at: asterisk), "figcaption `**` stays literal, not concealed")
        let font = try XCTUnwrap(rendered.attribute(.font, at: asterisk, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.italic), "the literal `**` carries the caption font")
    }

    // MARK: arbitrary HTML stays as source

    func testUnknownDivBlockRendersAsSource() throws {
        let source = "<div class=\"box\">\nSome content here.\n</div>\n"
        let rendered = render(source)
        let ns = source as NSString
        let divLocation = ns.range(of: "<div").location

        // Not concealed, not collapsed: shown as dim monospace source.
        XCTAssertFalse(isConcealed(rendered, at: divLocation), "an unknown `<div>` block stays visible as source")
        XCTAssertFalse(try isCollapsedLine(rendered, at: divLocation), "the `<div>` line keeps full height")
        let color = try XCTUnwrap(rendered.attribute(
            .foregroundColor,
            at: divLocation,
            effectiveRange: nil
        ) as? NSColor)
        XCTAssertEqual(
            color,
            MarkdownAttributeRenderer().metadataBlockTextColor,
            "the `<div>` uses the dim metadata source color"
        )
    }

    // MARK: blank-gap collapse

    func testBlankLinesAroundRawHTMLCollapse() throws {
        let source = Self.example
        let rendered = render(source)
        let ns = source as NSString

        // Every inter-block blank that borders a raw HTML block must collapse to a
        // near-zero line height instead of standing as a full empty line.
        func firstBlankLocation(before marker: String) -> Int {
            let markerLoc = ns.range(of: marker).location
            // Walk back to the blank line that immediately precedes the marker line.
            var loc = markerLoc
            while loc > 0, ns.character(at: loc - 1) != 0x0A { loc -= 1 } // start of marker line
            return loc - 1 // the newline of the preceding (blank) line
        }

        // Blank before `<details>` (separates it from the lead paragraph).
        let beforeDetails = firstBlankLocation(before: "<details>")
        XCTAssertTrue(try isCollapsedLine(rendered, at: beforeDetails), "blank before `<details>` collapses")

        // Blank before `<figure>` (separates it from the `</details>` block).
        let beforeFigure = firstBlankLocation(before: "<figure>")
        XCTAssertTrue(try isCollapsedLine(rendered, at: beforeFigure), "blank before `<figure>` collapses")

        // Blank before the trailing `</details>` (separates it from the body prose).
        let beforeCloser = firstBlankLocation(before: "</details>")
        XCTAssertTrue(try isCollapsedLine(rendered, at: beforeCloser), "blank before `</details>` collapses")
    }

    func testExampleStillRendersDetailsRichly() throws {
        let source = Self.example
        let rendered = render(source)
        let ns = source as NSString

        // The details disclosure keeps its rich rendering in the combined example.
        XCTAssertTrue(isConcealed(rendered, at: ns.range(of: "<details>").location), "`<details>` conceals")
        let summary = ns.range(of: "**Click to expand implementation notes**").location
        let font = try XCTUnwrap(rendered.attribute(.font, at: summary, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold), "the summary renders bold")
    }

    // MARK: source fidelity

    func testSourceStringIsUnchanged() {
        let rendered = render(Self.example)
        XCTAssertEqual(rendered.string, Self.example, "rendering must not alter the source bytes")
    }
}

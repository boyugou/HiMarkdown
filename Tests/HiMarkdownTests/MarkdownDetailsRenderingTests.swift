import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `<details>`/`<summary>` disclosure blocks render as a titled section: the
/// HTML tags conceal, the summary text becomes a bold header, and the standalone
/// `</details>` collapses out of view. Source fidelity is preserved — only
/// attributes are added; the rendered string equals the source bytes.
final class MarkdownDetailsRenderingTests: XCTestCase {
    private func render(_ source: String) -> NSAttributedString {
        MarkdownAttributeRenderer().render(source, width: 800)
    }

    /// A character is concealed when it is either drawn in a clear color or at a
    /// near-zero font size (both markers the renderer uses to hide source markup).
    private func isConcealed(_ rendered: NSAttributedString, at location: Int) -> Bool {
        let color = rendered.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
        let font = rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont
        let clearColor = (color?.alphaComponent ?? 1) == 0
        let tinyFont = (font?.pointSize ?? 99) < 1
        return clearColor || tinyFont
    }

    func testSummaryTextRendersBold() throws {
        let source = "<details>\n<summary>Click me</summary>\n\nHidden body paragraph.\n\n</details>\n"
        let rendered = render(source)
        let summaryLocation = (source as NSString).range(of: "Click me").location

        let font = try XCTUnwrap(
            rendered.attribute(.font, at: summaryLocation, effectiveRange: nil) as? NSFont
        )
        XCTAssertTrue(
            font.fontDescriptor.symbolicTraits.contains(.bold),
            "the summary header text should be bold"
        )
        XCTAssertGreaterThan(font.pointSize, 1, "the summary text stays readable, not concealed")
    }

    func testTextInTheLineOfATagStaysVisible() {
        for source in [
            "<details><summary>Title</summary>\n\nBody.\n\n</details>\n",
            "<details open><summary>Title</summary>Body.</details>\n",
            "<details>\n<summary>Title</summary>\nBody.</details>\n",
            "</details> Title Body."
        ] {
            let rendered = render(source)
            let text = source as NSString
            for word in ["Title", "Body."] {
                let location = text.range(of: word).location
                XCTAssertFalse(isConcealed(rendered, at: location), "\(word) in \(source)")
                let style = rendered.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
                XCTAssertFalse((1e-6..<1).contains(style?.maximumLineHeight ?? 0), "\(word) in \(source)")
            }
            for tag in ["<details", "<summary>", "</summary>", "</details>"] {
                let location = text.range(of: tag).location
                if location != NSNotFound { XCTAssertTrue(isConcealed(rendered, at: location), "\(tag) in \(source)") }
            }
        }
    }

    func testDetailsAndSummaryTagsAreConcealed() {
        let source = "<details>\n<summary>Click me</summary>\n\nHidden body paragraph.\n\n</details>\n"
        let rendered = render(source)
        let ns = source as NSString

        let detailsOpen = ns.range(of: "<details>").location
        XCTAssertTrue(isConcealed(rendered, at: detailsOpen), "the `<details>` opener tag should conceal")

        let summaryOpen = ns.range(of: "<summary>").location
        XCTAssertTrue(isConcealed(rendered, at: summaryOpen), "the `<summary>` open tag should conceal")

        let summaryClose = ns.range(of: "</summary>").location
        XCTAssertTrue(isConcealed(rendered, at: summaryClose), "the `</summary>` close tag should conceal")

        let detailsClose = ns.range(of: "</details>").location
        XCTAssertTrue(isConcealed(rendered, at: detailsClose), "the standalone `</details>` should conceal")
    }

    func testDetailsWithOpenAttributeConceals() {
        let source = "<details open>\n<summary>Title</summary>\n\nBody.\n\n</details>\n"
        let rendered = render(source)
        let detailsOpen = (source as NSString).range(of: "<details open>").location
        XCTAssertTrue(isConcealed(rendered, at: detailsOpen), "a `<details open>` opener should conceal too")
    }

    func testDetailsWithoutSummaryStillConcealsOpener() {
        // The opener block runs to the next blank line; with no `<summary>` it is
        // a bare `<details>` line that must still conceal.
        let source = "<details>\n\nBody without summary.\n\n</details>\n"
        let rendered = render(source)
        let detailsOpen = (source as NSString).range(of: "<details>").location
        XCTAssertTrue(isConcealed(rendered, at: detailsOpen), "a summary-less `<details>` opener should conceal")
    }

    func testStructuralTagLinesCollapseButSummaryKeepsHeight() throws {
        let source = "<details>\n<summary>Click me</summary>\n\nHidden body paragraph.\n\n</details>\n"
        let rendered = render(source)
        let ns = source as NSString

        // Both `<details>` and `</details>` lines must collapse to near-zero height
        // (not merely conceal their glyphs) so they leave no blank gap — the bug
        // was the opener concealing its text but keeping full body line height.
        func lineHeight(at location: Int) throws -> CGFloat {
            let para = try XCTUnwrap(rendered.attribute(
                .paragraphStyle,
                at: location,
                effectiveRange: nil
            ) as? NSParagraphStyle)
            return para.maximumLineHeight
        }
        XCTAssertLessThan(
            try lineHeight(at: ns.range(of: "<details>").location),
            1,
            "the `<details>` opener line should collapse"
        )
        XCTAssertLessThan(
            try lineHeight(at: ns.range(of: "</details>").location),
            1,
            "the `</details>` closer line should collapse"
        )

        // The summary line keeps a normal line height so its bold title is visible.
        XCTAssertGreaterThan(
            try lineHeight(at: ns.range(of: "Click me").location),
            10,
            "the summary header line keeps full height"
        )
    }

    /// Markdown inside the raw HTML block is not reparsed: `**bold**` in a summary
    /// stays literal (the `**` visible, in the summary header font) rather than
    /// concealing the delimiters and italicizing the word. The header bold comes
    /// from the summary font alone.
    func testSummaryMarkdownNotReparsed() throws {
        let source = "<details>\n<summary>**Click to expand**</summary>\n\nBody.\n\n</details>\n"
        let rendered = render(source)
        let asterisk = (source as NSString).range(of: "**Click").location

        XCTAssertFalse(isConcealed(rendered, at: asterisk), "summary `**` stays literal, not concealed")
        let font = try XCTUnwrap(rendered.attribute(.font, at: asterisk, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(
            font.fontDescriptor.symbolicTraits.contains(.bold),
            "the literal `**` carries the bold summary font"
        )
    }

    /// Compact form — no blank line before `</details>`, so the whole disclosure
    /// is ONE html block and the closer is its last line (a common compact
    /// authoring style). The closer must still conceal AND collapse rather
    /// than leak as a literal `</details>` line.
    func testCompactDetailsClosesWithoutLeakingTrailingTag() throws {
        let source = "<details>\n<summary>Click me</summary>\nHidden body.\n</details>\n"
        let rendered = render(source)
        let ns = source as NSString

        let closeLocation = ns.range(of: "</details>").location
        XCTAssertTrue(
            isConcealed(rendered, at: closeLocation),
            "the compact `</details>` should conceal, not leak as literal text"
        )
        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: closeLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertLessThan(para.maximumLineHeight, 1, "the compact `</details>` line should collapse to no gap")

        // The summary still renders as a visible bold title.
        let font = try XCTUnwrap(rendered.attribute(
            .font,
            at: ns.range(of: "Click me").location,
            effectiveRange: nil
        ) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold), "the compact-form summary still bolds")
    }

    func testSourceStringIsUnchanged() {
        let source = "<details>\n<summary>Click me</summary>\n\nHidden body paragraph.\n\n</details>\n"
        let rendered = render(source)
        XCTAssertEqual(rendered.string, source, "rendering must not alter the source bytes")
    }
}

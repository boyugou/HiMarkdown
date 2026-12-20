import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Integration coverage for the Mermaid-rendering wiring: the renderer's
/// fenced-code arm should install a `.hiMarkdownBlockImageGlyph` over a concealed
/// ` ```mermaid ` block once an image is available, collapse the literal source
/// so it adds no layout height, and preserve source fidelity.
///
/// The async WKWebView render to NSImage requires a window server and is
/// verified by hand; here a stub provider supplies a ready image so the
/// synchronous painting logic — the link the renderer-tests didn't exercise —
/// is asserted headlessly.
@MainActor
final class MermaidAttachmentRenderingTests: XCTestCase {
    /// The concealed Mermaid diagram is a manually-drawn block-image glyph
    /// (`.hiMarkdownBlockImageGlyph`), not an `NSTextAttachment` — TextKit 2
    /// strips attachments off non-U+FFFC characters.
    private func attachments(in attributed: NSAttributedString) -> [MarkdownBlockImageGlyph] {
        var found: [MarkdownBlockImageGlyph] = []
        attributed.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: attributed.length
        )) { value, _, _ in
            if let glyph = value as? MarkdownBlockImageGlyph { found.append(glyph) }
        }
        return found
    }

    private func stubImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 120, height: 80))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 120, height: 80).fill()
        image.unlockFocus()
        return image
    }

    private let source = """
    ```mermaid
    graph TD
    A-->B
    ```
    """

    func testConcealedMermaidBlockInstallsAttachmentWhenImageReady() {
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        XCTAssertEqual(attachments(in: rendered).count, 1)
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testRenderedMermaidBlockHasNoCodePanelBackground() {
        // A rendered diagram is presented transparently: no `.hiMarkdownCodeBlock`
        // panel anywhere in its range, so no box, border, or language label draws.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        var panelCount = 0
        rendered.enumerateAttribute(.hiMarkdownCodeBlock, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { panelCount += 1 }
        }
        XCTAssertEqual(panelCount, 0, "a rendered mermaid diagram must carry no code panel background")
    }

    func testMermaidBlockWithoutImageKeepsCodePanelBackground() {
        // Guard: a provider miss leaves the block as ordinary code, which keeps
        // its panel so the editable source still reads as a code block.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in nil }
        )
        var panelCount = 0
        rendered.enumerateAttribute(.hiMarkdownCodeBlock, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { panelCount += 1 }
        }
        XCTAssertGreaterThan(panelCount, 0, "a still-rendering mermaid block stays an editable code panel")
    }

    func testMermaidBlockHasNoAttachmentWithoutImage() {
        // A nil provider result (image still rendering, or render failed) leaves
        // the block as styled code with no attachment.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in nil }
        )
        XCTAssertTrue(attachments(in: rendered).isEmpty)
    }

    private func lineNumberAttributeCount(in attributed: NSAttributedString) -> Int {
        var count = 0
        attributed.enumerateAttribute(.hiMarkdownCodeLineNumbers, in: NSRange(
            location: 0,
            length: attributed.length
        )) { value, _, _ in
            if value != nil { count += 1 }
        }
        return count
    }

    private func rendererWithLineNumbers() -> MarkdownAttributeRenderer {
        MarkdownAttributeRenderer(settings: EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            showsCodeBlockLineNumbers: true
        ))
    }

    func testMermaidBlockEmitsNoLineNumbersEvenWhenEnabled() {
        // A mermaid block is a diagram carrier, not readable source, so the
        // code line-number gutter must never be emitted over it — otherwise
        // the digits draw beside the rendered diagram.
        let renderer = rendererWithLineNumbers()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        XCTAssertEqual(
            lineNumberAttributeCount(in: rendered),
            0,
            "mermaid block must be exempt from the line-number gutter"
        )
    }

    func testOrdinaryCodeBlockStillEmitsLineNumbersWhenEnabled() {
        // Guards the exemption: a non-mermaid fenced block keeps its gutter.
        let swiftSource = """
        ```swift
        let a = 1
        let b = 2
        ```
        """
        let renderer = rendererWithLineNumbers()
        let document = renderer.parse(swiftSource)
        let rendered = renderer.render(document: document, width: 800, activeRanges: [])
        XCTAssertGreaterThan(lineNumberAttributeCount(in: rendered), 0, "ordinary code block keeps its gutter")
    }

    func testConcealedMermaidCarrierHasParagraphSpacingBefore() {
        // The collapsed source lines following the carrier carry no height, so
        // the carrier's first character needs paragraphSpacingBefore to keep
        // the diagram from crowding the text line above it.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        var spacingBefore: CGFloat = 0
        rendered.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, range, _ in
            guard value is MarkdownBlockImageGlyph,
                  let style = rendered
                      .attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            else { return }
            spacingBefore = style.paragraphSpacingBefore
        }
        XCTAssertGreaterThan(spacingBefore, 0, "mermaid carrier needs spacing above the diagram")
    }

    func testMermaidBlockShowsSourceWhenCaretInside() {
        // Mermaid is editable in place: with the caret inside the block (an active
        // range covering it), the diagram is replaced by the editable source, so
        // no attachment is installed. The diagram re-renders once the caret leaves.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [full],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        XCTAssertEqual(
            attachments(in: rendered).count,
            0,
            "the inline diagram attachment is removed with the caret inside"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testActiveMermaidShowsDiagramPreviewBelowSource() {
        // Editing a Mermaid block shows the editable source AND a live diagram
        // preview below it (the edit-above / preview-below experience), installed
        // as a math-preview glyph on the closing fence.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [full],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        var hasPreview = false
        rendered.enumerateAttribute(.hiMarkdownMathPreview, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, stop in
            if value != nil { hasPreview = true; stop.pointee = true }
        }
        XCTAssertTrue(hasPreview, "an active Mermaid block shows the diagram as a preview below its source")
    }

    func testMermaidBlockSourceIsNotFrozenSoItCanBeOpened() {
        // The diagram source is NOT frozen, so a caret entering the block activates
        // it and the renderer shows the editable source — rather than snapping the
        // caret out as a frozen block would. This is what makes the diagram
        // editable in place by clicking into it.
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let rendered = renderer.render(
            document: document,
            width: 800,
            activeRanges: [],
            mermaidImageProvider: { _ in self.stubImage() }
        )
        let contentLocation = (source as NSString).range(of: "graph TD").location
        let frozen = rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: contentLocation, effectiveRange: nil) as? Bool
        XCTAssertNil(frozen, "mermaid source is editable, not frozen")
    }
}

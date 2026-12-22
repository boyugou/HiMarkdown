import AppKit
import MarkdownRender
import XCTest
@testable import HiMarkdown

/// The styled font covers Latin text. Everything else is drawn in another font, chosen when
/// the text storage fixes its attributes. Text left with a font that lacks it has no glyphs:
/// it is still in the file, but nothing shows on screen.
@MainActor
final class MarkdownFontSubstitutionTests: XCTestCase {
    private static let samples = [
        "\u{4E2D}\u{6587}\u{6BB5}\u{843D}", "\u{65E5}\u{672C}\u{8A9E}\u{3067}\u{3059}",
        "\u{D55C}\u{AD6D}\u{C5B4}", "\u{1F600}\u{1F44D}", "\u{E20}\u{E32}\u{E29}\u{E32}",
        "\u{939}\u{93F}\u{928}\u{94D}\u{926}\u{940}", "\u{627}\u{644}\u{639}\u{631}\u{628}"
    ]

    func testTextStaysVisibleWhenTheWholeDocumentIsStyledAgain() throws {
        for sample in Self.samples {
            let source = "One \(sample) two\n\n**\(sample)** and `code`.\n\n- \(sample)\n\nLast line\n"
            let container = MarkdownTextViewContainer()
            container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
            container.updateText(source)
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "opening")

            container.textView.setSelectedRange(NSRange(location: (source as NSString).length - 3, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "moving the caret")

            container.lastRenderedSnapshot = nil
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "a change of appearance")

            container.renderSettings = EditorRenderSettings(bodyFontSize: 21, lineHeightMultiple: 1.18)
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "a change of text size")

            container.focusMode = true
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "turning on Focus Mode")

            container.sourceCodeMode = true
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "showing the source")

            container.sourceCodeMode = false
            container.applyMarkdownRendering(preservingSelection: true)
            try assertVisible(sample, in: container, after: "leaving the source")
            XCTAssertEqual(container.textView.string, source)
        }
    }

    /// Every copy of `sample` takes about as much room as the same text drawn on its own.
    private func assertVisible(
        _ sample: String,
        in container: MarkdownTextViewContainer,
        after change: String
    ) throws {
        let textView = container.textView
        let manager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        manager.ensureLayout(for: textContainer)
        let text = textView.string as NSString
        var search = NSRange(location: 0, length: text.length)
        var copies = 0
        while true {
            let range = text.range(of: sample, options: .literal, range: search)
            guard range.location != NSNotFound else { break }
            copies += 1
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let width = manager.boundingRect(forGlyphRange: glyphs, in: textContainer).width
            let alone = NSAttributedString(string: sample, attributes: [.font: NSFont.systemFont(ofSize: 13)]).size()
                .width
            XCTAssertGreaterThan(width, alone * 0.8, "\(sample), copy \(copies), after \(change)")
            search = NSRange(location: NSMaxRange(range), length: text.length - NSMaxRange(range))
        }
        XCTAssertEqual(copies, 3)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownFullRenderFidelityTests: XCTestCase {
    func testFullRestyleDoesNotReportACharacterEdit() throws {
        let container = MarkdownTextViewContainer()
        let source = "# Heading\n\nText with **bold** and 中文.\n"
        container.updateText(source)
        let storage = try XCTUnwrap(container.textView.textStorage)
        let staleKey = NSAttributedString.Key("StalePresentation")
        storage.addAttribute(staleKey, value: true, range: NSRange(location: 0, length: storage.length))
        let version = container.textVersion

        // A source-mode switch changes presentation across the entire document.
        container.sourceCodeMode = true

        XCTAssertEqual(
            container.textVersion,
            version,
            "Restyling must not invalidate the source parse or remap pending edits"
        )
        XCTAssertEqual(storage.string, source)
        XCTAssertNil(storage.attribute(staleKey, at: 0, effectiveRange: nil))
    }

    func testFullRenderCanInstallDifferentSourceOfTheSameLength() throws {
        let container = MarkdownTextViewContainer()
        container.updateText("# Before\n")
        let version = container.textVersion
        let source = "# After!\n"
        let snapshot = snapshot(for: source, in: container)
        let rendered = container.renderer.render(source, width: snapshot.width)

        container.applyRenderedTextStorage(
            rendered,
            snapshot: snapshot,
            previousSnapshot: container.lastRenderedSnapshot
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertGreaterThan(container.textVersion, version)
    }

    func testFullRenderPreservesExactUnicodeSource() {
        let container = MarkdownTextViewContainer()
        let source = "Cafe\u{301} and 中文\r\n"
        container.updateText(source)
        container.sourceCodeMode = true
        container.sourceCodeMode = false

        XCTAssertEqual(Array(container.textView.string.utf8), Array(source.utf8))
    }

    func testFullRenderInstallsCanonicallyEquivalentSourceLiterally() {
        let container = MarkdownTextViewContainer()
        let initial = "a\u{301}\u{323}\n"
        let replacement = "a\u{323}\u{301}\n"
        XCTAssertEqual(initial, replacement)
        container.updateText(initial)
        let version = container.textVersion
        let snapshot = snapshot(for: replacement, in: container)

        container.applyRenderedTextStorage(
            container.renderer.render(replacement, width: snapshot.width),
            snapshot: snapshot,
            previousSnapshot: container.lastRenderedSnapshot
        )

        XCTAssertEqual(Array(container.textView.string.utf8), Array(replacement.utf8))
        XCTAssertGreaterThan(container.textVersion, version)
    }

    func testDocumentReloadAndNativeEditRefreshTheLiteralSourceSnapshot() throws {
        let container = MarkdownTextViewContainer()
        let original = "a\u{301}\u{323} **bold**\n"
        let reloaded = "a\u{323}\u{301} **bold**\n"
        container.updateText(original)
        container.updateTextDeferringRender(reloaded)
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(Array(container.textView.string.utf8), Array(reloaded.utf8))
        XCTAssertEqual(Array(try XCTUnwrap(container.lastRenderedDocument).source.utf8), Array(reloaded.utf8))

        let storage = try XCTUnwrap(container.textView.textStorage)
        storage.replaceCharacters(in: NSRange(location: 1, length: 2), with: "\u{301}\u{323}")
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(Array(try XCTUnwrap(container.lastRenderedDocument).source.utf8), Array(original.utf8))
    }

    private func snapshot(for text: String, in container: MarkdownTextViewContainer) -> RenderSnapshot {
        RenderSnapshot(
            text: text,
            width: 700,
            activeRanges: [],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: false
        )
    }
}

import AppKit
import MarkdownExport
import MarkdownRender
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownFootnoteRecoveryTests: XCTestCase {
    func testOnlyCompleteFootnoteMarkersParseAfterAnUnclosedReference() {
        for (separator, label) in [("\n", "1"), ("\r\n", "调查 🐾"), ("\r", "two words")] {
            let source = [
                "Proof[^\(label). Next[^\(label)].",
                "Before[^unterminated",
                "continued].",
                "",
                "[^broken[marker]: not a definition",
                "[^\(label)]: Definition."
            ].joined(separator: separator)
            let nsSource = source as NSString
            let document = MarkdownParser().parse(source)
            let references = document.spans.compactMap { span -> NSRange? in
                guard case .footnoteReference = span.kind else { return nil }
                return span.sourceRange
            }
            XCTAssertEqual(references, [nsSource.range(of: "[^\(label)]")], source.debugDescription)
            let definitions = document.blocks.filter { $0.kind == .footnoteDefinition }
            XCTAssertEqual(definitions.map { nsSource.substring(with: $0.sourceRange) }, ["[^\(label)]: Definition."])
        }
    }

    func testBackspaceLeavesTheNextReferenceRenderedAndNavigable() throws {
        for (label, theme, prefix, punctuation, prose) in [
            ("1", EditorTheme.daylight, "Proof", ".", " Next"),
            ("调查", .midnight, "证明", "。", "下一处")
        ] {
            let suffix = "\(punctuation)\(prose)[^\(label)]\(punctuation)\n\n[^\(label)]: Definition with **bold words**."
            let original = "\(prefix)[^\(label)]" + suffix
            var source = original
            let host = makeMarkdownTextViewFocusedEditor()
            host.window.layoutIfNeeded()
            let container = host.container
            container.renderSettings = EditorRenderSettings(
                bodyFontSize: 17, lineHeightMultiple: 1.18, palette: ThemePalette(theme: theme)
            )
            let view = container.textView
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            container.updateText(source)
            let firstEnd = NSMaxRange((source as NSString).range(of: "[^\(label)]"))
            view.setSelectedRange(NSRange(location: firstEnd, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)

            view.deleteBackward(nil)
            XCTAssertEqual(source, "\(prefix)[^\(label)" + suffix)
            view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)

            let nsSource = source as NSString
            let storage = try XCTUnwrap(view.textStorage)
            let broken = nsSource.range(of: "[^\(label)\(punctuation)")
            let next = nsSource.range(of: prose.trimmingCharacters(in: .whitespaces)).location
            let intact = nsSource.range(of: "[^\(label)]").location + 2
            XCTAssertEqual(
                storage.attribute(.foregroundColor, at: broken.location, effectiveRange: nil) as? NSColor,
                container.renderSettings.palette.color(.text)
            )
            XCTAssertNil(storage.attribute(.baselineOffset, at: next, effectiveRange: nil))
            XCTAssertEqual(storage.attribute(.baselineOffset, at: intact, effectiveRange: nil) as? CGFloat, 4)
            XCTAssertNil(MarkdownFootnoteNavigation.counterpartLocation(in: source, characterLocation: next))
            XCTAssertEqual(
                MarkdownFootnoteNavigation.counterpartLocation(in: source, characterLocation: intact),
                nsSource.range(of: "[^\(label)]:").location
            )
            try captureAffordance(
                view,
                rect: NSRect(x: 20, y: 12, width: view.bounds.width - 40, height: 140),
                name: "footnote-recovery-\(theme.name.lowercased())"
            )

            view.setSelectedRange(NSRange(location: NSMaxRange(broken) - 1, length: 0))
            view.insertText("]", replacementRange: view.selectedRange())
            view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(source, original)
            XCTAssertEqual(
                storage.attribute(.baselineOffset, at: broken.location + 2, effectiveRange: nil) as? CGFloat,
                4
            )
        }
    }

    func testHTMLRetainsTheSeparateReferenceAndDefinition() {
        for (label, prefix) in [
            ("survey", "Proof[^survey. Next"),
            ("survey", "Proof[^survey.Next"),
            ("调查", "证明[^调查。下一处")
        ] {
            let source = "\(prefix)[^\(label)].\n\n[^\(label)]: Definition."
            let html = MarkdownHTMLExporter.htmlBody(from: source)
            XCTAssertTrue(html.contains(prefix + "<sup"), html)
            XCTAssertTrue(html.contains("Definition."), html)
            XCTAssertEqual(MarkdownParser().parse(source).spans.filter { $0.kind == .superscriptText }.count, 0)
        }
    }

    func testOrdinarySuperscriptRetainsItsOwnDelimiters() {
        let source = #"Squared: x^2^[^n]. Literal bracket: \[^3^. [^broken.Next[^n] x^4^."#
        let nsSource = source as NSString
        let spans = MarkdownParser().parse(source).spans.filter { $0.kind == .superscriptText }
        XCTAssertEqual(spans.map { nsSource.substring(with: $0.contentRange) }, ["2", "3", "4"])

        let superscriptOnly = MarkdownParser(syntaxOptions: MarkdownSyntaxOptions(footnotes: false))
        let sourceWithoutFootnotes = "[^2^."
        XCTAssertEqual(superscriptOnly.parse(sourceWithoutFootnotes).spans.first?.kind, .superscriptText)
    }
}

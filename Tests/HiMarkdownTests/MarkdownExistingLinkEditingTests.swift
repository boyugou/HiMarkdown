import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownExistingLinkEditingTests: XCTestCase {
    func testPastingURLOverFormattedLabelRetargetsOnlyTheDestination() {
        let container = MarkdownTextViewContainer()
        let source = #"Read **[trail map](  <https://example.com/old> 'Survey map' )** before leaving."#
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "trail map"))

        pasteURL("https://example.com/new", into: container)

        XCTAssertEqual(
            container.textView.string,
            #"Read **[trail map](  <https://example.com/new> 'Survey map' )** before leaving."#
        )
    }

    func testPastingURLOverAReferenceEditsJustThatOccurrence() {
        let container = MarkdownTextViewContainer()
        let source = "See **[trail map][guide]** and [other map][guide].\n\n[guide]: #map \"Survey map\""
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "trail map"))

        pasteURL("https://example.com/new", into: container)

        XCTAssertEqual(
            container.textView.string,
            "See **[trail map](https://example.com/new \"Survey map\")** and [other map][guide].\n\n[guide]: #map \"Survey map\""
        )
    }

    func testLinkCommandLeavesExistingInlineAndReferenceLinksIntactOnOpening() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "An [inline map](#map \"Map\") and a [reference map][guide].\n\n[guide]: #map"
        container.updateText(source)

        let reference = (source as NSString).range(of: "reference map")
        container.textView.setSelectedRange(NSRange(location: NSMaxRange(reference), length: 0))
        container.applyLinkStyle()
        XCTAssertEqual(container.textView.string, source)

        container.updateText(source)
        let address = (source as NSString).range(of: "#map")
        container.textView.setSelectedRange(NSRange(location: address.location + 2, length: 0))
        container.applyLinkStyle()
        XCTAssertEqual(container.textView.string, source)

        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "inline map"))
        container.applyLinkStyle()
        XCTAssertEqual(container.textView.string, source)
    }

    func testPastingURLIntoAQuotedMultilineLinkKeepsTheQuotePrefixes() {
        let container = MarkdownTextViewContainer()
        let source = """
        > [trail map](
        > https://example.com/old
        > "Survey map")
        """
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "trail map"))

        pasteURL("https://example.com/new", into: container)

        XCTAssertEqual(container.textView.string, source.replacingOccurrences(of: "/old", with: "/new"))
    }

    func testPastingOverAnAutolinkKeepsBracketsLiteral() throws {
        let container = MarkdownTextViewContainer()
        let label = "https://example.com/matrix[a"
        let source = "See <\(label)>."
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: label))

        pasteURL("https://example.com/new", into: container)

        XCTAssertEqual(container.textView.string, #"See [https://example.com/matrix\[a](https://example.com/new)."#)
        let parsed = MarkdownParser().parse(container.textView.string)
        XCTAssertTrue(parsed.spans.contains { $0.kind == .link(destination: "https://example.com/new", title: nil) })
    }

    func testLinkEditorUpdatesOrRemovesOnlyOneOccurrenceAndCanUndo() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let source = "See [first][guide] and [second][guide].\n\n[guide]: #map \"Map\""
        container.updateText(source)
        let selection = (source as NSString).range(of: "first")
        container.textView.setSelectedRange(selection)
        let editor = try linkEditor(for: selection, in: container)
        XCTAssertEqual(editor.link.destination, "#map")
        XCTAssertTrue(editor.link.isReference)

        editor.onSave("#new-map")
        XCTAssertEqual(
            container.textView.string,
            "See [first](#new-map \"Map\") and [second][guide].\n\n[guide]: #map \"Map\""
        )
        XCTAssertEqual(container.textView.selectedRange(), selection)
        let undo = try XCTUnwrap(container.textView.undoManager)
        undo.undo()
        XCTAssertEqual(container.textView.string, source)

        let reopened = try linkEditor(for: selection, in: container)
        reopened.onRemove()
        XCTAssertEqual(container.textView.string, "See first and [second][guide].\n\n[guide]: #map \"Map\"")
        undo.undo()
        XCTAssertEqual(container.textView.string, source)
    }

    func testStaleLinkEditorCannotApplyToAnIdenticalDocument() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let source = "[map](#old)"
        let selection = (source as NSString).range(of: "map")
        container.installDocumentSession(UUID())
        container.updateText(source)
        let editor = try linkEditor(for: selection, in: container)

        container.installDocumentSession(UUID())
        container.updateText(source)
        editor.onSave("#new")
        editor.onRemove()

        XCTAssertEqual(container.textView.string, source)
    }

    private func linkEditor(
        for selection: NSRange,
        in container: MarkdownTextViewContainer
    ) throws -> ExistingLinkEditorView {
        let source = container.textView.string as NSString
        let spans = container.linkCommandSpans(in: source)
        let link = try XCTUnwrap(container.existingLink(for: selection, in: source, spans: spans))
        return container.makeExistingLinkEditor(for: link, selection: selection)
    }

    private func pasteURL(_ url: String, into container: MarkdownTextViewContainer) {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString(url, forType: .string)
        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
    }
}

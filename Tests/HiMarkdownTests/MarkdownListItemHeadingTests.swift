import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `- # Title` is a heading in a list item. The editor draws the marker of the item and the title
/// in the style of a heading, without the `#`.
@MainActor
final class MarkdownListItemHeadingTests: XCTestCase {
    func testTheTitleIsDrawnAsAHeadingBehindItsMarker() throws {
        for source in ["- # Title ##", "10. # Title", "> - # Title", "> 1. # Title"] {
            let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
            XCTAssertEqual(rendered.string, source)
            XCTAssertGreaterThan(try size(of: "Title", in: rendered), 24, source)
            XCTAssertLessThan(try size(of: "#", in: rendered), 1, source)
        }
        // `#Title` is a tag.
        for source in ["- #Title", "- [ ] # Title", "-     # Title"] {
            let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
            XCTAssertLessThan(try size(of: "Title", in: rendered), 24, source)
        }
    }

    func testATypedHeadingIsDrawnWithoutItsMarker() throws {
        try withEditor("") { container in
            let view = container.textView
            for character in "- # Title" { view.insertText(String(character), replacementRange: view.selectedRange()) }
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.string, "- # Title")
            XCTAssertGreaterThan(try size(of: "Title", in: XCTUnwrap(view.textStorage)), 24)
        }
    }

    func testReturnAndBackspaceKeepTheItem() throws {
        let edits: [(Selector, caret: Int, result: String, caretAfter: Int)] = [
            (#selector(NSResponder.insertNewline(_:)), 9, "- # Title\n- ", 12),
            (#selector(NSResponder.deleteBackward(_:)), 4, "- Title", 2),
        ]
        for edit in edits {
            try withEditor("- # Title") { container in
                let view = container.textView
                view.setSelectedRange(NSRange(location: edit.caret, length: 0))
                view.doCommand(by: edit.0)
                XCTAssertEqual(view.string, edit.result)
                XCTAssertEqual(view.selectedRange(), NSRange(location: edit.caretAfter, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                let isHeading = try size(of: "Title", in: XCTUnwrap(view.textStorage)) > 24
                XCTAssertEqual(isHeading, edit.result.contains("#"))
                view.undoManager?.undo()
                XCTAssertEqual(view.string, "- # Title")
            }
        }
    }

    private func withEditor(_ source: String, _ body: (MarkdownTextViewContainer) throws -> Void) throws {
        let host = makeMarkdownTextViewFocusedEditor()
        var text = source
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { text = $0 }))
        host.container.textView.delegate = coordinator
        host.container.updateText(source)
        try body(host.container)
        withExtendedLifetime(coordinator) {}
    }

    private func size(of text: String, in rendered: NSAttributedString) throws -> CGFloat {
        let location = (rendered.string as NSString).range(of: text).location
        return try XCTUnwrap(rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont).pointSize
    }
}

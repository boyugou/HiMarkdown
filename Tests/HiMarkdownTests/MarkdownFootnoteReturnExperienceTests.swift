import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownFootnoteReturnExperienceTests: XCTestCase {
    func testCommandClickReturnsToTheReferenceThatWasFollowed() throws {
        let source = "Earlier[^note].\n\nLater[^note].\n\n[^note]: Shared note."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let last = marker(after: "Later", in: source)
        let definition = location(of: "[^note]:", in: source)
        let view = container.textView

        try commandClickFootnote(at: last, in: host)
        XCTAssertEqual(view.selectedRange(), NSRange(location: definition, length: 0))

        try commandClickFootnote(at: definition, in: host)
        XCTAssertEqual(view.selectedRange(), NSRange(location: last, length: 0))
    }

    func testReturningThroughTwoFootnotesPreservesTheStartingCitation() {
        let source = "Earlier[^a].\n\nLater[^a].\n\n[^a]: See [^b].\n[^b]: Related note."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        container.updateText(source)
        let later = marker(after: "Later", in: source)
        let firstDefinition = location(of: "[^a]:", in: source)
        let nextReference = location(of: "[^b].", in: source)
        let nextDefinition = location(of: "[^b]:", in: source)
        assertJump(in: container, from: later + 2, to: firstDefinition)
        assertJump(in: container, from: nextReference + 2, to: nextDefinition)
        assertJump(in: container, from: nextDefinition + 2, to: nextReference)
        assertJump(in: container, from: firstDefinition + 2, to: later)
    }

    func testReturningFromADistantFootnoteRevealsTheOriginalCitation() throws {
        let padding = Array(repeating: "An intervening reading paragraph.\n\n", count: 45).joined()
        let source = "Earlier[^note].\n\n" + padding + "Later[^note].\n\n[^note]: Shared note."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let first = marker(after: "Earlier", in: source)
        let last = marker(after: "Later", in: source)
        let definition = location(of: "[^note]:", in: source)

        assertJump(in: container, from: definition + 2, to: first)
        assertJump(in: container, from: last + 2, to: definition)
        XCTAssertTrue(container.linkActivationAvailable(at: definition + 2))
        assertJump(in: container, from: definition + 2, to: last)
        container.applyMarkdownRendering(preservingSelection: true)
        let view = container.textView
        let citation = try XCTUnwrap(view.glyphRect(forCharacterRange: NSRange(location: last + 2, length: 1)))
        XCTAssertTrue(view.visibleRect.intersects(citation))
        assertJump(in: container, from: definition + 2, to: first)
    }

    func testReturnFollowsSourceEditsAndDropsAReplacedReference() {
        let source = "Earlier[^note].\n\nLater[^note].\n\n[^note]: Shared note."
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.layoutIfNeeded()
        let container = host.container
        let view = container.textView
        var currentSource = source
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { currentSource }, set: { currentSource = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        let last = marker(after: "Later", in: source)
        let definition = location(of: "[^note]:", in: source)
        assertJump(in: container, from: last + 2, to: definition)

        let inserted = "🌿 前言\n\n"
        view.insertText(inserted, replacementRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(currentSource, inserted + source)
        let delta = inserted.utf16.count
        assertJump(in: container, from: definition + delta + 2, to: last + delta)

        assertJump(in: container, from: last + delta + 2, to: definition + delta)
        view.insertText("plain note", replacementRange: NSRange(location: last + delta, length: "[^note]".utf16.count))
        container.applyMarkdownRendering(preservingSelection: true)
        let updatedDefinition = location(of: "[^note]:", in: currentSource)
        assertJump(
            in: container,
            from: updatedDefinition + 2,
            to: marker(after: "Earlier", in: currentSource)
        )
    }

    func testReturnTargetBelongsToTheTabEvenWhenTwoTabsHaveIdenticalText() {
        let source = "Earlier[^note].\n\nLater[^note].\n\n[^note]: Shared note."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let firstTab = UUID()
        container.installDocumentSession(firstTab)
        container.updateText(source)
        let definition = location(of: "[^note]:", in: source)
        let later = marker(after: "Later", in: source)
        assertJump(in: container, from: later + 2, to: definition)

        container.installDocumentSession(UUID())
        container.updateText(source)
        assertJump(in: container, from: definition + 2, to: marker(after: "Earlier", in: source))

        container.installDocumentSession(firstTab)
        container.updateText(source)
        assertJump(in: container, from: definition + 2, to: later)
    }

    private func commandClickFootnote(at location: Int, in host: MarkdownTextViewFocusedEditor) throws {
        let container = host.container
        let view = container.textView
        container.applyMarkdownRendering(preservingSelection: true)
        // This test's window does not go through the normal display pass
        // between restyling the selection and sending the synthetic click.
        container.ensureFullDocumentLayout()
        let labelLocation = NSRange(location: location + 2, length: 1)
        let rect = try XCTUnwrap(view.glyphRect(forCharacterRange: labelLocation))
        let point = NSPoint(x: rect.minX + rect.width * 0.25, y: rect.midY)
        let hit = view.characterIndexForInsertion(at: point)
        let marker = NSRange(location: location, length: "[^note]".utf16.count)
        let hitExpectedFootnote = NSLocationInRange(hit, marker) && container.linkActivationAvailable(at: hit)
        _ = try XCTUnwrap(
            hitExpectedFootnote ? hit : nil,
            "Click hit offset \(hit), expected \(marker). Glyph: \(rect), viewport: \(view.visibleRect)."
        )
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [.command],
            timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1
        ))
        view.mouseDown(with: event)
    }

    private func location(of text: String, in source: String) -> Int {
        (source as NSString).range(of: text).location
    }

    private func marker(after prefix: String, in source: String) -> Int {
        location(of: prefix, in: source) + prefix.utf16.count
    }

    private func assertJump(
        in container: MarkdownTextViewContainer,
        from origin: Int,
        to target: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(container.openLink(at: origin), file: file, line: line)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: target, length: 0), file: file, line: line)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownBlockquoteTypingExperienceTests: XCTestCase {
    func testContinuationBelowAQuotedHeadingKeepsTheFirstCharacterOnTheWritingLine() throws {
        for heading in ["> ## Plan", "> > # 计划"] {
            let (host, coordinator) = editor(heading, caret: heading.utf16.count)
            defer { withExtendedLifetime(coordinator) {} }
            let view = host.container.textView
            view.insertNewline(nil)
            let writing = try caret(in: host)
            view.insertText("中", replacementRange: view.selectedRange())
            let inserted = try caret(in: host)
            host.container.applyMarkdownRendering(preservingSelection: true)
            let rendered = try caret(in: host)
            XCTAssertEqual(inserted.minY, writing.minY, accuracy: 1, heading)
            XCTAssertEqual(rendered.minY, writing.minY, accuracy: 1, heading)
            XCTAssertEqual(rendered.height, writing.height, accuracy: 1, heading)
            XCTAssertTrue(view.string.hasSuffix("> 中"))
        }
    }

    func testReturnImmediatelyUsesTheQuoteColumnAndBodyHeight() throws {
        for newline in ["\n", "\r\n"] {
            for (label, markers) in [("Outer opening sentence.", "> "), ("Inner closing sentence.", "> > ")] {
                let source = [
                    "> Outer opening sentence.",
                    ">",
                    "> > Inner closing sentence.",
                    ">",
                    "> - [ ] Outer task"
                ]
                .joined(separator: newline)
                let originalCaret = (source as NSString).range(of: label).upperBound
                let (host, coordinator) = editor(source, caret: originalCaret)
                defer { withExtendedLifetime(coordinator) {} }
                host.container.preferredLineEnding = newline == "\n" ? .lf : .crlf
                let view = host.container.textView
                view.insertNewline(nil)

                let inserted = newline + markers
                let expected = (source as NSString).replacingCharacters(
                    in: NSRange(location: originalCaret, length: 0), with: inserted
                )
                let insertion = originalCaret + inserted.utf16.count
                XCTAssertEqual(view.string, expected)
                XCTAssertEqual(view.selectedRange(), NSRange(location: insertion, length: 0))

                let beforeTyping = try caret(in: host)
                let prefix = originalCaret + newline.utf16.count
                let storage = try XCTUnwrap(view.textStorage)
                XCTAssertEqual(storage.attribute(.foregroundColor, at: prefix, effectiveRange: nil) as? NSColor, .clear)
                XCTAssertGreaterThan(beforeTyping.height, 10)
                let rails = view.quoteDecorations(in: view.visibleRect).bars.map(\.rect)
                XCTAssertEqual(
                    rails.filter { $0.minY <= beforeTyping.midY && beforeTyping.midY < $0.maxY }.count,
                    markers.count / 2,
                    "The rails must reach the empty continuation line."
                )

                if newline == "\n", markers.count > 2 {
                    try captureAffordance(
                        view,
                        rect: NSRect(x: 20, y: 12, width: view.bounds.width - 40, height: 230),
                        name: "empty-nested-quote"
                    )
                }

                view.insertText("a", replacementRange: view.selectedRange())
                XCTAssertNotEqual(
                    storage.attribute(.foregroundColor, at: insertion, effectiveRange: nil) as? NSColor,
                    .clear
                )
                let firstFrame = try XCTUnwrap(view.glyphRect(forCharacterRange: NSRange(
                    location: insertion,
                    length: 1
                )))
                XCTAssertEqual(beforeTyping.minX, firstFrame.minX, accuracy: 1)
                host.container.applyMarkdownRendering(preservingSelection: true)
                let textStart = try XCTUnwrap(view.glyphRect(forCharacterRange: NSRange(
                    location: insertion,
                    length: 1
                )))
                XCTAssertEqual(beforeTyping.minX, textStart.minX, accuracy: 1)
                let afterTyping = try caret(in: host)
                XCTAssertEqual(beforeTyping.minY, afterTyping.minY, accuracy: 1)
                XCTAssertEqual(beforeTyping.height, afterTyping.height, accuracy: 1)
            }
        }
    }

    func testBareMarkerReturnAtEOFAndSecondReturnExit() throws {
        let source = ">Quoted without a separator"
        let (host, coordinator) = editor(source, caret: source.utf16.count)
        defer { withExtendedLifetime(coordinator) {} }
        let view = host.container.textView
        view.insertNewline(nil)
        XCTAssertEqual(view.string, source + "\n>")
        let storage = try XCTUnwrap(view.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: storage.length - 1, effectiveRange: nil) as? NSColor,
            .clear
        )
        XCTAssertGreaterThan(try caret(in: host).height, 10)

        view.insertNewline(nil)
        XCTAssertEqual(view.string, source + "\n\n")
        XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
    }

    func testFirstCharacterUsesTheCaretColumnForCompactAndTabSeparatedQuotes() throws {
        for marker in [">", "> >\t"] {
            let source = marker + "Original"
            let (host, coordinator) = editor(source, caret: source.utf16.count)
            defer { withExtendedLifetime(coordinator) {} }
            let view = host.container.textView
            view.insertNewline(nil)
            XCTAssertEqual(view.string, source + "\n" + marker)
            let before = try caret(in: host)
            let location = view.selectedRange().location
            view.insertText("字", replacementRange: view.selectedRange())
            host.container.applyMarkdownRendering(preservingSelection: true)
            let glyph = try XCTUnwrap(view.glyphRect(forCharacterRange: NSRange(location: location, length: 1)))
            XCTAssertEqual(before.minX, glyph.minX, accuracy: 1)
            XCTAssertEqual(before.height, try caret(in: host).height, accuracy: 1)
        }
    }

    func testRightArrowAndTypingPreserveTheEmptyQuoteMarkers() {
        for markers in [">", "> > "] {
            let original = markers + "Original"
            let source = original + "\n" + markers
            let (host, coordinator) = editor(source, caret: original.utf16.count)
            defer { withExtendedLifetime(coordinator) {} }
            let view = host.container.textView
            view.moveRight(nil)
            XCTAssertEqual(view.selectedRange().location, source.utf16.count)
            view.insertText("A", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, source + "A")
        }
    }

    private func editor(_ source: String, caret: Int) -> (MarkdownTextViewFocusedEditor, MarkdownEditorCoordinator) {
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.layoutIfNeeded()
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        host.container.textView.delegate = coordinator
        host.container.updateText(source)
        host.container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        return (host, coordinator)
    }

    private func caret(in host: MarkdownTextViewFocusedEditor) throws -> NSRect {
        let view = host.container.textView
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        let screenRect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        return view.convert(host.window.convertFromScreen(screenRect), from: nil)
    }
}

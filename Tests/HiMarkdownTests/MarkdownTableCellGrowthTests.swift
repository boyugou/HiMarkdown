import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTableCellGrowthTests: XCTestCase {
    private func open(_ source: String, row: Int, column: Int) async throws
        -> (MarkdownTextViewFocusedEditor, MarkdownTableCellField, NSTextView) {
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.layoutSubtreeIfNeeded()
        host.container.updateText(source)
        host.container.applyMarkdownRendering(preservingSelection: true)
        let view = host.container.textView
        let storage = try XCTUnwrap(view.textStorage)
        let table = try XCTUnwrap((0..<storage.length).first {
            storage.attribute(.hiMarkdownBlockImageGlyph, at: $0, effectiveRange: nil) != nil
        })
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: table, displayRow: row, displayColumn: column))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        return (host, field, try XCTUnwrap(field.currentEditor() as? NSTextView))
    }

    private func type(_ text: String, in editor: NSTextView) {
        editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    }

    /// The whole text of the field editor, in the coordinates of the document.
    private func textFrame(_ editor: NSTextView, in view: NSView) throws -> NSRect {
        let manager = try XCTUnwrap(editor.layoutManager), container = try XCTUnwrap(editor.textContainer)
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        return editor.convert(
            used.offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y),
            to: view
        )
    }

    /// The system can be dark while the window is light, and the other way round.
    func testACellHasTheColorsOfItsWindowInEveryRow() async throws {
        func brightness(_ color: NSColor?, in look: NSAppearance) throws -> CGFloat {
            var fixed: NSColor?
            look.performAsCurrentDrawingAppearance { fixed = color?.usingColorSpace(.sRGB) }
            return try XCTUnwrap(fixed).brightnessComponent
        }
        let light = try XCTUnwrap(NSAppearance(named: .aqua)), dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        for row in 0...2 {
            let (host, field, _) = try await open(
                "| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n| Ledge | Mussels |\n", row: row, column: 1
            )
            defer { withExtendedLifetime(host) {} }
            let context = try XCTUnwrap(field.editContext)
            // The appearance of the window changes while the cell is open.
            for (window, system) in [(light, dark), (dark, light)] {
                host.window.appearance = window
                var requested: NSColor?
                system.performAsCurrentDrawingAppearance {
                    requested = host.container.textView.tableCellFieldBackground(for: context)
                }
                for fill in [field.backgroundColor, requested] {
                    let page = try brightness(fill, in: window)
                    XCTAssertEqual(page > 0.5, window == light, "row \(row) in \(window.name.rawValue)")
                    XCTAssertGreaterThan(abs(page - (try brightness(field.textColor, in: window))), 0.5)
                }
            }
        }
    }

    func testLongDraftGrowsOverTheRowsBelowAndShrinksAgain() async throws {
        let source = "| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n| Ledge | Mussels |\n| Sand | Shells |\n\nAfter."
        let (host, field, editor) = try await open(source, row: 1, column: 1)
        defer { withExtendedLifetime(host) {} }
        let view = host.container.textView
        let row = field.frame

        type("Hermit crabs", in: editor)
        XCTAssertEqual(field.frame, row, "one line keeps its row")

        type(String(repeating: "Hermit crabs in the shallows. ", count: 8), in: editor)
        XCTAssertEqual(field.frame.origin, row.origin)
        XCTAssertEqual(field.frame.width, row.width)
        XCTAssertGreaterThan(field.frame.height, row.height * 2)
        XCTAssertTrue(field.frame.insetBy(dx: 0, dy: -0.5).contains(try textFrame(editor, in: view)), "all of it shows")
        let clip = try XCTUnwrap(editor.superview as? NSClipView)
        XCTAssertGreaterThanOrEqual(clip.frame.height + 1, try textFrame(editor, in: view).height)
        XCTAssertEqual(clip.bounds.minY, editor.frame.minY, accuracy: 0.5, "it is not scrolled")
        XCTAssertEqual(view.string, source, "the document waits for the draft")

        type("Crabs", in: editor)
        XCTAssertEqual(field.frame, row)
    }

    func testGrowingCellDraftKeepsItsLastLineVisible() throws {
        let hardBreaks = (1...12).map { "\nNew line \($0)" }.joined()
        let softWrap = String(repeating: " A phrase with several words.", count: 12)
        let cases = [
            ("Compact", hardBreaks),
            ("Line 1<br>Line 2<br>Line 3", hardBreaks),
            ("Compact", softWrap)
        ]
        for (value, draft) in cases {
            let source = "| Name | Value |\n| --- | --- |\n| \(value) | Another cell |\n| Next | Row |\n\nAfter."
            let host = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 380, height: 700))
            let view = host.container.textView
            host.container.layoutSubtreeIfNeeded()
            host.container.updateText(source)
            host.container.applyMarkdownRendering(preservingSelection: true)
            let context = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
            let field = MarkdownTableCellField(frame: context.cellFrame)
            field.configure(host: view, context: context)
            view.addSubview(field)
            host.window.makeFirstResponder(field)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let originalFrame = field.frame
            input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
            input.insertText(draft, replacementRange: input.selectedRange())

            func assertLastLineVisible(afterBreak: Bool = false) throws {
                let manager = try XCTUnwrap(input.layoutManager)
                let textContainer = try XCTUnwrap(input.textContainer)
                manager.ensureLayout(for: textContainer)
                let caretIndex = input.selectedRange().location
                XCTAssertEqual(caretIndex, input.string.utf16.count)
                guard caretIndex > 0 else { return XCTFail("Expected a multiline draft") }
                let fragment: NSRect
                if afterBreak {
                    XCTAssertTrue(manager.extraLineFragmentTextContainer === textContainer)
                    fragment = manager.extraLineFragmentRect
                } else {
                    let glyph = manager.glyphIndexForCharacter(at: caretIndex - 1)
                    fragment = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                }
                let line = fragment.offsetBy(dx: input.textContainerOrigin.x, dy: input.textContainerOrigin.y)
                let documentLine = view.convert(line, from: input)
                XCTAssertGreaterThan(line.height, 0)
                XCTAssertGreaterThanOrEqual(line.minY, input.visibleRect.minY - 1)
                XCTAssertLessThanOrEqual(line.maxY, input.visibleRect.maxY + 1)
                XCTAssertGreaterThanOrEqual(documentLine.minY, field.frame.minY - 1)
                XCTAssertLessThanOrEqual(documentLine.maxY, field.frame.maxY + 1)
            }
            XCTAssertGreaterThan(field.frame.height, originalFrame.height * 1.5)
            try assertLastLineVisible()
            XCTAssertTrue(field.frame.insetBy(dx: -0.5, dy: -0.5).contains(originalFrame))
            XCTAssertEqual(field.frame.width, originalFrame.width)
            XCTAssertLessThanOrEqual(field.frame.maxY, view.bounds.maxY, "the document does not cut the field off")
            XCTAssertEqual(view.string, source, "the draft stays local until commit")
            if draft == softWrap {
                input.doCommand(by: #selector(NSResponder.insertLineBreak(_:)))
                XCTAssertEqual(input.string, value + draft + "\n")
                try assertLastLineVisible(afterBreak: true)
                input.deleteBackward(nil)
            }

            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            XCTAssertNil(view.activeTableCellField)
            let saved = value + draft.replacingOccurrences(of: "\n", with: "<br>")
            XCTAssertEqual(
                view.string,
                source.replacingOccurrences(of: "| \(value) | Another cell |", with: "| \(saved) | Another cell |")
            )
        }
    }

    /// A new width discards the layout. The field then stood where the table was
    /// before the text above it had its lines again, and stayed there.
    func testOpenCellStaysOnItsTableWhenTheWidthChanges() async throws {
        let text = "A paragraph with enough words for a second line in a window of this width, and **bold** text.\n\n"
        for paragraphs in [2, 150] {
            let source = "\(String(repeating: "## Pools\n\n\(text)", count: paragraphs))"
                + "| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n| Ledge | Mussels |\n\nAfter.\n"
            let (host, field, _) = try await open(source, row: 2, column: 1)
            defer { withExtendedLifetime(host) {} }
            let view = host.container.textView
            try await settle()
            let changes: [() -> Void] = [
                { host.container.scrollView.scrollerStyle = .legacy },
                { host.container.scrollView.scrollerStyle = .overlay },
                { host.window.setContentSize(NSSize(width: 560, height: 420)) },
                { host.window.setContentSize(NSSize(width: 900, height: 420)) }
            ]
            for (index, change) in changes.enumerated() {
                change()
                host.container.layoutSubtreeIfNeeded()
                try await settle()
                host.container.ensureFullDocumentLayout()
                let context = try XCTUnwrap(field.editContext)
                let cell = try XCTUnwrap(view.relaidOutTableCell(context)).cellFrame
                XCTAssertEqual(field.frame.minY, cell.minY, accuracy: 1, "\(paragraphs) paragraphs, change \(index)")
                XCTAssertTrue(view.visibleRect.intersects(cell), "\(paragraphs) paragraphs, change \(index)")
            }
        }
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    func testDraftAtTheEndOfTheDocumentGrowsUpward() async throws {
        let rows = (1...30).map { "| Pool \($0) | Crabs |\n" }.joined()
        let (host, field, editor) = try await open("| Pool | Found |\n| --- | --- |\n\(rows)", row: 30, column: 1)
        defer { withExtendedLifetime(host) {} }
        let view = host.container.textView
        type(String(repeating: "Hermit crabs in the shallows. ", count: 14), in: editor)
        XCTAssertLessThanOrEqual(field.frame.maxY, view.bounds.maxY + 0.5)
        XCTAssertGreaterThanOrEqual(field.frame.maxY, try XCTUnwrap(field.editContext).cellFrame.maxY - 0.5)
        XCTAssertTrue(field.frame.insetBy(dx: 0, dy: -0.5).contains(try textFrame(editor, in: view)))
    }

    func testDraftTallerThanTheWindowScrollsToItsCaret() async throws {
        let more = String(repeating: "More.\n\n", count: 40)
        let source = "\(more)| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n\n\(more)"
        let (host, field, editor) = try await open(source, row: 1, column: 1)
        defer { withExtendedLifetime(host) {} }
        let view = host.container.textView
        for _ in 0..<60 {
            editor.insertText("Hermit crabs in the shallows. ", replacementRange: editor.selectedRange())
        }
        XCTAssertLessThanOrEqual(field.frame.height, view.visibleRect.height)
        let line = editor.convert(try XCTUnwrap(field.insertionLineRect(in: editor)), to: view)
        XCTAssertTrue(view.visibleRect.insetBy(dx: 0, dy: -1).intersects(line))
        XCTAssertLessThanOrEqual(line.maxY, view.visibleRect.maxY + 1)
        XCTAssertGreaterThanOrEqual(line.minY, view.visibleRect.minY - 1)
    }
}

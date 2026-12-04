import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownEditorGeometryTests: XCTestCase {
    private func sourceRows(_ view: MarkdownTextView, in rect: NSRect? = nil) -> [(number: Int, baseline: CGFloat)] {
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        var rows: [(Int, CGFloat)] = []
        view.enumerateSourceLineNumbers(in: rect ?? view.bounds) { number, _, baseline in rows.append((number, baseline)) }
        return rows
    }

    func testEmptyFencedCodeRowsKeepTheirNumberAndInsertionColumn() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        container.renderSettings = EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, showsCodeBlockLineNumbers: true)
        editor.window.layoutIfNeeded()
        let manager = try XCTUnwrap(view.layoutManager)
        let textContainer = try XCTUnwrap(view.textContainer)
        for newline in ["\n", "\r\n"] {
            for number in [1, 2] {
                let prefix = "```swift" + newline + (number == 2 ? "alpha" + newline : "")
                let offset = prefix.utf16.count
                let sample = prefix + newline + "```"
                container.updateText(sample)
                view.setSelectedRange(NSRange(location: offset, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                func insertionColumn() -> CGFloat {
                    manager.ensureLayout(for: textContainer)
                    let glyph = manager.glyphIndexForCharacter(at: offset)
                    return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX
                        + manager.location(forGlyphAt: glyph).x
                }
                let emptyX = insertionColumn()
                var gutterNumbers: [Int] = []
                view.enumerateCodeBlockLineNumbers(in: view.bounds) { style, _, _ in gutterNumbers.append(style.lineNumber) }
                XCTAssertEqual(gutterNumbers, Array(1...number))
                view.insertText("x", replacementRange: NSRange(location: offset, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                XCTAssertEqual(emptyX, insertionColumn(), accuracy: 1, "empty and filled line \(number)")
                XCTAssertEqual(view.string, prefix + "x" + newline + "```")
            }
        }
    }

    func testSourceGutterTracksEmptyLinesBeforeHighlighting() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        editor.window.layoutIfNeeded()
        editor.container.sourceCodeMode = true
        XCTAssertEqual(sourceRows(view).map(\.number), [1])
        view.insertText("1", replacementRange: view.selectedRange())
        view.insertNewline(nil)
        view.insertNewline(nil)
        let blank = sourceRows(view)
        XCTAssertEqual(blank.map(\.number), [1, 2, 3])
        view.insertText("中", replacementRange: view.selectedRange())
        let typed = sourceRows(view)
        XCTAssertEqual(typed.map(\.number), [1, 2, 3])
        XCTAssertEqual(try XCTUnwrap(blank.last).baseline, try XCTUnwrap(typed.last).baseline, accuracy: 1)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(sourceRows(view).map(\.number), [1, 2, 3])
        view.deleteBackward(nil)
        view.deleteBackward(nil)
        XCTAssertEqual(sourceRows(view).map(\.number), [1, 2])
        view.undoManager?.undo()
        XCTAssertEqual(sourceRows(view).count, view.string.components(separatedBy: "\n").count)
    }

    func testWrappedSourceGetsOneNumberOnItsFirstRow() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        editor.window.layoutIfNeeded()
        editor.container.sourceCodeMode = true
        editor.container.updateText(String(repeating: "word ", count: 40) + "\nend")
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let lm = try XCTUnwrap(view.layoutManager)
        lm.ensureLayout(for: try XCTUnwrap(view.textContainer))
        var glyphs = NSRange()
        _ = lm.lineFragmentRect(forGlyphAt: 0, effectiveRange: &glyphs)
        let second = lm.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs), effectiveRange: nil)
        let strip = second.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y).insetBy(dx: 0, dy: 2)
        XCTAssertTrue(sourceRows(view, in: strip).isEmpty)
        XCTAssertEqual(sourceRows(view).map(\.number), [1, 2])
    }

    func testSourceLineIndexTracksCRLFJoinsAndSplits() {
        let s = MarkdownTextStorage()
        s.replaceCharacters(in: NSRange(location: 0, length: 0), with: "日\r\n\n尾")
        XCTAssertEqual(s.sourceLineStarts, [0, 3, 4])
        s.replaceCharacters(in: NSRange(location: 2, length: 0), with: "A")
        XCTAssertEqual(s.sourceLineStarts, [0, 2, 4, 5])
        s.replaceCharacters(in: NSRange(location: 2, length: 1), with: "")
        XCTAssertEqual(s.sourceLineStarts, [0, 3, 4])
        s.replaceCharacters(in: NSRange(location: 4, length: 1), with: NSAttributedString(string: ""))
        XCTAssertEqual(s.sourceLineStarts, [0, 3, 4])
    }

    func testLineIndexMatchesFoundationAcrossEditsAndUndoReplacements() {
        let storage = MarkdownTextStorage()
        let inserts = ["", "x", "\r", "\n", "\r\n", "一\n二", "\u{2028}", "\u{2029}"]
        let original = "abc\rdef\r\nghi\nxyz\n"
        for offset in 0...original.utf16.count {
            for inserted in inserts {
                storage.setRenderedContent(NSAttributedString(string: original))
                _ = storage.sourceLineStarts
                let length = min(2, storage.length - offset)
                storage.replaceCharacters(in: NSRange(location: offset, length: length), with: inserted)
                let source = storage.string as NSString
                var expected = [0], position = 0
                while position < source.length {
                    var end = 0, contents = 0
                    source.getLineStart(nil, end: &end, contentsEnd: &contents, for: NSRange(location: position, length: 0))
                    if contents < end { expected.append(end) }
                    position = end
                }
                XCTAssertEqual(storage.sourceLineStarts, expected)
            }
        }
    }

    func testNativeCaretAcrossLongTOCStaysTextSizedIncludingAtEOF() throws {
        let headings = (1...28).map { "## Section \($0)" }.joined(separator: "\n\n")
        for source in ["[toc]\n\n" + headings, headings + "\n\n[toc]"] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let view = editor.container.textView
            editor.window.setContentSize(NSSize(width: 700, height: 3200))
            editor.window.orderFront(nil)
            defer { editor.window.orderOut(nil) }
            editor.window.layoutIfNeeded()
            editor.container.updateText(source)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            let lm = try XCTUnwrap(view.layoutManager)
            lm.delegate = editor.container.spellCheckLayoutDelegate
            lm.ensureLayout(for: try XCTUnwrap(view.textContainer))
            let directive = (source as NSString).range(of: "[toc]")
            let line = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: directive.location), effectiveRange: nil)
            XCTAssertGreaterThan(line.height, 600)
            let rows = view.tableOfContentsRowDrawItems()
            XCTAssertEqual(rows.count, 28)
            let last = try XCTUnwrap(rows.last)
            XCTAssertEqual(view.tableOfContentsHeadingLocation(forClickAt: NSPoint(x: last.rect.midX, y: last.rect.midY)), last.entry.sourceLocation)
            for index in directive.location...NSMaxRange(directive) {
                view.setSelectedRange(NSRange(location: index, length: 0))
                view.scrollRangeToVisible(view.selectedRange())
                let caret = view.firstRect(forCharacterRange: NSRange(location: index, length: 0), actualRange: nil)
                XCTAssertGreaterThan(caret.height, 10)
                XCTAssertLessThan(caret.height, 35, "insertion offset \(index)")
                let local = view.convert(editor.window.convertFromScreen(caret), from: nil)
                XCTAssertLessThan(local.minX - view.textContainerOrigin.x, 20)
                XCTAssertGreaterThanOrEqual(local.minY, line.minY + view.textContainerOrigin.y - 1)
                XCTAssertLessThanOrEqual(local.maxY, line.maxY + view.textContainerOrigin.y + 1)
            }
        }
    }

    func testTableMarginCaretUsesTheNearbyParagraph() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let prefix = "Before\n\n"
        let source = prefix + "| A | B |\n| --- | --- |\n| C | D |\n\nAfter"
        host.window.layoutIfNeeded()
        host.container.updateText(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        let carrier = prefix.utf16.count
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
        for below in [false, true] {
            let margin = NSPoint(x: grid.rect.maxX + 8, y: grid.rect.midY + (below ? 6 : -6))
            let proposed = view.characterIndexForInsertion(at: margin)
            let table = try XCTUnwrap(view.frozenTableBlock(containing: proposed))
            XCTAssertTrue(NSLocationInRange(proposed, table))
            XCTAssertNil(view.tableCellEditContext(at: margin))
            let hit = try XCTUnwrap(view.renderedTableCarrierBeside(margin))
            view.setSelectedRange(NSRange(location: proposed, length: 0))
            view.finishTableMarginClick(at: margin, carrierLocation: hit, clickCount: 1)
            let expected = below ? (source as NSString).range(of: "After").location : "Before".utf16.count
            XCTAssertEqual(view.selectedRange(), NSRange(location: expected, length: 0))
        }
        view.insertText("Typed ", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "After", with: "Typed After"))
    }

    func testTableOnlyMarginOpensTheAdjacentCellWithoutReplacingTheGrid() async throws {
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        for initialSelection in [NSRange(location: 0, length: 0), NSRange(location: 0, length: source.utf16.count)] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.window.layoutIfNeeded()
            host.container.updateText(source)
            view.setSelectedRange(initialSelection)
            host.container.applyMarkdownRendering(preservingSelection: true)
            try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: 0)).rect
            let header = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 0, displayColumn: 1))
            let margin = NSPoint(x: grid.maxX + 8, y: header.cellFrame.midY)
            let proposed = view.characterIndexForInsertion(at: margin)
            let hit = try XCTUnwrap(view.renderedTableCarrierBeside(margin))
            if initialSelection.length > 0 {
                view.finishTableMarginClick(at: margin, carrierLocation: hit, clickCount: 1)
                XCTAssertEqual(view.selectedRange(), initialSelection, "a native range drag must keep its selection")
                XCTAssertNil(view.pendingTableCellOpen)
            }
            view.setSelectedRange(NSRange(location: proposed, length: 0))
            view.finishTableMarginClick(at: margin, carrierLocation: hit, clickCount: 1)
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            let field = try XCTUnwrap(view.activeTableCellField)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            XCTAssertEqual(field.editContext?.displayRow, 0)
            XCTAssertEqual(field.editContext?.column, 1)
            XCTAssertTrue(host.window.firstResponder === input)
            XCTAssertEqual(view.selectedRange().length, 0, "the grid must not remain highlighted behind the cell editor")
            XCTAssertEqual(view.string, source)
            input.insertText("Typed", replacementRange: NSRange(location: NSNotFound, length: 0))
            view.finishTableCellKeyboardEditing(commit: true)
            XCTAssertEqual(view.string, source.replacingOccurrences(of: "| B |", with: "| BTyped |"))
        }
    }

    func testQuotedTableMarginUsesCurrentGeometryBeforeNativeTracking() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Before\n\n> | A | B |\n> | --- | --- |\n> | C | D |\n\nAfter"
        host.window.layoutIfNeeded()
        host.container.updateText(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        let carrier = (source as NSString).range(of: "| A").location
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect
        let margin = NSPoint(x: grid.maxX + 8, y: grid.midY + 6)

        view.insertText("New ", replacementRange: view.selectedRange())
        XCTAssertFalse(view.hasCurrentTableGridSource)
        var hit: Int?
        view.withRenderedBlockSelection(.pointer) {
            hit = view.renderedTableCarrierBeside(margin)
        }
        let refreshedCarrier = try XCTUnwrap(hit)
        XCTAssertEqual(refreshedCarrier, carrier + "New ".utf16.count)
        view.finishTableMarginClick(at: margin, carrierLocation: refreshedCarrier, clickCount: 1)
        let next = (view.string as NSString).range(of: "After").location
        XCTAssertEqual(view.selectedRange(), NSRange(location: next, length: 0))
    }

    func testRepeatedMouseClicksAtTableDividersKeepTheGridAndDraft() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        // Mouse events can change AppKit's automatic scrollbar style. Keep the
        // replay's screen coordinates in a single viewport throughout the run.
        host.container.scrollView.scrollerStyle = .legacy
        host.container.scrollView.autohidesScrollers = false
        let view = host.container.textView
        let rows = (1...14).map { "| Row \($0) | Note \($0) |" }
        let source = (["| Key | Detail |", "| --- | --- |"] + rows + ["", "End"]).joined(separator: "\n")
        host.window.layoutIfNeeded()
        host.container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        host.window.orderFront(nil)
        defer { host.window.orderOut(nil) }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        host.window.displayIfNeeded()
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
        host.container.scrollView.contentView.scroll(to: .zero)
        let target = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 3, displayColumn: 1))
        let point = NSPoint(x: target.cellFrame.midX, y: target.cellFrame.minY + target.cellScale + 0.75)
        let before = host.container.scrollView.contentView.bounds.origin
        func click(_ count: Int, at p: NSPoint) throws {
            let windowPoint = view.convert(p, to: nil)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: windowPoint, modifierFlags: [],
                                                        timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
                                                        eventNumber: count, clickCount: count, pressure: 1))
            view.mouseDown(with: event)
        }
        for count in [1, 2, 3, 1, 2] { try click(count, at: point) }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(field.editContext?.displayRow, 3)
        XCTAssertGreaterThan(input.selectedRange().length, 0)
        input.selectAll(nil)
        input.insertText("Changed", replacementRange: input.selectedRange())
        try click(1, at: point)
        XCTAssertTrue(view.activeTableCellField === field)
        let live = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 3, displayColumn: 1))
        let adjacent = NSPoint(x: live.cellFrame.midX, y: live.cellFrame.minY + live.cellScale - 0.75)
        let parent = try XCTUnwrap(view.superview)
        let recipient = view.hitTest(parent.convert(adjacent, from: view))
        XCTAssertTrue(recipient === view, "the active field's painted border must pass its neighbor's click to the grid")
        try click(2, at: adjacent)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(view.activeTableCellField?.editContext?.displayRow, 2)
        XCTAssertNotNil(view.blockImageGlyphDrawRect(forCarrierAt: 0))
        XCTAssertEqual(view.selectedRange().length, 0)
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "| Row 3 | Note 3 |", with: "| Row 3 | Changed |"))
        XCTAssertEqual(host.container.scrollView.contentView.bounds.origin, before)

        // Replay a deterministic mix of clicks across all cells, including
        // double/triple clicks arriving before the deferred editor installation.
        let saved = view.string
        var seed = UInt32(2026)
        for _ in 0..<36 {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let row = Int(seed % 8), column = Int((seed >> 8) % 2)
            let c = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: row, displayColumn: column))
            let point = NSPoint(x: c.cellFrame.midX, y: c.cellFrame.midY)
            for count in 1...Int((seed >> 16) % 3 + 1) { try click(count, at: point) }
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.activeTableCellField?.editContext?.displayRow, row)
            XCTAssertEqual(view.activeTableCellField?.editContext?.column, column)
            XCTAssertEqual(view.string, saved)
            XCTAssertEqual(host.container.scrollView.contentView.bounds.origin, before)
        }

        // A background selection (e.g. queued by the document view) must
        // never reveal the source underneath an installed cell editor.
        view.setSelectedRange((view.string as NSString).range(of: "Row 4"))
        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNotNil(view.blockImageGlyphDrawRect(forCarrierAt: 0))
        view.dismissTableCellEditor(commit: false)
        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNil(view.blockImageGlyphDrawRect(forCarrierAt: 0))

    }
}

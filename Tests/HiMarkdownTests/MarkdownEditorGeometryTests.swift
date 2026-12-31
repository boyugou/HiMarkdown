import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownEditorGeometryTests: XCTestCase {
    private func sourceRows(_ view: MarkdownTextView, in rect: NSRect? = nil) -> [(number: Int, baseline: CGFloat)] {
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        var rows: [(Int, CGFloat)] = []
        view
            .enumerateSourceLineNumbers(in: rect ?? view.bounds) { number, _, baseline in
                rows.append((number, baseline))
            }
        return rows
    }

    func testEmptyFencedCodeRowsKeepTheirNumberAndInsertionColumn() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            showsCodeBlockLineNumbers: true
        )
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
                func gutter() -> [(number: Int, baseline: CGFloat)] {
                    var rows: [(Int, CGFloat)] = []
                    view.enumerateCodeBlockLineNumbers(in: view.bounds) { style, _, baseline in
                        rows.append((style.lineNumber, baseline))
                    }
                    return rows
                }
                let rows = gutter()
                XCTAssertEqual(rows.map(\.number), Array(1...number))
                let emptyBaseline = try XCTUnwrap(rows.last?.baseline)
                view.insertText("x", replacementRange: NSRange(location: offset, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                XCTAssertEqual(emptyX, insertionColumn(), accuracy: 1, "empty and filled line \(number)")
                let filledBaseline = try XCTUnwrap(gutter().last?.baseline)
                XCTAssertEqual(emptyBaseline, filledBaseline, accuracy: 0.5, "first character moved the line number")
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
        let strip = second.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y).insetBy(
            dx: 0,
            dy: 2
        )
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

    func testTheStringIsCurrentAfterEveryKindOfEdit() {
        let storage = MarkdownTextStorage()
        func check(_ expected: String, line: UInt = #line) {
            XCTAssertEqual(storage.string, expected, line: line)
            XCTAssertEqual(
                storage.attributedSubstring(from: NSRange(location: 0, length: storage.length)).string,
                expected,
                line: line
            )
        }
        check("")
        storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "one 中文")
        check("one 中文")
        storage.replaceCharacters(in: NSRange(location: 0, length: 3), with: NSAttributedString(string: "two"))
        check("two 中文")
        storage.replaceCharacters(
            in: NSRange(location: 0, length: storage.length),
            with: NSAttributedString(string: "all")
        )
        check("all")
        storage.setRenderedContent(NSAttributedString(string: "caf\u{E9}"))
        check("caf\u{E9}")
        storage.setRenderedContent(NSAttributedString(string: "cafe\u{301}"))
        XCTAssertEqual(Array(storage.string.utf16), Array("cafe\u{301}".utf16))
    }

    func testReadingTheStringDoesNotCopyALongDocumentEachTime() {
        let storage = MarkdownTextStorage()
        storage.setRenderedContent(NSAttributedString(string: String(
            repeating: "A line of prose 中文\n",
            count: 100_000
        )))
        var samples = TypingSweep.Samples()
        samples.record("read text") { for _ in 0..<1000 { _ = storage.string } }
        XCTAssertLessThan(samples.cpu.first ?? .infinity, 250, samples.summary(label: "repeated reads"))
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
                    source.getLineStart(
                        nil,
                        end: &end,
                        contentsEnd: &contents,
                        for: NSRange(location: position, length: 0)
                    )
                    if contents < end { expected.append(end) }
                    position = end
                }
                XCTAssertEqual(storage.sourceLineStarts, expected)
            }
        }
    }

    func testReturnAfterTallTOCShowsTheEmptyLineBeforeTyping() async throws {
        try await assertReturnAfterTallTOC(settlesPaste: true)
    }

    func testAccessibilityReturnBeforeTheTOCPasteRendersShowsTheEmptyLine() async throws {
        try await assertReturnAfterTallTOC(settlesPaste: false)
    }

    func testScrollerStyleChangeWhileTypingAfterTallTOCKeepsTheWritingLine() async throws {
        try await assertReturnAfterTallTOC(settlesPaste: false, switchesScrollerStyle: true)
    }

    private func assertReturnAfterTallTOC(settlesPaste: Bool, switchesScrollerStyle: Bool = false) async throws {
        let editor = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 650, height: 360))
        let container = editor.container
        let view = container.textView
        if switchesScrollerStyle {
            container.scrollView.scrollerStyle = .overlay
            container.scrollView.autohidesScrollers = false
        }
        editor.window.layoutIfNeeded()
        let headings = (1...24).map { "## Section \($0)\n\nNotes about this section." }.joined(separator: "\n\n")
        let intro = "# Field notes\n\nIntroduction."
        var source = intro + "\n\n" + headings
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        view.setSelectedRange(NSRange(location: intro.utf16.count, length: 0))
        view.insertNewline(nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let directive = settlesPaste ? "[toc]" : "[toc] "
        board.setString(directive, forType: .string)
        XCTAssertTrue(view.pasteMarkdown(from: board))
        if settlesPaste {
            container.applyMarkdownRendering(preservingSelection: true)
            container.ensureFullDocumentLayout()
            await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
        } else {
            XCTAssertNotEqual(container.textVersion, container.lastRenderedTextVersion)
        }
        let clip = container.scrollView.contentView
        let insertion = (source as NSString).range(of: directive).upperBound
        XCTAssertEqual(view.selectedRange(), NSRange(location: insertion, length: 0))

        func caretRect() -> NSRect {
            let rect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            return view.convert(editor.window.convertFromScreen(rect), from: nil)
        }
        if settlesPaste {
            view.insertNewline(nil)
        } else {
            view.insertText("\n", replacementRange: view.selectedRange())
        }
        XCTAssertEqual(view.selectedRange(), NSRange(location: insertion + 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }

        let blank = caretRect()
        let blankViewport = clip.bounds
        XCTAssertGreaterThanOrEqual(blank.minY, blankViewport.minY - 1, "caret \(blank) viewport \(blankViewport)")
        XCTAssertLessThanOrEqual(blank.maxY, blankViewport.maxY + 1, "caret \(blank) viewport \(blankViewport)")
        XCTAssertGreaterThan(blank.height, 10)
        let rows = view.tableOfContentsRowDrawItems()
        let firstRow = try XCTUnwrap(rows.first)
        let lastBlankRow = try XCTUnwrap(rows.last)
        XCTAssertGreaterThan(lastBlankRow.rect.maxY - firstRow.rect.minY, blankViewport.height)
        XCTAssertTrue(blankViewport.intersects(lastBlankRow.rect), "keep the end of the directory in view")

        view.insertText("x", replacementRange: view.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(caretRect().midY - clip.bounds.minY, blank.midY - blankViewport.minY, accuracy: 2)
        if switchesScrollerStyle {
            XCTAssertEqual(container.scrollView.scrollerStyle, .overlay)
            container.scrollView.scrollerStyle = .legacy
            container.scrollView.tile()
            XCTAssertLessThan(clip.bounds.width, blankViewport.width)
            XCTAssertEqual(caretRect().midY - clip.bounds.minY, blank.midY - blankViewport.minY, accuracy: 2)
        }
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
        XCTAssertTrue(source.contains(directive + "\nx"), source.prefix(130).description)
        let lastTypedRow = try XCTUnwrap(view.tableOfContentsRowDrawItems().last)
        XCTAssertEqual(
            lastTypedRow.rect.minY - clip.bounds.minY,
            lastBlankRow.rect.minY - blankViewport.minY,
            accuracy: 2
        )
        XCTAssertEqual(caretRect().midY - clip.bounds.minY, blank.midY - blankViewport.minY, accuracy: 2)
    }

    func testReturnLeavingATerminalTOCUsesBodyGeometry() async throws {
        for newline in ["\n", "\r\n"] {
            try await assertReturnLeavingATerminalTOC(newline: newline)
        }
    }

    func testScrollerStyleReflowKeepsTheSameSourceLineInView() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let scroll = container.scrollView
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = false
        let letterSize = ("W" as NSString).size(withAttributes: container.renderer.bodyTypingAttributes).width
        let padding = try XCTUnwrap(view.textContainer).lineFragmentPadding * 2
        let word = String(repeating: "W", count: 22)
        let size = NSSize(width: letterSize * 22 + padding + 8 + 2 * view.textContainerInset.width, height: 260)
        host.window.setContentSize(size)
        host.window.layoutIfNeeded()
        let intro = String(repeating: word + "\n\n", count: 32)
        let range = NSRange(location: intro.utf16.count, length: 1)
        container.updateText(intro + "Writing target.\n\nAfterward.")
        container.finalizeDeferredWidthTracking()
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
        container.ensureFullDocumentLayout()
        view.setSelectedRange(NSRange(location: range.location, length: 0))
        let firstFrame = try XCTUnwrap(view.glyphRect(forCharacterRange: range))
        let beforeWidth = container.currentTextColumnWidth()
        view.scrollRangeToVisible(range)
        let beforeY = firstFrame.minY - scroll.contentView.bounds.minY
        XCTAssertTrue(scroll.contentView.bounds.intersects(firstFrame))

        scroll.scrollerStyle = .legacy
        scroll.tile()
        container.applyMarkdownRendering(preservingSelection: true)
        let afterWidth = container.currentTextColumnWidth()
        XCTAssertLessThan(afterWidth, beforeWidth)
        let lastFrame = try XCTUnwrap(view.glyphRect(forCharacterRange: range))
        XCTAssertGreaterThan(lastFrame.minY - firstFrame.minY, scroll.contentView.bounds.height)
        XCTAssertEqual(lastFrame.minY - scroll.contentView.bounds.minY, beforeY, accuracy: 2)
    }

    func testTOCReturnAndBackspacePreserveTheDirectiveLineEndings() {
        let cases = [
            ("", "\r\n", "# Field notes"),
            ("# Field notes\r", "\n", "Following"),
            ("# Field notes\r", "\n", "")
        ]
        for (intro, newline, tail) in cases {
            let editor = makeMarkdownTextViewFocusedEditor()
            let container = editor.container
            let source = intro + "[toc] " + newline + tail
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            let view = container.textView
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            container.updateText(source)
            let end = (intro + "[toc] ").utf16.count
            // Match the raw position left by inserting a directive, before
            // ordinary selection navigation skips the rendered block.
            container.withStructuredEdit { view.setSelectedRange(NSRange(location: end, length: 0)) }
            XCTAssertEqual(view.selectedRange().location, end)
            view.insertNewline(nil)
            XCTAssertEqual(view.string, intro + "[toc] " + newline + newline + tail)
            XCTAssertEqual(view.selectedRange().location, end + newline.utf16.count)
            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), NSRange(location: end, length: 0))
        }
    }

    private func assertReturnLeavingATerminalTOC(newline: String) async throws {
        let editor = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 650, height: 310))
        let container = editor.container
        let view = container.textView
        editor.window.layoutIfNeeded()
        let headings = (1...24).map { "## Section \($0)" }.joined(separator: newline + newline)
        let source = headings + newline + newline + "[toc]"
        container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.ensureFullDocumentLayout()
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }

        func caretRect() -> NSRect {
            let rect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            return view.convert(editor.window.convertFromScreen(rect), from: nil)
        }
        view.insertNewline(nil)
        XCTAssertEqual(view.string, source + newline)
        XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
        await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }

        let blank = caretRect()
        let viewport = container.scrollView.contentView.bounds
        let last = try XCTUnwrap(view.tableOfContentsRowDrawItems().last)
        XCTAssertGreaterThan(blank.height, 10, "the terminal empty line should use the body font")
        XCTAssertGreaterThanOrEqual(blank.minY, viewport.minY - 1)
        XCTAssertLessThanOrEqual(blank.maxY, viewport.maxY + 1)
        XCTAssertTrue(viewport.intersects(last.rect))

        view.insertText("x", replacementRange: view.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)
        let typedViewport = container.scrollView.contentView.bounds
        let typedLast = try XCTUnwrap(view.tableOfContentsRowDrawItems().last)
        XCTAssertEqual(typedLast.rect.minY - typedViewport.minY, last.rect.minY - viewport.minY, accuracy: 2)
        XCTAssertEqual(caretRect().midY - typedViewport.minY, blank.midY - viewport.minY, accuracy: 2)
    }

    func testNativeCaretAcrossLongTOCStaysTextSizedIncludingAtEOF() throws {
        let headings = (1...28).map { "## Section \($0)" }.joined(separator: "\n\n")
        for source in ["[toc]\n\n" + headings, headings + "\n\n[toc]"] {
            let editor = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 700, height: 3200))
            let view = editor.container.textView
            editor.window.orderFront(nil)
            defer { editor.window.orderOut(nil) }
            editor.window.layoutIfNeeded()
            editor.container.updateText(source)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            let lm = try XCTUnwrap(view.layoutManager)
            lm.delegate = editor.container.spellCheckLayoutDelegate
            lm.ensureLayout(for: try XCTUnwrap(view.textContainer))
            let directive = (source as NSString).range(of: "[toc]")
            let line = lm.lineFragmentRect(
                forGlyphAt: lm.glyphIndexForCharacter(at: directive.location),
                effectiveRange: nil
            )
            XCTAssertGreaterThan(line.height, 600)
            let rows = view.tableOfContentsRowDrawItems()
            XCTAssertEqual(rows.count, 28)
            let last = try XCTUnwrap(rows.last)
            XCTAssertEqual(
                view.tableOfContentsHeadingLocation(forClickAt: NSPoint(x: last.rect.midX, y: last.rect.midY)),
                last.row.entry.sourceLocation
            )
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
            XCTAssertEqual(
                view.selectedRange().length,
                0,
                "the grid must not remain highlighted behind the cell editor"
            )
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
        XCTAssertFalse(view.hasCurrentRenderedSource)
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
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: windowPoint,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: host.window.windowNumber,
                context: nil,
                eventNumber: count,
                clickCount: count,
                pressure: 1
            ))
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
        XCTAssertTrue(
            recipient === view,
            "the active field's painted border must pass its neighbor's click to the grid"
        )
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

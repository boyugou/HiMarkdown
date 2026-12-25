import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownTableCellMultilineTests: XCTestCase {
    private let detail = "Readable notes keep ordinary words together in narrow columns. 中文内容也应自然换行。 Long content stays visible while editing."

    private func editor(width: CGFloat = 390) throws -> (MarkdownEditorController, TableCellField) {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: width, height: 700)
        controller.source = "| Name | Value |\n| --- | ---: |\n| \(detail) | 1 |\n\nAfter."
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        return (controller, try XCTUnwrap(controller.activeCellField))
    }

    func testRepeatedAppendsPreserveDraftAndSelection() throws {
        let (controller, field) = try editor()
        let original = controller.source
        field.text = "Draft"
        field.selectedRange = NSRange(location: 2, length: 2)
        try controller.appendDocumentSuffix("\nOne")
        try controller.appendDocumentSuffix("\n二")
        XCTAssertIdentical(controller.activeCellField, field)
        XCTAssertEqual(field.selectedRange, NSRange(location: 2, length: 2))
        controller.commitPendingInput()
        XCTAssertEqual(controller.source, original.replacingOccurrences(of: detail, with: "Draft") + "\nOne\n二")
    }

    func testAppendCannotReviveCellOffsetsAfterAnUnrelatedEdit() throws {
        let (controller, field) = try editor()
        field.text = "Stale draft"
        let original = controller.source
        controller.textView.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "Prefix\n")
        XCTAssertThrowsError(try controller.appendDocumentSuffix("\nNew"))
        controller.commitPendingInput()
        XCTAssertEqual(controller.source, "Prefix\n" + original)
    }

    func testWrappedCellUsesMultipleNativeTextLines() throws {
        let (_, field) = try editor()
        let input = try XCTUnwrap((field as UIView) as? UITextView, "wrapped cells need a multiline native editor")
        input.layoutIfNeeded()
        input.layoutManager.ensureLayout(for: input.textContainer)
        var lines = 0
        input.layoutManager.enumerateLineFragments(forGlyphRange: NSRange(
            location: 0,
            length: input.layoutManager.numberOfGlyphs
        )) { _, _, _, _, _ in lines += 1 }
        XCTAssertGreaterThan(lines, 2)
        XCTAssertEqual(input.text, detail)
    }

    func testPastedCellOpensWithTwoEditableLinesAndCommitsIntoOneRow() throws {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        UIPasteboard.general.string = "Name\tNotes\nA\t\"第一行\nsecond\""
        controller.textView.paste(nil)
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: true)
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(field.text, "第一行\nsecond")
        field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
        XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: .shift))
        field.insertText("third")
        XCTAssertEqual(field.text, "第一行\nsecond\nthird")
        field.onCommit?(field, .done)
        XCTAssertTrue(controller.source.contains("| A | 第一行<br>second<br>third |"))
    }

    func testNarrowCellUsesTheDisplayedGridFontSize() throws {
        let (controller, field) = try editor(width: 240)
        let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(forCarrierAt: 0))
        let nativeWidth = try XCTUnwrap(controller.textView.tableGlyphNativeWidth(forCarrierAt: 0))
        let font = try XCTUnwrap(controller.styledTableCell("Plain", isHeader: false).attribute(
            .font,
            at: 0,
            effectiveRange: nil
        ) as? UIFont)
        XCTAssertLessThan(frame.width / nativeWidth, 0.9)
        XCTAssertEqual(try XCTUnwrap(field.font).pointSize, font.pointSize * frame.width / nativeWidth, accuracy: 0.01)
    }

    func testPlainCellKeepsTheGridLineBreaksAndVerticalOrigin() throws {
        let (controller, field) = try editor()
        let context = try XCTUnwrap(field.context)
        field.layoutIfNeeded()
        let styled = MarkdownTableGridLayout.wrappedCell(
            controller.styledTableCell(detail, isHeader: false),
            alignment: .left
        )
        let storage = NSTextStorage(attributedString: styled)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(
            width: (context.cellRect.width - 2 * context.horizontalPadding) / context.scale,
            height: 100_000
        ))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        func lineStarts(_ manager: NSLayoutManager, _ container: NSTextContainer) -> [Int] {
            manager.ensureLayout(for: container)
            var result: [Int] = []
            manager.enumerateLineFragments(forGlyphRange: NSRange(
                location: 0,
                length: manager.numberOfGlyphs
            )) { _, _, _, range, _ in
                result.append(manager.characterIndexForGlyph(at: range.location))
            }
            return result
        }
        XCTAssertEqual(lineStarts(field.layoutManager, field.textContainer), lineStarts(manager, container))
        let gridOrigin = context.cellRect
            .minY + (context.cellRect.height - manager.usedRect(for: container).height * context.scale) / 2
        XCTAssertEqual(field.frame.minY + field.textContainerInset.top, gridOrigin, accuracy: 0.5)
    }

    func testShortTextCentersInATallRowAndALongDraftGrowsOverTheRowsBelow() throws {
        let (controller, _) = try editor()
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        field.layoutIfNeeded()
        let height = field.layoutManager.usedRect(for: field.textContainer).height
        XCTAssertEqual(field.textContainerInset.top, (field.bounds.height - height) / 2, accuracy: 0.5)
        let cell = field.frame
        func type(_ text: String) {
            field.text = text
            field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
            field.setNeedsLayout()
            field.layoutIfNeeded()
            field.scrollRangeToVisible(field.selectedRange)
        }

        type(String(repeating: "Six words of a longer draft. ", count: 3))
        XCTAssertEqual(field.frame.origin, cell.origin)
        XCTAssertEqual(field.frame.width, cell.width)
        XCTAssertGreaterThan(field.frame.height, cell.height, "the whole draft is readable")
        XCTAssertLessThanOrEqual(field.contentSize.height, field.bounds.height + 0.5)
        XCTAssertEqual(field.contentOffset.y, 0)
        XCTAssertEqual(field.textContainerInset.top, field.minimumVerticalInset, accuracy: 1)

        type(String(repeating: detail, count: 40))
        XCTAssertLessThanOrEqual(field.frame.height, controller.textView.bounds.height)
        XCTAssertGreaterThan(field.contentSize.height, field.bounds.height)
        XCTAssertGreaterThan(field.contentOffset.y, 0, "a draft taller than the screen scrolls")

        type("4")
        XCTAssertEqual(field.frame.height, cell.height, accuracy: 0.5)
    }

    func testCaretOfAGrowingDraftStaysAboveTheKeyboard() throws {
        let controller = MarkdownEditorController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.textView.frame = window.bounds
        let more = String(repeating: "\nMore.\n", count: 30)
        controller.source = "\(more)\n| Name | Value |\n| --- | --- |\n| Crabs | 1 |\n\(more)"
        controller.textView.contentInset.bottom = 400
        controller.applyRendering(preservingSelection: false)
        let table = (controller.source as NSString).range(of: "| Name").location
        controller.textView.scrollRangeToVisible(NSRange(location: table, length: 0))
        controller.textView.layoutIfNeeded()
        let context = try XCTUnwrap(controller.tableCellContext(
            carrierLocation: table,
            displayRow: 1,
            displayColumn: 1
        ))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertTrue(field.isFirstResponder)
        for _ in 0..<30 {
            field.insertText("Six words of a longer draft. ")
            for _ in 0..<4 { field.layoutIfNeeded() }
            let end = try XCTUnwrap(field.selectedTextRange?.end)
            let caret = field.convert(field.caretRect(for: end), to: controller.textView)
            let viewport = controller.textView.bounds.inset(by: controller.textView.adjustedContentInset)
            XCTAssertGreaterThanOrEqual(caret.minY, viewport.minY - 0.5)
            XCTAssertLessThanOrEqual(caret.maxY, viewport.maxY + 0.5)
        }
        XCTAssertGreaterThan(field.contentSize.height, field.bounds.height, "the draft became taller than the screen")
    }

    func testTallCellFitsAboveTheKeyboardAndRetainsItsDraftOnResize() throws {
        let (controller, _) = try editor()
        controller.source = "| Name | Value |\n| --- | ---: |\n| \(String(repeating: detail, count: 12)) | 1 |\n\nAfter."
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(
            x: context.cellRect.minX + 10,
            y: context.cellRect.minY + 10
        )))
        let field = try XCTUnwrap(controller.activeCellField)
        field.insertText(" draft")
        let draft = field.text
        let selection = field.selectedRange
        let frozenSource = controller.source
        controller.textView.contentInset.bottom = 320
        controller.updateActiveCellEditorViewport()
        field.layoutIfNeeded()
        let viewport = controller.textView.bounds.inset(by: controller.textView.adjustedContentInset)
        XCTAssertGreaterThan(context.cellRect.height, viewport.height)
        XCTAssertTrue(viewport.contains(field.frame), "the editor must fit above the keyboard")
        let maskFrame = field.readingMask.frame
        let expectedMask = context.cellRect.insetBy(dx: 1, dy: 1)
        for (actual, expected) in zip(
            [maskFrame.minX, maskFrame.minY, maskFrame.width, maskFrame.height],
            [expectedMask.minX, expectedMask.minY, expectedMask.width, expectedMask.height]
        ) {
            XCTAssertEqual(actual, expected, accuracy: 0.01)
        }
        XCTAssertTrue(field.readingMask.superview === controller.textView)
        XCTAssertGreaterThan(
            field.readingMask.frame.height,
            field.frame.height,
            "conceal the frozen text below the scrolling editor"
        )
        XCTAssertEqual(field.text, draft)
        let portraitWidth = field.frame.width
        controller.textView.frame.size = CGSize(width: 620, height: 400)
        controller.textView.contentInset.bottom = 160
        controller.textView.layoutIfNeeded()
        field.layoutIfNeeded()
        XCTAssertEqual(field.text, draft)
        XCTAssertGreaterThan(
            field.frame.width,
            portraitWidth + 100,
            "the grid reflows to the wider viewport while keeping the draft"
        )
        XCTAssertEqual(field.selectedRange, selection)
        XCTAssertEqual(controller.source, frozenSource)
        XCTAssertLessThanOrEqual(
            field.frame.height,
            controller.textView.bounds.height - controller.textView.adjustedContentInset.bottom
        )
        XCTAssertNotNil(controller.activeCellField)
    }

    func testEmptyCellsKeepRoomForTheirCaret() throws {
        let (controller, _) = try editor()
        controller.source = "| Name | Value |\n| --- | ---: |\n| | |\n\nAfter."
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        field.layoutIfNeeded()
        let caret = field.caretRect(for: field.endOfDocument)
        XCTAssertGreaterThanOrEqual(field.bounds.height, try XCTUnwrap(field.font).lineHeight)
        XCTAssertGreaterThanOrEqual(caret.minY, field.bounds.minY)
        XCTAssertLessThanOrEqual(caret.maxY, field.bounds.maxY + 0.5)
    }

    func testTouchReturnKeepsTheDraftAndDoneCreatesOneDocumentUndo() async throws {
        let controller = MarkdownEditorController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        controller.textView.frame = window.bounds
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |\n\nAfter."
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(field.returnKeyType, .default)
        let acceptsReturn = field.delegate?.textView?(
            field,
            shouldChangeTextIn: field.selectedRange,
            replacementText: "\n"
        ) ?? true
        XCTAssertTrue(acceptsReturn)
        guard acceptsReturn else { return }
        XCTAssertTrue(field.isFirstResponder)
        for _ in 0..<3 {
            field.insertText("\n")
            field.layoutIfNeeded()
            await Task.yield()
            field.layoutIfNeeded()
            let caret = field.caretRect(for: field.endOfDocument)
            XCTAssertGreaterThanOrEqual(caret.minY, field.bounds.minY - 0.5)
            XCTAssertLessThanOrEqual(caret.maxY, field.bounds.maxY + 0.5)
        }
        field.setContentOffset(.zero, animated: false)
        field.setNeedsLayout()
        field.layoutIfNeeded()
        XCTAssertEqual(field.contentOffset.y, 0, "reading earlier lines keeps the scroll position until the next edit")
        field.insertText("路线")
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertEqual(controller.source, source)
        controller.commitActiveCellEditor()
        let saved = source.replacingOccurrences(of: "Alpha", with: "Alpha<br><br><br>路线")
        XCTAssertEqual(controller.source, saved)
        let undo = try XCTUnwrap(controller.textView.undoManager)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(controller.source, source)
        undo.redo()
        XCTAssertEqual(controller.source, saved)
    }

    func testSwitchingCellsAfterAddingLinesKeepsTheTappedRowAndTable() throws {
        let first = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |\n| Next | Safe |"
        let second = "| Label | Value |\n| --- | --- |\n| Other | Keep |"
        let source = first + "\n\n" + second + "\n\nAfter."
        for carrier in [0, (first + "\n\n").utf16.count] {
            let controller = MarkdownEditorController()
            controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
            controller.source = source
            controller.textView.layoutIfNeeded()
            controller.applyRendering(preservingSelection: false)
            let start = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
            XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: start.cellRect.midX, y: start.cellRect.midY)))
            let target = try XCTUnwrap(controller.tableCellContext(
                carrierLocation: carrier,
                displayRow: carrier == 0
                    ? 2
                    : 1,
                displayColumn: 0
            ))
            let draft = "Alpha\n路线\n第三行\nfourth\nfifth"
            controller.activeCellField?.text = draft
            XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: target.cellRect.midX, y: target.cellRect.midY)))
            let opened = try XCTUnwrap(controller.activeCellField?.context)
            XCTAssertEqual(opened.displayText, target.displayText)
            let saved = source.replacingOccurrences(
                of: "Alpha",
                with: draft.replacingOccurrences(of: "\n", with: "<br>")
            )
            XCTAssertEqual(controller.source, saved)
            let updatedCarrier = carrier == 0 ? 0 : (saved as NSString).range(of: second).location
            let updated = try XCTUnwrap(controller.tableCellContext(
                carrierLocation: updatedCarrier,
                displayRow: target.displayRow,
                displayColumn: target.displayColumn
            ))
            XCTAssertEqual(opened.cellRect, updated.cellRect)
        }
    }

    func testNavigatingThenReplacingTheDocumentLeavesTheNewTableClosed() async throws {
        let (controller, field) = try editor()
        field.insertText(" edited")
        controller.navigateActiveCellEditor(forward: true)
        let incoming = "| Header | Second |\n| --- | --- |\n| Different | Document |"
        controller.source = incoming
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertNil(controller.activeCellField)
        XCTAssertFalse(controller.textView.subviews.contains { $0 is TableCellField })
        XCTAssertEqual(controller.source, incoming)
    }

    func testRapidTabAndBacktabKeepTheDraftAndIgnoreDismissedFieldActions() throws {
        let (controller, field) = try editor()
        let original = controller.source
        field.text = "路线\nA | B"
        XCTAssertFalse(field.handleCellKey(.keyboardTab, modifiers: .command))
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertTrue(field.handleCellKey(.keyboardTab, modifiers: []))
        let second = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(second.text, "1")
        let saved = original.replacingOccurrences(of: detail, with: "路线<br>A \\| B")
        XCTAssertEqual(controller.source, saved)
        field.onNavigate?(true)
        field.onCancel?()
        XCTAssertTrue(controller.activeCellField === second)
        XCTAssertTrue(second.handleCellKey(.keyboardTab, modifiers: .shift))
        XCTAssertEqual(controller.activeCellField?.text, "路线\nA | B")
        controller.commitPendingInput()
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, saved)
    }

    func testExplicitNextAcceptsMarkedTextAndUndoRestoresTheOriginalCell() throws {
        let (controller, field) = try editor()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        XCTAssertTrue(field.becomeFirstResponder())
        let original = controller.source
        var changes = 0
        controller.onSourceChange = { _ in changes += 1 }
        let composed = (detail as NSString).replacingCharacters(in: field.selectedRange, with: "中文")
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        try EditingControlSupport.press("table-cell.next", for: field)
        XCTAssertEqual(controller.activeCellField?.text, "1")
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(controller.source, original.replacingOccurrences(of: detail, with: composed))
        controller.commitPendingInput()
        let undo = try XCTUnwrap(controller.textView.undoManager)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(controller.source, original)
    }

    func testNavigationAppendsOneEditableRowAcrossTableStyles() throws {
        for (prefix, lastRow) in [("| A | B |\n| --- | --- |", 0),
                                  ("| --- | --- |\n| A | B |", 0),
                                  ("A | B\n--- | ---\nC | D", 1)] {
            let controller = MarkdownEditorController()
            controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
            let suffix = "\n\nFollowing paragraph."
            controller.source = prefix + suffix
            controller.textView.layoutIfNeeded()
            controller.applyRendering(preservingSelection: false)
            let cell = try XCTUnwrap(
                controller.tableCellContext(carrierLocation: 0, displayRow: lastRow, displayColumn: 1),
                prefix
            )
            XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY)))
            controller.navigateActiveCellEditor(forward: true)
            let newField = try XCTUnwrap(controller.activeCellField, prefix)
            XCTAssertEqual(newField.context?.displayRow, lastRow + 1)
            XCTAssertEqual(newField.context?.displayColumn, 0)
            XCTAssertEqual(newField.text, "")
            newField.insertText("new")
            controller.commitActiveCellEditor()
            XCTAssertTrue(controller.source.hasSuffix(suffix))
            let saved = try XCTUnwrap(controller.tableCellContext(
                carrierLocation: 0,
                displayRow: lastRow + 1,
                displayColumn: 0
            ))
            XCTAssertEqual(saved.displayText, "new")
            XCTAssertEqual(saved.displayRowCount, lastRow + 2)
        }
    }

    func testDocumentKeyboardCommandsStandDownWhileCellHasFocus() throws {
        let (controller, field) = try editor()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; controller.cancelActiveCellEditor() }
        XCTAssertTrue(field.becomeFirstResponder())
        XCTAssertNil(
            controller.textView.keyCommands,
            "document shortcuts cannot format the caret behind the active cell"
        )
        controller.cancelActiveCellEditor()
        XCTAssertNotNil(controller.textView.keyCommands)
    }

    func testCompositionOwnsReturnAndTabUntilCommitted() throws {
        let (controller, field) = try editor()
        let before = controller.source
        let composed = (detail as NSString).replacingCharacters(in: field.selectedRange, with: "中文")
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        XCTAssertFalse(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
        controller.navigateActiveCellEditor(forward: true)
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertEqual(controller.source, before)
        controller.textView.frame.size.width = 320
        controller.textView.layoutIfNeeded()
        XCTAssertNotNil(field.markedTextRange, "viewport changes cannot discard composition")
        field.unmarkText()
        XCTAssertNil(field.markedTextRange)
        XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, before.replacingOccurrences(of: detail, with: composed))
    }

    func testDoneCommitsMarkedCompositionExactlyOnce() throws {
        let (controller, field) = try editor()
        let before = controller.source
        var changes = 0
        controller.onSourceChange = { _ in changes += 1 }
        let composed = (detail as NSString).replacingCharacters(in: field.selectedRange, with: "中文")
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        field.onCommit?(field, .done)
        XCTAssertNil(controller.activeCellField)
        XCTAssertNil(field.readingMask.superview)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(
            Array(controller.source.utf8),
            Array(before.replacingOccurrences(of: detail, with: composed).utf8)
        )
    }

    func testCancelDiscardsMarkedComposition() throws {
        let (controller, field) = try editor()
        let before = Array(controller.source.utf8)
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        field.onCancel?()
        XCTAssertNil(controller.activeCellField)
        XCTAssertNil(field.readingMask.superview)
        XCTAssertEqual(Array(controller.source.utf8), before)
    }

    func testHardwareTabAndEscapeLeaveCompositionToTheInputMethod() throws {
        let (controller, field) = try editor()
        let before = controller.source
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertFalse(field.handleCellKey(.keyboardTab, modifiers: []))
        XCTAssertFalse(field.handleCellKey(.keyboardEscape, modifiers: []))
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertNotNil(field.markedTextRange)
        XCTAssertEqual(controller.source, before)
        field.unmarkText()
        XCTAssertTrue(field.handleCellKey(.keyboardEscape, modifiers: []))
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, before)
    }

    /// Behind a typed word, the system takes Escape for its suggestions unless a command comes first.
    func testEscapeCancelsBeforeTheSystemUsesItForItsSuggestions() throws {
        let (controller, field) = try editor()
        let before = controller.source
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNil(field.keyCommands, "while a word is composed, the input method needs Escape")
        field.unmarkText()
        let escape = try XCTUnwrap(field.keyCommands?.first { $0.input == UIKeyCommand.inputEscape })
        XCTAssertTrue(escape.wantsPriorityOverSystemBehavior)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(escape.action), to: field, from: escape, for: nil))
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, before)
    }

    func testPastedLinesAndPipesCommitAsOneCellWithoutChangingOtherRows() throws {
        let (controller, field) = try editor()
        let before = controller.source
        field.selectedRange = NSRange(location: 0, length: field.text.utf16.count)
        field.insertText("First\nsecond | third")
        controller.commitActiveCellEditor()
        XCTAssertEqual(
            Array(controller.source.utf8),
            Array(before.replacingOccurrences(of: detail, with: "First<br>second \\| third").utf8)
        )
    }

    func testNativeCellTypingBenchmark() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let (controller, field) = try editor()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        field.becomeFirstResponder()
        defer { window.isHidden = true; controller.cancelActiveCellEditor() }
        let batch = {
            for _ in 0..<100 {
                field.insertText("x")
                field.layoutIfNeeded()
                field.deleteBackward()
                field.layoutIfNeeded()
            }
        }
        batch()
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()], options: options, block: batch)
        XCTAssertEqual(field.text, detail)
    }
}

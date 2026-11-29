import XCTest
import MarkdownRender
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

    func testWrappedCellUsesMultipleNativeTextLines() throws {
        let (_, field) = try editor()
        let input = try XCTUnwrap((field as UIView) as? UITextView, "wrapped cells need a multiline native editor")
        input.layoutIfNeeded()
        input.layoutManager.ensureLayout(for: input.textContainer)
        var lines = 0
        input.layoutManager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: input.layoutManager.numberOfGlyphs)) { _, _, _, _, _ in lines += 1 }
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
        let command = try XCTUnwrap(field.keyCommands?.first { $0.input == "\r" && $0.modifierFlags == .shift })
        field.perform(command.action)
        field.insertText("third")
        XCTAssertEqual(field.text, "第一行\nsecond\nthird")
        field.onCommit?(field)
        XCTAssertTrue(controller.source.contains("| A | 第一行<br>second<br>third |"))
    }

    func testNarrowCellUsesTheDisplayedGridFontSize() throws {
        let (controller, field) = try editor(width: 240)
        let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(forCarrierAt: 0))
        let nativeWidth = try XCTUnwrap(controller.textView.tableGlyphNativeWidth(forCarrierAt: 0))
        let font = try XCTUnwrap(controller.styledTableCell("Plain", isHeader: false).attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertLessThan(frame.width / nativeWidth, 0.9)
        XCTAssertEqual(try XCTUnwrap(field.font).pointSize, font.pointSize * frame.width / nativeWidth, accuracy: 0.01)
    }

    func testPlainCellKeepsTheGridLineBreaksAndVerticalOrigin() throws {
        let (controller, field) = try editor()
        let context = try XCTUnwrap(field.context)
        field.layoutIfNeeded()
        let styled = MarkdownTableGridLayout.wrappedCell(controller.styledTableCell(detail, isHeader: false), alignment: .left)
        let storage = NSTextStorage(attributedString: styled)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: (context.cellRect.width - 2 * context.horizontalPadding) / context.scale, height: 100_000))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        func lineStarts(_ manager: NSLayoutManager, _ container: NSTextContainer) -> [Int] {
            manager.ensureLayout(for: container)
            var result: [Int] = []
            manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { _, _, _, range, _ in
                result.append(manager.characterIndexForGlyph(at: range.location))
            }
            return result
        }
        XCTAssertEqual(lineStarts(field.layoutManager, field.textContainer), lineStarts(manager, container))
        let gridOrigin = context.cellRect.minY + (context.cellRect.height - manager.usedRect(for: container).height * context.scale) / 2
        XCTAssertEqual(field.frame.minY + field.textContainerInset.top, gridOrigin, accuracy: 0.5)
    }

    func testShortTextCentersInATallRowAndOverflowScrollsInsideTheCell() throws {
        let (controller, _) = try editor()
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        field.layoutIfNeeded()
        let height = field.layoutManager.usedRect(for: field.textContainer).height
        XCTAssertEqual(field.textContainerInset.top, (field.bounds.height - height) / 2, accuracy: 0.5)
        let originalFrame = field.frame
        field.text = String(repeating: detail, count: 5)
        field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
        field.setNeedsLayout()
        field.layoutIfNeeded()
        field.scrollRangeToVisible(field.selectedRange)
        XCTAssertEqual(field.frame, originalFrame, "typing cannot cover the adjacent row")
        XCTAssertGreaterThan(field.contentSize.height, field.bounds.height)
        XCTAssertGreaterThan(field.contentOffset.y, 0)
        XCTAssertEqual(field.textContainerInset.top, field.minimumVerticalInset, accuracy: 0.01)
    }

    func testTallCellFitsAboveTheKeyboardAndRetainsItsDraftOnResize() throws {
        let (controller, _) = try editor()
        controller.source = "| Name | Value |\n| --- | ---: |\n| \(String(repeating: detail, count: 12)) | 1 |\n\nAfter."
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.minX + 10, y: context.cellRect.minY + 10)))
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
        for (actual, expected) in zip([maskFrame.minX, maskFrame.minY, maskFrame.width, maskFrame.height],
                                      [expectedMask.minX, expectedMask.minY, expectedMask.width, expectedMask.height]) {
            XCTAssertEqual(actual, expected, accuracy: 0.01)
        }
        XCTAssertTrue(field.readingMask.superview === controller.textView)
        XCTAssertGreaterThan(field.readingMask.frame.height, field.frame.height, "conceal the frozen text below the scrolling editor")
        XCTAssertEqual(field.text, draft)
        let portraitWidth = field.frame.width
        controller.textView.frame.size = CGSize(width: 620, height: 400)
        controller.textView.contentInset.bottom = 160
        controller.textView.layoutIfNeeded()
        field.layoutIfNeeded()
        XCTAssertEqual(field.text, draft)
        XCTAssertGreaterThan(field.frame.width, portraitWidth + 100, "the grid reflows to the wider viewport while keeping the draft")
        XCTAssertEqual(field.selectedRange, selection)
        XCTAssertEqual(controller.source, frozenSource)
        XCTAssertLessThanOrEqual(field.frame.height, controller.textView.bounds.height - controller.textView.adjustedContentInset.bottom)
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
        let acceptsReturn = field.delegate?.textView?(field, shouldChangeTextIn: field.selectedRange, replacementText: "\n") ?? true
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
            let target = try XCTUnwrap(controller.tableCellContext(carrierLocation: carrier, displayRow: carrier == 0 ? 2 : 1, displayColumn: 0))
            let draft = "Alpha\n路线\n第三行\nfourth\nfifth"
            controller.activeCellField?.text = draft
            XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: target.cellRect.midX, y: target.cellRect.midY)))
            let opened = try XCTUnwrap(controller.activeCellField?.context)
            XCTAssertEqual(opened.displayText, target.displayText)
            let saved = source.replacingOccurrences(of: "Alpha", with: draft.replacingOccurrences(of: "\n", with: "<br>"))
            XCTAssertEqual(controller.source, saved)
            let updatedCarrier = carrier == 0 ? 0 : (saved as NSString).range(of: second).location
            let updated = try XCTUnwrap(controller.tableCellContext(carrierLocation: updatedCarrier, displayRow: target.displayRow, displayColumn: target.displayColumn))
            XCTAssertEqual(opened.cellRect, updated.cellRect)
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
        XCTAssertNil(controller.textView.keyCommands, "document shortcuts cannot format the caret behind the active cell")
        controller.cancelActiveCellEditor()
        XCTAssertNotNil(controller.textView.keyCommands)
    }

    func testCompositionOwnsReturnAndTabUntilCommitted() throws {
        let (controller, field) = try editor()
        let before = controller.source
        let commit = try XCTUnwrap(field.keyCommands?.first { $0.input == "\r" && $0.modifierFlags.isEmpty })
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        _ = field.perform(commit.action)
        controller.navigateActiveCellEditor(forward: true)
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertEqual(controller.source, before)
        controller.textView.frame.size.width = 320
        controller.textView.layoutIfNeeded()
        XCTAssertNotNil(field.markedTextRange, "viewport changes cannot discard composition")
        field.unmarkText()
        XCTAssertNil(field.markedTextRange)
        _ = field.perform(commit.action)
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, before.replacingOccurrences(of: detail, with: detail + "中文"))
    }

    func testDoneCommitsMarkedCompositionExactlyOnce() throws {
        let (controller, field) = try editor()
        let before = controller.source
        var changes = 0
        controller.onSourceChange = { _ in changes += 1 }
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        field.onCommit?(field)
        XCTAssertNil(controller.activeCellField)
        XCTAssertNil(field.readingMask.superview)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(Array(controller.source.utf8), Array(before.replacingOccurrences(of: detail, with: detail + "中文").utf8))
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

    func testCachedHardwareCommandsLeaveCompositionToTheInputMethod() throws {
        let (controller, field) = try editor()
        let commands = try XCTUnwrap(field.keyCommands)
        let tab = try XCTUnwrap(commands.first { $0.input == "\t" })
        let escape = try XCTUnwrap(commands.first { $0.input == UIKeyCommand.inputEscape })
        let before = controller.source
        field.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        _ = field.perform(tab.action)
        _ = field.perform(escape.action)
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertNotNil(field.markedTextRange)
        XCTAssertEqual(controller.source, before)
        field.unmarkText()
        _ = field.perform(escape.action)
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, before)
    }

    func testPastedLinesAndPipesCommitAsOneCellWithoutChangingOtherRows() throws {
        let (controller, field) = try editor()
        let before = controller.source
        field.selectedRange = NSRange(location: 0, length: field.text.utf16.count)
        field.insertText("First\nsecond | third")
        controller.commitActiveCellEditor()
        XCTAssertEqual(Array(controller.source.utf8), Array(before.replacingOccurrences(of: detail, with: "First<br>second \\| third").utf8))
    }

    func testNativeCellTypingBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1", "benchmarks are opt-in")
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

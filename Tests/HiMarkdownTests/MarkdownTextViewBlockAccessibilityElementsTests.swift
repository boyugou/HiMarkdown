import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Frozen block glyphs — table grids and math/diagram previews — each expose a
/// discrete `NSAccessibilityElement` (a Voice Control / Switch Control tap
/// target), additive to whatever `NSTextView` reports on its own. A table
/// decomposes into one element per rendered cell; a math or diagram block is one
/// element carrying its source as the spoken value. Mirrors the checkbox-element
/// tests, driving real laid-out geometry.
///
/// Every fixture ends with a trailing paragraph and seeds the caret into it, so
/// the block above is frozen (rendered as its image glyph) rather than active
/// (revealing editable source, the state a caret inside the block produces) —
/// which is exactly when these accessibility elements are meant to exist.
@MainActor
final class MarkdownTextViewBlockAccessibilityElementsTests: XCTestCase {
    private func renderedContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.layoutSubtreeIfNeeded()
        container.updateText(source)
        // Land the caret in the trailing "away" paragraph so nothing above it is
        // an actively-edited (source-revealed) block.
        let away = (source as NSString).range(of: "away")
        if away.location != NSNotFound {
            container.textView.setSelectedRange(NSRange(location: away.location, length: 0))
        }
        container.applyMarkdownRendering(preservingSelection: true)
        container.layoutSubtreeIfNeeded()
        return container
    }

    private func cellElements(_ container: MarkdownTextViewContainer) -> [NSAccessibilityElement] {
        (container.textView.accessibilityChildren() ?? [])
            .compactMap { $0 as? NSAccessibilityElement }
            .filter { $0.accessibilityRole() == .textField }
    }

    private func blockElements(_ container: MarkdownTextViewContainer) -> [NSAccessibilityElement] {
        (container.textView.accessibilityChildren() ?? [])
            .compactMap { $0 as? NSAccessibilityElement }
            .filter { $0.accessibilityRole() == .image }
    }

    // MARK: - Table cells

    func testTableExposesOneElementPerRenderedCell() throws {
        // Two-column, header + one data row = 4 rendered cells (separator dropped).
        let container = renderedContainer("| A | B |\n| - | - |\n| 1 | 2 |\n\naway\n")
        XCTAssertEqual(cellElements(container).count, 4)
    }

    func testTableCellCarriesItsTextAsValue() throws {
        let container = renderedContainer("| Fruit | Qty |\n| - | - |\n| Apple | 3 |\n\naway\n")
        let values = cellElements(container).compactMap { $0.accessibilityValue() as? String }
        XCTAssertTrue(values.contains("Fruit"))
        XCTAssertTrue(values.contains("Qty"))
        XCTAssertTrue(values.contains("Apple"))
        XCTAssertTrue(values.contains("3"))
    }

    func testEachTableCellElementHasNonEmptyFrame() throws {
        let container = renderedContainer("| A | B |\n| - | - |\n| 1 | 2 |\n\naway\n")
        for cell in cellElements(container) {
            let frame = cell.accessibilityFrameInParentSpace()
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
        }
    }

    func testPressingATableCellOpensAnInPlaceEditorOverIt() throws {
        // The in-place field editor's install guards on a real window (matching a
        // live click), so drive a windowed editor rather than the bare frame.
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        let source = "| A | B |\n| - | - |\n| 1 | 2 |\n\naway\n"
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: (source as NSString).range(of: "away").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(textView.layoutManager).ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let cell = try XCTUnwrap(
            (textView.accessibilityChildren() ?? [])
                .compactMap { $0 as? NSAccessibilityElement }
                .first { $0.accessibilityRole() == .textField }
        )
        XCTAssertNil(textView.activeTableCellField)
        XCTAssertTrue(cell.accessibilityPerformPress())
        // The editor is installed on the next runloop tick (matching a click).
        let opened = expectation(description: "cell editor opens")
        DispatchQueue.main.async { opened.fulfill() }
        wait(for: [opened], timeout: 2)
        let field = try XCTUnwrap(textView.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("draft", replacementRange: NSRange(location: 0, length: 1))
        let children = try XCTUnwrap(textView.accessibilityChildren())
        XCTAssertEqual(children.filter { ($0 as AnyObject) === field }.count, 1)
        XCTAssertEqual(field.accessibilityValue() as? String, "draft")
        input.setSelectedRange(NSRange(location: 1, length: 2))
        XCTAssertTrue(cell.accessibilityPerformPress())
        XCTAssertTrue(textView.activeTableCellField === field)
        XCTAssertEqual(input.selectedRange(), NSRange(location: 1, length: 2))
        XCTAssertEqual(cellElements(container).count, 3, "Only inactive cells need virtual controls")
        XCTAssertFalse(cellElements(container).contains { $0.accessibilityValue() as? String == "A" })
    }

    func testOldCellActionCannotEditANewTabWithIdenticalText() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "| A | B |\n| - | - |\n| 1 | 2 |\n\naway\n"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.installDocumentSession(UUID())
        let old = try XCTUnwrap(cellElements(container).first)
        container.installDocumentSession(UUID())
        XCTAssertFalse(old.accessibilityPerformPress())
        XCTAssertTrue(try XCTUnwrap(cellElements(container).first).accessibilityPerformPress())
        container.textView.cancelPendingTableCellOpen()
    }

    func testEnumeratingALargeTablePreservesReadingOrderAndCellFrames() throws {
        let rows = (1...45).map { row in (1...6).map { "R\(row)C\($0)" }.joined(separator: "|") }
        let source = (["a|b|c|d|e|f", "-|-|-|-|-|-"] + rows + ["", "away"]).joined(separator: "\n")
        let container = renderedContainer(source)
        let cells = cellElements(container)
        XCTAssertEqual(cells.count, 276)
        XCTAssertEqual(cells.last?.accessibilityValue() as? String, "R45C6")
        let last = try XCTUnwrap(container.textView.makeTableCellContext(
            carrierLocation: 0,
            displayRow: 45,
            displayColumn: 5
        ))
        XCTAssertEqual(cells.last?.accessibilityFrameInParentSpace(), last.cellFrame)
    }

    // MARK: - Math / diagram blocks

    func testMathBlockExposesOneImageElement() throws {
        let container = renderedContainer("$$\na^2 + b^2 = c^2\n$$\n\naway\n")
        XCTAssertEqual(blockElements(container).count, 1)
    }

    func testMathBlockElementValueCarriesTheLatexSource() throws {
        let container = renderedContainer("$$\na^2 + b^2 = c^2\n$$\n\naway\n")
        let block = try XCTUnwrap(blockElements(container).first)
        let value = try XCTUnwrap(block.accessibilityValue() as? String)
        XCTAssertTrue(value.contains("a^2 + b^2 = c^2"))
    }

    func testMathBlockElementHasNonEmptyFrame() throws {
        let container = renderedContainer("$$\na^2 + b^2 = c^2\n$$\n\naway\n")
        let block = try XCTUnwrap(blockElements(container).first)
        let frame = block.accessibilityFrameInParentSpace()
        XCTAssertGreaterThan(frame.width, 0)
        XCTAssertGreaterThan(frame.height, 0)
    }

    func testPressingAMathBlockRevealsItsSourceAtTheCarrier() throws {
        let source = "$$\na^2 + b^2 = c^2\n$$\n\naway\n"
        let container = renderedContainer(source)
        let block = try XCTUnwrap(blockElements(container).first)

        XCTAssertTrue(block.accessibilityPerformPress())
        // Pressing seeds a caret at the block's carrier (its content start), which
        // is how the frozen block un-freezes to editable source.
        let caret = container.textView.selectedRange().location
        let contentStart = (source as NSString).range(of: "a^2").location
        XCTAssertGreaterThanOrEqual(caret, 0)
        XCTAssertLessThanOrEqual(caret, contentStart)
    }

    func testPlainTextExposesNoBlockOrCellElements() throws {
        let container = renderedContainer("just a paragraph, no tables or math here\n")
        XCTAssertTrue(cellElements(container).isEmpty)
        XCTAssertTrue(blockElements(container).isEmpty)
    }

    func testCheckboxElementsStillCoexistWithBlockElements() throws {
        // A document with both a checkbox and a table must expose both kinds,
        // proving the block pass appends rather than replacing the checkbox pass.
        let container = renderedContainer("- [ ] todo\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\naway\n")
        let children = container.textView.accessibilityChildren() ?? []
        let checkboxes = children.compactMap { $0 as? NSAccessibilityElement }
            .filter { $0.accessibilityRole() == .checkBox }
        XCTAssertEqual(checkboxes.count, 1)
        XCTAssertEqual(cellElements(container).count, 4)
    }
}

import AppKit
import EditorKit
import MarkdownCore
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Where marks, tables, and contents lists are drawn when the text starts at the right edge.
@MainActor
final class MarkdownRightToLeftLayoutTests: XCTestCase {
    private let hello = "\u{645}\u{631}\u{62D}\u{628}\u{627}"
    private let shalom = "\u{5E9}\u{5DC}\u{5D5}\u{5DD}"
    private var table: String { "| \(hello) | B | C |\n| --- | --- | --- |\n| 1 | \(shalom) | x |\n" }

    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows = []
    }

    private func layOut(_ source: String) throws -> (container: MarkdownTextViewContainer, view: MarkdownTextView) {
        let editor = makeMarkdownTextViewFocusedEditor()
        windows.append(editor.window)
        editor.window.setContentSize(NSSize(width: 820, height: 700))
        editor.window.contentView?.layoutSubtreeIfNeeded()
        let container = editor.container
        let view = container.textView
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
        return (container, view)
    }

    private func column(of view: MarkdownTextView) throws -> (left: CGFloat, right: CGFloat) {
        let left = view.textContainerOrigin.x
        return (left, left + (try XCTUnwrap(view.textContainer).size.width))
    }

    private func layout(_ rows: [[String]], startsAtRight: Bool) throws -> MarkdownTableGridLayout {
        let cells = rows.map { $0.map { NSAttributedString(string: $0) } }
        return try XCTUnwrap(MarkdownTableGridLayout.measure(
            rows: cells, targetWidth: 500, allowsTallGrid: false, startsAtRight: startsAtRight
        ))
    }

    func testAMirroredGridHasItsFirstColumnAtTheRight() throws {
        let rows = [["a", "a longer cell", "c"], ["1", "2", "3"]]
        let plain = try layout(rows, startsAtRight: false)
        let mirrored = try layout(rows, startsAtRight: true)
        XCTAssertEqual(mirrored.totalWidth, plain.totalWidth)
        for row in 0..<2 {
            for column in 0..<3 {
                let cell = try XCTUnwrap(mirrored.cellRect(row: row, column: column))
                let original = try XCTUnwrap(plain.cellRect(row: row, column: column))
                XCTAssertEqual(cell.minX, plain.totalWidth - original.maxX, accuracy: 0.001)
                XCTAssertEqual(cell.minY, original.minY)
                let hit = try XCTUnwrap(mirrored.cell(at: CGPoint(x: cell.midX, y: cell.midY)))
                XCTAssertEqual(hit.row, row)
                XCTAssertEqual(hit.column, column)
            }
        }
        XCTAssertEqual(mirrored.textAlignment(for: .none), .right)
        XCTAssertEqual(mirrored.textAlignment(for: .left), .left)
        XCTAssertEqual(plain.textAlignment(for: .none), .left)
    }

    func testAClickInAMirroredTableEditsTheCellUnderThePointer() throws {
        let (_, view) = try layOut("Text\n\n" + table)
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRects().first).rect
        let first = try XCTUnwrap(view.tableCellEditContext(at: NSPoint(x: grid.maxX - 10, y: grid.minY + 10)))
        XCTAssertEqual(first.column, 0)
        XCTAssertEqual(first.alignment, .right)
        XCTAssertTrue(first.tableStartsAtRight)
        let last = try XCTUnwrap(view.tableCellEditContext(at: NSPoint(x: grid.minX + 10, y: grid.minY + 10)))
        XCTAssertEqual(last.column, 2)
    }

    func testColumnCommandsFollowTheSideThatIsSeen() throws {
        func header(after command: (MarkdownTextViewContainer) -> Void) throws -> [String] {
            let (container, view) = try layOut(table)
            view.setSelectedRange(NSRange(location: (view.string as NSString).range(of: "B").location, length: 0))
            command(container)
            return try XCTUnwrap(MarkdownTableEditor.parseTableBlock(text: view.string, cursorLocation: 2)).cells[0]
        }
        XCTAssertEqual(try header { $0.insertTableColumnLeft() }, [hello, "B", "", "C"])
        XCTAssertEqual(try header { $0.insertTableColumnRight() }, [hello, "", "B", "C"])
        XCTAssertEqual(try header { $0.moveTableColumnLeft() }, [hello, "C", "B"])
        XCTAssertEqual(try header { $0.moveTableColumnRight() }, ["B", hello, "C"])
    }

    func testAnArrowKeyMovesToTheCellOnItsSide() throws {
        // The text of the middle cell runs from the right, so its end is at the left.
        for (command, caret, expected) in [
            (#selector(NSResponder.moveLeft(_:)), shalom.utf16.count, 2),
            (#selector(NSResponder.moveRight(_:)), 0, 0)
        ] {
            let (_, view) = try layOut("Text\n\n" + table)
            let context = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: (view.string as NSString).range(of: "| \(hello)").location,
                displayRow: 1, displayColumn: 1
            ))
            let field = MarkdownTableCellField(frame: context.cellFrame)
            field.configure(host: view, context: context)
            view.addSubview(field)
            let editor = NSTextView()
            editor.string = shalom
            editor.setSelectedRange(NSRange(location: 1, length: 0))
            XCTAssertFalse(field.control(field, textView: editor, doCommandBy: command))
            editor.setSelectedRange(NSRange(location: caret, length: 0))
            XCTAssertTrue(field.control(field, textView: editor, doCommandBy: command))
            let moved = expectation(description: "the next cell opened")
            DispatchQueue.main.async { moved.fulfill() }
            wait(for: [moved], timeout: 2)
            XCTAssertEqual(view.activeTableCellField?.editContext?.column, expected)
        }
    }

    func testListMarksAndQuoteBarsAreAtTheRight() throws {
        let (
            _,
            view
        ) = try layOut("- [ ] \(hello)\n\n- \(hello)\n\n> \(hello)\n> > \(shalom)\n\n- [ ] Task\n\n> Quote\n")
        let (left, right) = try column(of: view)
        let source = view.string as NSString
        let storage = try XCTUnwrap(view.textStorage)
        var boxes: [NSRect] = []
        storage.enumerateAttribute(
            .hiMarkdownCheckboxGlyph, in: NSRange(location: 0, length: source.length)
        ) { value, range, _ in
            guard let glyph = value as? MarkdownCheckboxGlyph else { return }
            boxes += [view.checkboxPlacement(glyph, markerRange: range)?.rect].compactMap(\.self)
        }
        XCTAssertEqual(boxes.count, 2)
        let edge = boxes[1].minX - left
        XCTAssertLessThan(edge, 40)
        XCTAssertEqual(right - boxes[0].maxX, edge, accuracy: 1.5)
        for box in boxes {
            XCTAssertNotNil(view.checkboxLocation(at: NSPoint(x: box.midX, y: box.midY)))
        }

        // The box is outside the words.
        let layout = try XCTUnwrap(view.layoutManager)
        let word = layout.glyphIndexForCharacter(at: source.range(of: hello).location)
        let letterX = layout.location(forGlyphAt: word).x + view.textContainerOrigin.x
        XCTAssertLessThan(letterX, boxes[0].minX)

        let bars = view.quoteDecorations(in: view.bounds).bars.map(\.rect)
        XCTAssertEqual(bars.count, 3)
        XCTAssertEqual(bars[0].maxX, right, accuracy: 0.5)
        XCTAssertLessThan(bars[1].maxX, bars[0].minX)
        XCTAssertGreaterThan(bars[1].minX, (left + right) / 2)
        XCTAssertEqual(bars[2].minX, left, accuracy: 0.5)
    }

    func testAContentsListStartsEachTitleAtItsOwnSide() throws {
        let (_, view) = try layOut("[toc]\n\n# \(hello)\n\n## \(shalom)\n\n## Two\n")
        let (left, right) = try column(of: view)
        let rows = view.tableOfContentsRowDrawItems()
        XCTAssertEqual(rows.map(\.row.startsAtRight), [true, true, false])
        let indent = rows[2].rect.minX - left
        XCTAssertGreaterThan(indent, 5)
        XCTAssertEqual(right - rows[0].rect.maxX, 0, accuracy: 2)
        XCTAssertEqual(right - rows[1].rect.maxX, indent, accuracy: 2)
        for item in rows {
            let point = NSPoint(x: item.rect.midX, y: item.rect.midY)
            XCTAssertEqual(
                view.tableOfContentsHeadingLocation(forClickAt: point), item.row.entry.sourceLocation
            )
        }
    }

    func testCodeInAnItemStartsAtTheInsetOfItsPanel() throws {
        for item in [
            "1. \(hello)\n\n   ```\n   code\n   ```",
            "- \(hello)\n\n  - \(shalom)\n\n    ```\n    code\n    ```"
        ] {
            let (_, view) = try layOut(item + "\n\n\(hello)\n")
            let layout = try XCTUnwrap(view.layoutManager)
            let glyphs = layout.glyphRange(
                forCharacterRange: (view.string as NSString).range(of: "code"), actualCharacterRange: nil
            )
            let code = layout.boundingRect(forGlyphRange: glyphs, in: try XCTUnwrap(view.textContainer))
            let panel = try XCTUnwrap(view.codeBlockPanels().first).rect
            XCTAssertEqual(
                code.minX + view.textContainerOrigin.x, panel.minX + view.pageMetrics.codeInset, accuracy: 1, item
            )
        }
    }
}

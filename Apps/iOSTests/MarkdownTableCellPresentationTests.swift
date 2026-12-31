import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownTableCellPresentationTests: XCTestCase {
    private func editor(
        row: Int,
        column: Int,
        settings: EditorRenderSettings = .default
    ) throws -> (MarkdownEditorController, TableCellField) {
        let controller = MarkdownEditorController(renderSettings: settings)
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "| Left | Center | Right |\n| :--- | :---: | ---: |\n| Alpha | Beta | Gamma |\n\nAfter."
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        let context = try XCTUnwrap(controller.tableCellContext(
            carrierLocation: 0,
            displayRow: row,
            displayColumn: column
        ))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        return (controller, try XCTUnwrap(controller.activeCellField))
    }

    func testPictureArrivalDuringACellDraftKeepsTheNextTapOnItsCell() throws {
        let (controller, field) = try editor(row: 1, column: 0)
        let next = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        let before = controller.source
        field.text = "Revised"
        field.selectedRange = NSRange(location: 2, length: 3)

        controller.renderedImageBecameAvailable()
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertEqual(controller.source, before)
        XCTAssertEqual(field.selectedRange, NSRange(location: 2, length: 3))
        XCTAssertEqual(controller.tableCellContext(
            carrierLocation: 0, displayRow: 1, displayColumn: 1
        )?.cellRect, next.cellRect)
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: next.cellRect.midX, y: next.cellRect.midY)))
        XCTAssertEqual(controller.activeCellField?.text, "Beta")
        XCTAssertEqual(controller.source, before.replacingOccurrences(of: "Alpha", with: "Revised"))
    }

    func testClosingAnUnchangedCellAppliesTheDeferredTextSize() throws {
        let (controller, field) = try editor(row: 1, column: 0)
        let source = controller.source
        let storage = controller.textView.textStorage
        let position = (source as NSString).range(of: "After.").location
        func bodySize() throws -> CGFloat {
            try XCTUnwrap(storage.attribute(.font, at: position, effectiveRange: nil) as? UIFont).pointSize
        }
        let before = try bodySize()
        controller.updateRenderSettings(EditorRenderSettings(
            bodyFontSize: 26, lineHeightMultiple: 1.4, palette: ThemePalette(theme: .sepia)
        ))
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertEqual(try bodySize(), before)
        controller.commitActiveCellEditor()
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, source)
        XCTAssertGreaterThan(try bodySize(), before)
    }

    func testOpenCellStaysOnItsTableWhenTheWidthChanges() async throws {
        let text = "A paragraph with enough words for a second line on a screen of this width, and **bold** text.\n\n"
        for paragraphs in [2, 150] {
            let prefix = String(repeating: "## Pools\n\n\(text)", count: paragraphs)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
            let host = UIViewController()
            window.rootViewController = host
            window.isHidden = false
            let controller = MarkdownEditorController()
            let view = controller.textView
            view.frame = host.view.bounds
            host.view.addSubview(view)
            controller.source = prefix + "| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n| Ledge | Mussels |\n\nAfter.\n"
            view.layoutIfNeeded()
            controller.applyRendering(preservingSelection: false)
            let carrier = prefix.utf16.count
            controller.scrollToSourceLocation(carrier)
            let opened = try XCTUnwrap(controller.tableCellContext(
                carrierLocation: carrier, displayRow: 2, displayColumn: 1
            ))
            controller.presentCellEditor(for: opened)
            for width in [CGFloat(700), 390, 500] {
                view.frame.size.width = width
                view.setNeedsLayout()
                view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(500))
                view.layoutManager.ensureLayout(for: view.textContainer)
                let field = try XCTUnwrap(controller.activeCellField, "\(paragraphs) paragraphs, width \(width)")
                let cell = try XCTUnwrap(controller.tableCellContext(
                    carrierLocation: carrier, displayRow: 2, displayColumn: 1
                ), "\(paragraphs) paragraphs, width \(width)").cellRect
                XCTAssertEqual(field.frame.minY, cell.minY, accuracy: 2, "\(paragraphs) paragraphs, width \(width)")
                XCTAssertTrue(view.bounds.intersects(cell), "\(paragraphs) paragraphs, width \(width)")
            }
        }
    }

    func testTapNearTheBottomOfAScrolledGridHitsTheDrawnCell() throws {
        for rowCount in [25, 215] {
            let editor = MarkdownEditorController()
            let view = editor.textView
            view.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
            let prefix = String(repeating: "Text before the grid.\n\n", count: 25)
            let rows = (1...rowCount).map { "Cell \($0)|Value \($0)" }
            editor.source = prefix + (["Name|Value", "---|---"] + rows).joined(separator: "\n") + "\n\nAfter"
            view.layoutIfNeeded()
            editor.applyRendering(preservingSelection: false)
            let carrier = prefix.utf16.count
            let targetRow = rowCount - 1
            let grid = try XCTUnwrap(view.tableGlyphFrame(forCarrierAt: carrier))
            XCTAssertEqual(grid.height > 5_000, rowCount == 215)
            let cell = try XCTUnwrap(editor.tableCellContext(
                carrierLocation: carrier,
                displayRow: targetRow,
                displayColumn: 1
            ))
            view.layoutManager.ensureLayout(for: view.textContainer)
            view.setNeedsLayout()
            view.layoutIfNeeded()
            view.scrollRectToVisible(cell.cellRect, animated: false)
            let point = CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY)
            XCTAssertTrue(view.bounds.contains(point))
            XCTAssertTrue(editor.beginTableCellEdit(at: point))
            XCTAssertEqual(editor.activeCellField?.text, "Value \(targetRow)")
        }
    }

    func testTapOnFormattedTextOpensTheSameInsertionPointInTheDraft() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        let cellText = "$E=mc^2$<br>[map](https://example.invalid/a/long/destination) `target`"
        let source = "| Notes |\n| --- |\n| \(cellText) |"
        controller.source = source
        view.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)

        let glyph = try XCTUnwrap(view.textStorage.attribute(
            .hiMarkdownBlockImageGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        let layout = try XCTUnwrap(glyph.tableLayout)
        let grid = try XCTUnwrap(view.tableGlyphFrame(forCarrierAt: 0))
        let cell = try XCTUnwrap(layout.cellRect(row: 1, column: 0))
        let styled = controller.styledTableCell(cellText, isHeader: false)
        let storage = NSTextStorage(attributedString: MarkdownTableGridLayout.wrappedCell(styled, alignment: .left))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(
            width: cell.width - 2 * layout.cellPadX,
            height: .greatestFiniteMagnitude
        ))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let clicked = (styled.string as NSString).range(of: "target").location + 2
        let glyphs = manager.glyphRange(
            forCharacterRange: NSRange(location: clicked, length: 1),
            actualCharacterRange: nil
        )
        let ink = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let x = cell.minX + layout.cellPadX + ink.minX + ink.width * 0.2
        let y = cell.minY + (cell.height - manager.usedRect(for: container).height) / 2 + ink.midY
        let point = CGPoint(
            x: grid.minX + x * grid.width / layout.totalWidth,
            y: grid.minY + y * grid.height / layout.totalHeight
        )

        XCTAssertTrue(controller.beginTableCellEdit(at: point))
        let field = try XCTUnwrap(controller.activeCellField)
        let draft = MarkdownTableModel.editingText(forSourceCell: cellText)
        let insertion = (draft as NSString).range(of: "target").location + 2
        XCTAssertEqual(field.selectedRange, NSRange(location: insertion, length: 0))
        field.insertText("X")
        XCTAssertTrue(controller.beginTableCellEdit(at: point))
        XCTAssertTrue(controller.activeCellField === field)
        XCTAssertEqual(controller.source, source)
        controller.commitPendingInput()
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "`target`", with: "`taXrget`"))
    }

    func testDraftKeepsInlineStylesAndRevealsTheEditedLinkMarkup() async throws {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        let draft = "**bold** [map](https://example.invalid/trail) notes"
        let source = "| Notes |\n| --- |\n| \(draft) |"
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        let label = NSMaxRange((draft as NSString).range(of: "map"))
        let destination = (draft as NSString).range(of: "https").location + 2
        controller.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0, editingOffset: label)
        let field = try XCTUnwrap(controller.activeCellField)

        func font(at offset: Int) throws -> UIFont {
            try XCTUnwrap(field.textStorage.attribute(.font, at: offset, effectiveRange: nil) as? UIFont)
        }

        XCTAssertEqual(field.selectedRange, NSRange(location: label, length: 0))
        XCTAssertTrue(try font(at: 2).fontDescriptor.symbolicTraits.contains(.traitBold))
        XCTAssertLessThan(try font(at: destination).pointSize, 1)
        XCTAssertEqual(
            field.textStorage.attribute(.foregroundColor, at: label - 1, effectiveRange: nil) as? UIColor,
            EditorRenderSettings.default.palette.color(.link)
        )
        field.selectedRange = NSRange(location: destination, length: 0)
        field.textViewDidChangeSelection(field)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }

        XCTAssertGreaterThan(try font(at: destination).pointSize, 1)
        XCTAssertEqual(field.selectedRange, NSRange(location: destination, length: 0))
        XCTAssertEqual(field.text, draft)
        XCTAssertEqual(controller.source, source)
    }

    func testDeletionAtALinkLabelEdgeRevealsTheDelimiterFirst() throws {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        let draft = "[map](https://example.invalid/trail)"
        let source = "| Notes |\n| --- |\n| \(draft) |"
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        controller.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0)
        let field = try XCTUnwrap(controller.activeCellField)
        let label = (draft as NSString).range(of: "map")
        XCTAssertEqual(field.selectedRange.location, draft.utf16.count)
        XCTAssertLessThan(
            try XCTUnwrap(field.textStorage.attribute(.font, at: NSMaxRange(label), effectiveRange: nil) as? UIFont)
                .pointSize,
            1
        )

        let wordDeletion = NSRange(location: NSMaxRange(label), length: 7)
        field.selectedRange = NSRange(location: wordDeletion.location, length: 0)
        XCTAssertFalse(field.textView(field, shouldChangeTextIn: wordDeletion, replacementText: ""))
        XCTAssertEqual(field.selectedRange, wordDeletion)
        XCTAssertEqual(field.text, draft)

        field.selectedRange = NSRange(location: NSMaxRange(label), length: 0)
        XCTAssertTrue(field.handleCellKey(.keyboardDeleteForward, modifiers: []))
        XCTAssertEqual(field.selectedRange, NSRange(location: NSMaxRange(label), length: 1))
        XCTAssertEqual(field.text, draft)

        field.selectedRange = NSRange(location: label.location, length: 0)
        field.deleteBackward()
        XCTAssertEqual(field.text, draft)
        XCTAssertEqual(field.selectedRange, NSRange(location: label.location - 1, length: 1))
        XCTAssertGreaterThan(
            try XCTUnwrap(field.textStorage.attribute(.font, at: label.location - 1, effectiveRange: nil) as? UIFont)
                .pointSize,
            1
        )
        field.deleteBackward()
        XCTAssertEqual(field.text, String(draft.dropFirst()))
        XCTAssertEqual(controller.source, source)
    }

    func testCellEditingKeepsTheRenderedFontAndTextColor() throws {
        for settings in [EditorRenderSettings.default,
                         EditorRenderSettings(
                             bodyFontSize: 23,
                             lineHeightMultiple: 1.18,
                             bodyFontName: "Georgia",
                             palette: ThemePalette(theme: .sepia)
                         )] {
            for row in [0, 1] {
                let (controller, field) = try editor(row: row, column: 0, settings: settings)
                let rendered = controller.styledTableCell("Plain", isHeader: row == 0)
                let font = try XCTUnwrap(rendered.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
                let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(forCarrierAt: 0))
                let nativeWidth = try XCTUnwrap(controller.textView.tableGlyphNativeWidth(forCarrierAt: 0))
                XCTAssertEqual(field.font, font.withSize(font.pointSize * frame.width / nativeWidth))
                XCTAssertEqual(
                    field.textColor,
                    rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
                )
            }
        }
    }

    func testCellEditingKeepsTheGridPaddingAndColumnAlignment() throws {
        for (column, alignment): (Int, NSTextAlignment) in [(0, .left), (1, .center), (2, .right)] {
            let (controller, field) = try editor(row: 1, column: column)
            let context = try XCTUnwrap(field.context)
            let gridFrame = try XCTUnwrap(controller.textView.tableGlyphFrame(forCarrierAt: 0))
            let glyph = try XCTUnwrap(
                controller.textView.textStorage
                    .attribute(.hiMarkdownBlockImageGlyph, at: 0, effectiveRange: nil) as? MarkdownBlockImageGlyph
            )
            let layout = try XCTUnwrap(glyph.tableLayout)
            let padding = layout.cellPadX * gridFrame.width / layout.totalWidth
            field.layoutIfNeeded()
            let textRect = field.bounds.inset(by: field.textContainerInset).offsetBy(
                dx: field.frame.minX,
                dy: field.frame.minY
            )
            XCTAssertEqual(textRect.minX, context.cellRect.minX + padding, accuracy: 0.01)
            XCTAssertEqual(textRect.maxX, context.cellRect.maxX - padding, accuracy: 0.01)
            XCTAssertEqual(field.textAlignment, alignment)
        }
    }

    func testCancellingCellEditingPreservesTheSourceAndDismissesTheField() throws {
        let (controller, field) = try editor(row: 1, column: 0)
        let before = Array(controller.source.utf8)
        field.text = "Uncommitted content"
        field.onCancel?()
        XCTAssertEqual(Array(controller.source.utf8), before)
        XCTAssertNil(controller.activeCellField)
        XCTAssertNil(field.superview)
    }

    func testCellBackgroundMatchesNativeHeaderAndZebraCompositing() throws {
        for theme in [EditorTheme.daylight, .midnight, .sepia] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.4,
                palette: ThemePalette(theme: theme)
            )
            for headerless in [false, true] {
                let controller = MarkdownEditorController(renderSettings: settings)
                controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
                controller.source = (headerless ? "" : "| Name |\n") + "| --- |\n| One |\n| Two |\n\nAfter."
                controller.textView.layoutIfNeeded()
                controller.applyRendering(preservingSelection: false)
                for row in 0..<(headerless ? 2 : 3) {
                    let context = try XCTUnwrap(controller.tableCellContext(
                        carrierLocation: 0,
                        displayRow: row,
                        displayColumn: 0
                    ))
                    XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(
                        x: context.cellRect.midX,
                        y: context.cellRect.midY
                    )))
                    let field = try XCTUnwrap(controller.activeCellField)
                    var pixel = [UInt8](repeating: 0, count: 4)
                    let graphics = try XCTUnwrap(CGContext(
                        data: &pixel,
                        width: 1,
                        height: 1,
                        bitsPerComponent: 8,
                        bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    ))
                    graphics.setFillColor(settings.palette.color(.background).cgColor)
                    graphics.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
                    let header = !headerless && row == 0
                    let striped = row == (headerless ? 1 : 2)
                    if header || striped {
                        graphics.setFillColor(settings.palette.color(.codeBackground).withAlphaComponent(
                            header
                                ? 1
                                : 0.45
                        ).cgColor)
                        graphics.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
                    }
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    XCTAssertTrue(try XCTUnwrap(field.backgroundColor).getRed(&r, green: &g, blue: &b, alpha: &a))
                    for (component, expected) in zip([r, g, b, a], pixel) {
                        XCTAssertEqual(component * 255, CGFloat(expected), accuracy: 1.1)
                    }
                    XCTAssertEqual(field.readingMask.backgroundColor, field.backgroundColor)
                    controller.cancelActiveCellEditor()
                }
            }
        }
    }

    func testWrappedRowsKeepTheirHitTargetsAndEditOnlyTheChosenCell() throws {
        for width: CGFloat in [260, 390, 820] {
            for headerless in [false, true] {
                let controller = MarkdownEditorController()
                controller.textView.frame = CGRect(x: 0, y: 0, width: width, height: 900)
                let detail = "Readable table content with ordinary words, 中文 and a longtokenwithoutspacesforwrapping."
                let source = (headerless ? "" : "| Name | Value |\n") + "| --- | ---: |\n| \(detail) | 1 |\n| Sentinel | 2 |\n\nAfter."
                controller.source = source
                controller.textView.layoutIfNeeded()
                controller.applyRendering(preservingSelection: false)
                let row = headerless ? 1 : 2
                let context = try XCTUnwrap(controller.tableCellContext(
                    carrierLocation: 0,
                    displayRow: row,
                    displayColumn: 0
                ))
                for y in [context.cellRect.minY + 1, context.cellRect.midY, context.cellRect.maxY - 1] {
                    let hit = try XCTUnwrap(controller.textView.tableCellHit(at: CGPoint(
                        x: context.cellRect.midX,
                        y: y
                    )))
                    XCTAssertEqual(hit.row, row)
                    XCTAssertEqual(hit.column, 0)
                }
                XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(
                    x: context.cellRect.midX,
                    y: context.cellRect.midY
                )))
                let field = try XCTUnwrap(controller.activeCellField)
                XCTAssertEqual(field.text, "Sentinel")
                field.text = "Revised"
                controller.commitActiveCellEditor()
                XCTAssertEqual(
                    Array(controller.source.utf8),
                    Array(source.replacingOccurrences(of: "Sentinel", with: "Revised").utf8)
                )
            }
        }
    }
}

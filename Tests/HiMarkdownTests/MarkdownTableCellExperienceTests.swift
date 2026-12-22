import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTableCellExperienceTests: XCTestCase {
    private let longCell = "A long cell contains enough words to wrap across several visual lines while editing in a narrow table column."

    private func editor(
        source: String,
        settings: EditorRenderSettings = .default
    ) throws -> MarkdownTextViewFocusedEditor {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.window.setContentSize(NSSize(width: 380, height: 700))
        editor.container.scrollView.scrollerStyle = .overlay
        editor.container.layoutSubtreeIfNeeded()
        editor.container.renderSettings = settings
        let view = editor.container.textView
        editor.container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        return editor
    }

    private func openField(
        in editor: MarkdownTextViewFocusedEditor,
        row: Int,
        column: Int = 0,
        carrier: Int = 0
    ) throws -> MarkdownTableCellField {
        let host = editor.container.textView
        let context = try XCTUnwrap(host.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: row,
            displayColumn: column
        ))
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: host, context: context)
        host.addSubview(field)
        editor.window.makeFirstResponder(field)
        return field
    }

    private func lineStarts(in view: NSTextView) throws -> [Int] {
        let manager = try XCTUnwrap(view.layoutManager)
        manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
        var starts: [Int] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(
            location: 0,
            length: manager.numberOfGlyphs
        )) { _, _, _, glyphs, _ in
            starts.append(manager.characterIndexForGlyph(at: glyphs.location))
        }
        return starts
    }

    /// Optional component captures use the actual AppKit view hierarchy; they
    /// are not screenshots of a visible application window.
    private func capture(_ host: MarkdownTextViewFocusedEditor, name: String, visibleOnly: Bool = false) throws {
        guard let path = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_TABLE_CELLS"] else { return }
        let view = host.container.textView
        let rect: NSRect
        if visibleOnly {
            rect = view.visibleRect
        } else {
            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: 0))
            rect = NSRect(x: 0, y: 0, width: view.bounds.width, height: min(view.bounds.height, grid.rect.maxY + 50))
        }
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: image)
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try XCTUnwrap(image.representation(using: .png, properties: [:]))
            .write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
    }

    func testHeaderlessCellBackgroundMatchesTheSameDataRowInAHeadedTable() throws {
        let rows = "| One | 1 |\n| Two | 2 |\n| Three | 3 |\n| Four | 4 |\n\nAfter."
        for theme: EditorTheme in [.daylight, .midnight, .sepia] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let headed = try editor(source: "| Name | Value |\n| --- | --- |\n" + rows, settings: settings)
            let headerless = try editor(source: "| --- | --- |\n" + rows, settings: settings)
            for dataRow in 0..<4 {
                let headedContext = try XCTUnwrap(headed.container.textView.makeTableCellContext(
                    carrierLocation: 0,
                    displayRow: dataRow + 1,
                    displayColumn: 0
                ))
                let headerlessContext = try XCTUnwrap(headerless.container.textView.makeTableCellContext(
                    carrierLocation: 0,
                    displayRow: dataRow,
                    displayColumn: 0
                ))
                XCTAssertEqual(
                    headerless.container.textView.tableCellFieldBackground(for: headerlessContext),
                    headed.container.textView.tableCellFieldBackground(for: headedContext),
                    "data row \(dataRow) must keep its fill when the header is omitted"
                )
            }
        }
    }

    func testResponderChainUndoAndRedoTargetTheFocusedCellDraft() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let host = try editor(source: source)
        let first = try openField(in: host, row: 1)
        let input = try XCTUnwrap(first.currentEditor() as? NSTextView)
        input.insertText("Beta", replacementRange: NSRange(location: 0, length: 5))
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))
        let second = try XCTUnwrap(host.container.textView.activeTableCellField)
        let draft = try XCTUnwrap(second.currentEditor() as? NSTextView)
        let committed = host.container.textView.string
        draft.insertText("2", replacementRange: NSRange(location: 1, length: 0))
        for (action, expected) in [("undo:", "1"), ("redo:", "12")] {
            XCTAssertTrue(host.window.firstResponder?.tryToPerform(NSSelectorFromString(action), with: nil) == true)
            XCTAssertEqual(draft.string, expected)
            XCTAssertTrue(host.window.firstResponder === draft)
            XCTAssertEqual(host.container.textView.string, committed)
        }
    }

    func testTallGridPaintsAndEditsTheVisibleRowsNearTheEnd() async throws {
        let rows = (1...215).map { "| Row \($0) | **Ready** \($0) |" }
        let source = (["| Item | Status |", "| --- | --- |"] + rows).joined(separator: "\n")
        for theme: EditorTheme in [.daylight, .midnight] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let view = host.container.textView
            let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 213, displayColumn: 1))
            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: 0)).rect
            XCTAssertGreaterThan(grid.height, 5_000)
            view.scrollToVisible(cell.cellFrame)
            let hit = CGPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)
            XCTAssertTrue(view.visibleRect.contains(hit))
            XCTAssertEqual(view.tableCellEditContext(at: hit)?.displayRow, 213)
            try capture(host, name: "tall-table-lower-rows-" + theme.name.lowercased(), visibleOnly: true)

            XCTAssertTrue(view.handleTableCellClick(at: hit))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            let field = try XCTUnwrap(view.activeTableCellField)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.insertText("Reviewed", replacementRange: NSRange(location: 0, length: input.string.utf16.count))
            input.doCommand(by: #selector(NSResponder.insertTab(_:)))

            XCTAssertEqual(view.string, source.replacingOccurrences(of: "**Ready** 213", with: "Reviewed"))
            let next = try XCTUnwrap(view.activeTableCellField)
            XCTAssertEqual(next.editContext?.displayRow, 214)
            XCTAssertEqual(next.editContext?.column, 0)
            XCTAssertTrue(host.window.firstResponder === next.currentEditor())
            let target = try XCTUnwrap(next.editContext?.cellFrame)
            XCTAssertTrue(view.visibleRect.intersects(target))
            try capture(host, name: "tall-table-edit-" + theme.name.lowercased(), visibleOnly: true)
        }
    }

    func testNarrowingATablePastTheBitmapHeightKeepsTheDraftAndFocus() async throws {
        let rows = (1...115)
            .map { "| Row \($0) | Recently reviewed by the release team and ready for the next revision. |" }
        let source = (["| Item | Status |", "| --- | --- |"] + rows).joined(separator: "\n")
        let host = try editor(source: source)
        let view = host.container.textView
        func resize(to width: CGFloat, beforeFinalizing: () -> Void = {}) async {
            host.window.setContentSize(NSSize(width: width, height: 700))
            host.container.layoutSubtreeIfNeeded()
            beforeFinalizing()
            host.container.finalizeDeferredWidthTracking()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }

        await resize(to: 860)
        let before = try XCTUnwrap(view.textStorage?.attribute(
            .hiMarkdownBlockImageGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        XCTAssertLessThan(before.drawSize.height, 5_000)
        XCTAssertNotNil(before.image)
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 81, displayColumn: 1))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Draft", replacementRange: NSRange(location: 0, length: input.string.utf16.count))
        let selection = input.selectedRange()
        let clip = host.container.scrollView.contentView
        func offsetInViewport() -> CGFloat {
            clip.convert(field.frame, from: view).minY - clip.bounds.minY
        }
        // This failed once in CI, after the last narrowing, and not in hundreds of local runs.
        func state() -> String {
            let scroll = host.container.scrollView
            return """
            clip \(clip.bounds), text view \(view.frame.size), cell \(field.frame), \
            wrap width \(view.textContainer?.size.width ?? -1), overlay scrollers \(scroll.scrollerStyle == .overlay), \
            deferring \(host.container.isDeferringWidthTracking), \
            anchor \(String(describing: host.container.tableCellViewportAnchor?.viewportOffset))
            """
        }
        let originalOffset = offsetInViewport()
        XCTAssertTrue(clip.bounds.intersects(clip.convert(field.frame, from: view)))
        // A resize can start before the field editor's first layout callback
        // has published a reusable viewport position.
        host.container.tableCellViewportAnchor = nil

        var offsetDuringResize: CGFloat?
        var offsetOfSavedAnchor: CGFloat?
        await resize(to: 340) {
            offsetOfSavedAnchor = host.container.tableCellViewportAnchor?.viewportOffset
            // TextKit can adjust the native scroll origin while the old grid
            // is still installed. The final render must use the earlier offset.
            let shifted = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: -61)).origin
            clip.scroll(to: shifted)
            host.container.scrollView.reflectScrolledClipView(clip)
            offsetDuringResize = offsetInViewport()
            XCTAssertGreaterThan(abs(offsetInViewport() - originalOffset), 40)
        }
        let after = try XCTUnwrap(view.textStorage?.attribute(
            .hiMarkdownBlockImageGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        XCTAssertGreaterThan(after.drawSize.height, 5_000)
        XCTAssertNil(after.image)
        XCTAssertTrue(view.activeTableCellField === field)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.string, "Draft")
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertEqual(view.string, source)
        let target = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 81, displayColumn: 1))
        XCTAssertEqual(field.frame, target.cellFrame)
        XCTAssertTrue(view.visibleRect.intersects(field.frame))
        XCTAssertEqual(
            offsetInViewport(),
            originalOffset,
            accuracy: 2,
            "Saved offset: \(String(describing: offsetOfSavedAnchor)); interrupted layout: \(String(describing: offsetDuringResize))"
        )
        try capture(host, name: "tall-table-focused-after-narrowing", visibleOnly: true)

        await resize(to: 860)
        let expandedOffset = offsetInViewport()
        // A split view can reset its editor's origin before it resizes the
        // editor at all, as when the SwiftUI inspector opens.
        var reset = clip.bounds
        reset.origin.y = 0
        clip.scroll(to: clip.constrainBoundsRect(reset).origin)
        host.container.scrollView.reflectScrolledClipView(clip)
        XCTAssertFalse(clip.bounds.intersects(clip.convert(field.frame, from: view)))
        await resize(to: 340) {
            XCTAssertEqual(
                offsetInViewport(),
                expandedOffset,
                accuracy: 2,
                "Keep the earlier row on screen while waiting for the new grid"
            )
        }
        XCTAssertEqual(offsetInViewport(), expandedOffset, accuracy: 2, state())
        XCTAssertTrue(host.window.firstResponder === input)

        await resize(to: 860)
        var destinationOffset: CGFloat?
        await resize(to: 340) {
            input.doCommand(by: #selector(NSResponder.insertTab(_:)))
            if let destination = view.activeTableCellField, destination !== field {
                destinationOffset = clip.convert(destination.frame, from: view).minY - clip.bounds.minY
            }
        }
        let next = try XCTUnwrap(view.activeTableCellField)
        XCTAssertFalse(next === field)
        XCTAssertEqual(next.editContext?.displayRow, 82)
        XCTAssertEqual(next.editContext?.column, 0)
        XCTAssertEqual(
            clip.convert(next.frame, from: view).minY - clip.bounds.minY,
            try XCTUnwrap(destinationOffset),
            accuracy: 2
        )
        XCTAssertTrue(host.window.firstResponder === next.currentEditor())
        XCTAssertEqual(view.string, source.replacingOccurrences(
            of: "| Row 81 | Recently reviewed by the release team and ready for the next revision. |",
            with: "| Row 81 | Draft |"
        ))
    }

    func testUserScrollDuringResizeSupersedesTheCellAnchor() async throws {
        let rows = (1...40).map { "| Row \($0) | Ready |" }
        let source = (["| Item | Status |", "| --- | --- |"] + rows).joined(separator: "\n")
        let host = try editor(source: source)
        let container = host.container
        let view = container.textView
        let clip = container.scrollView.contentView
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 16, displayColumn: 1))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor())
        var positioned = clip.bounds
        positioned.origin.y = clip.convert(field.frame, from: view).minY - 120
        clip.scroll(to: clip.constrainBoundsRect(positioned).origin)
        container.scrollView.reflectScrolledClipView(clip)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: container.scrollView)
        let originalOffset = clip.convert(field.frame, from: view).minY - clip.bounds.minY

        host.window.setContentSize(NSSize(width: 340, height: 700))
        container.layoutSubtreeIfNeeded()
        var partlyVisible = clip.bounds
        partlyVisible.origin.y = clip.convert(field.frame, from: view).maxY - 4
        clip.scroll(to: clip.constrainBoundsRect(partlyVisible).origin)
        container.scrollView.reflectScrolledClipView(clip)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: container.scrollView)
        let userOffset = clip.convert(field.frame, from: view).minY - clip.bounds.minY
        XCTAssertGreaterThan(abs(userOffset - originalOffset), 40)
        XCTAssertLessThan(userOffset, 0, "The manual scroll leaves only the bottom of the focused cell visible")

        container.finalizeDeferredWidthTracking()
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertEqual(clip.convert(field.frame, from: view).minY - clip.bounds.minY, userOffset, accuracy: 2)
        XCTAssertTrue(host.window.firstResponder === input)
    }

    func testTypingAfterScrollingAwayBringsTheActiveCellBackIntoView() async throws {
        let rows = (1...80).map { "| Row \($0) | Ready |" }
        let source = (["| Item | Status |", "| --- | --- |"] + rows).joined(separator: "\n")
        let host = try editor(source: source)
        let container = host.container
        let view = container.textView
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 8, displayColumn: 1))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let clip = container.scrollView.contentView
        let fartherDown = clip.bounds.offsetBy(dx: 0, dy: 2_000)
        clip.scroll(to: clip.constrainBoundsRect(fartherDown).origin)
        container.scrollView.reflectScrolledClipView(clip)
        XCTAssertFalse(view.visibleRect.intersects(field.frame))
        XCTAssertTrue(host.window.firstResponder === input)

        input.insertText("Draft", replacementRange: NSRange(location: 0, length: input.string.utf16.count))

        XCTAssertTrue(
            view.visibleRect.insetBy(dx: 0, dy: -1).contains(field.frame),
            "Restore the whole compact cell after typing"
        )
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertTrue(view.activeTableCellField === field)
        XCTAssertEqual(input.string, "Draft")
        XCTAssertEqual(view.string, source)
    }

    func testWrappedInputMethodCandidateRemainsVisibleInsideTheActiveCell() async throws {
        let source = "| Item | Status |\n| --- | --- |\n| Brief | Ready |"
        let host = try editor(source: source)
        let view = host.container.textView
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let innerClip = try XCTUnwrap(input.superview as? NSClipView)
        let candidate = String(repeating: "输入法候选内容", count: 6)
        let selection = NSRange(location: candidate.utf16.count, length: 0)

        input.setMarkedText(
            candidate,
            selectedRange: selection,
            replacementRange: NSRange(location: 0, length: input.string.utf16.count)
        )

        let line = try XCTUnwrap(field.insertionLineRect(in: input))
        let innerLine = innerClip.convert(line, from: input)
        XCTAssertGreaterThan(innerClip.bounds.minY, 0, "The draft exceeds the height of the saved row")
        XCTAssertTrue(innerClip.bounds.intersects(innerLine))
        XCTAssertTrue(view.visibleRect.intersects(view.convert(line, from: input)))
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertEqual(input.string, candidate)
        XCTAssertEqual(view.string, source)
    }

    func testClickedFormattedWordKeepsItsDraftInsertionOffset() async throws {
        let variants: [(EditorTheme, String)] = [
            (.daylight, "**Plan** [map](https://example.invalid/a/long/destination) `target`"),
            (.midnight, "$E=mc^2$<BR />[map](https://example.invalid/a/long/destination) `target`")
        ]
        for (theme, cellText) in variants {
            let source = "| Notes | Status |\n| --- | --- |\n| \(cellText) | Ready |"
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let view = host.container.textView
            let glyph = try XCTUnwrap(view.textStorage?.attribute(
                .hiMarkdownBlockImageGlyph,
                at: 0,
                effectiveRange: nil
            ) as? MarkdownBlockImageGlyph)
            let layout = try XCTUnwrap(glyph.tableLayout)
            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: 0)).rect
            let cell = try XCTUnwrap(layout.cellRect(row: 1, column: 0))
            let styled = host.container.renderer.styledTableCell(cellText, isHeader: false, renderMath: true)
            let storage = NSTextStorage(attributedString: MarkdownTableGridLayout.wrappedCell(styled, alignment: .left))
            let manager = NSLayoutManager()
            let textContainer = NSTextContainer(size: NSSize(
                width: cell.width - 2 * layout.cellPadX,
                height: .greatestFiniteMagnitude
            ))
            textContainer.lineFragmentPadding = 0
            manager.addTextContainer(textContainer)
            storage.addLayoutManager(manager)
            manager.ensureLayout(for: textContainer)
            let clicked = (styled.string as NSString).range(of: "target").location + 2
            let clickedGlyph = manager.glyphRange(
                forCharacterRange: NSRange(location: clicked, length: 1),
                actualCharacterRange: nil
            )
            let ink = manager.boundingRect(forGlyphRange: clickedGlyph, in: textContainer)
            let nativeX = cell.minX + layout.cellPadX + ink.minX + ink.width * 0.2
            let nativeY = cell.minY + (cell.height - manager.usedRect(for: textContainer).height) / 2 + ink.midY
            let point = NSPoint(
                x: grid.minX + nativeX * grid.width / layout.totalWidth,
                y: grid.minY + nativeY * grid.height / layout.totalHeight
            )
            try capture(host, name: "formatted-cell-before-click-" + theme.name.lowercased())

            XCTAssertTrue(view.handleTableCellClick(at: point))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            let field = try XCTUnwrap(view.activeTableCellField)
            let active = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let draft = MarkdownTableModel.editingText(forSourceCell: cellText)
            let draftOffset = (draft as NSString).range(of: "target").location + 2
            XCTAssertEqual(active.selectedRange(), NSRange(location: draftOffset, length: 0))
            XCTAssertEqual(active.string, draft)
            XCTAssertEqual(view.string, source)
            active.insertText("X", replacementRange: active.selectedRange())
            active.doCommand(by: #selector(NSResponder.insertTab(_:)))
            XCTAssertEqual(view.string, source.replacingOccurrences(of: "`target`", with: "`taXrget`"))
            try capture(host, name: "formatted-cell-after-edit-" + theme.name.lowercased())
        }
    }

    func testCellDraftStylesTextAndRevealsOnlyTheMarkupBeingEdited() async throws {
        let draft = "**Plan** [map](https://example.invalid/a/long/destination) `target`"
        let source = "| Notes |\n| --- |\n| \(draft) |"
        for theme: EditorTheme in [.daylight, .midnight] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let view = host.container.textView
            try capture(host, name: "styled-cell-reading-" + theme.name.lowercased())
            XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            let field = try XCTUnwrap(view.activeTableCellField)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let text = draft as NSString
            let label = text.range(of: "map").location
            let destination = text.range(of: "destination").location
            let code = text.range(of: "target").location
            let marker = text.range(of: "[").location
            let bold = text.range(of: "Plan").location
            let storage = try XCTUnwrap(input.textStorage)
            func font(at index: Int) throws -> NSFont {
                try XCTUnwrap(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
            }

            for offset in [label, label + 3, label + 1] {
                input.setSelectedRange(NSRange(location: offset, length: 0))
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
                XCTAssertLessThan(
                    try font(at: destination).pointSize,
                    1,
                    "a label edge must keep the destination concealed"
                )
                XCTAssertEqual(input.selectedRange(), NSRange(location: offset, length: 0))
            }
            XCTAssertTrue(try font(at: bold).fontDescriptor.symbolicTraits.contains(.bold))
            XCTAssertTrue(try font(at: code).isFixedPitch)
            XCTAssertEqual(
                storage.attribute(.foregroundColor, at: label, effectiveRange: nil) as? NSColor,
                settings.palette.color(.link)
            )
            XCTAssertLessThan(try font(at: marker).pointSize, 1)
            XCTAssertEqual(input.string, draft)
            try capture(host, name: "styled-cell-draft-" + theme.name.lowercased())

            input.setSelectedRange(NSRange(location: destination + 1, length: 0))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            XCTAssertGreaterThan(try font(at: marker).pointSize, 1)
            XCTAssertLessThan(try font(at: 0).pointSize, 1)
            XCTAssertTrue(try font(at: bold).fontDescriptor.symbolicTraits.contains(.bold))
            XCTAssertEqual(input.selectedRange().location, destination + 1)
            XCTAssertEqual(input.string, draft)
            XCTAssertEqual(view.string, source)
            try capture(host, name: "styled-cell-active-link-" + theme.name.lowercased())
        }
    }

    func testTabEntryAndDeletionKeepConcealedLinkSyntaxSafe() async throws {
        let draft = "[map](https://example.invalid/a/long/destination)"
        let source = "| Notes |\n| --- |\n| \(draft) |"
        for forward in [false, true] {
            let host = try editor(source: source)
            let view = host.container.textView
            XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
            let label = (draft as NSString).range(of: "map")
            let target = NSRange(location: forward ? NSMaxRange(label) : label.location - 1, length: 1)
            let storage = try XCTUnwrap(input.textStorage)
            XCTAssertEqual(input.selectedRange().location, draft.utf16.count)
            XCTAssertLessThan(
                try XCTUnwrap(storage.attribute(.font, at: target.location, effectiveRange: nil) as? NSFont).pointSize,
                1
            )
            input.setSelectedRange(NSRange(location: forward ? NSMaxRange(label) : label.location, length: 0))
            if forward { input.deleteForward(nil) } else { input.deleteBackward(nil) }
            XCTAssertEqual(input.string, draft)
            XCTAssertEqual(input.selectedRange(), target)
            XCTAssertGreaterThan(
                try XCTUnwrap(storage.attribute(.font, at: target.location, effectiveRange: nil) as? NSFont).pointSize,
                1
            )
            if forward { input.deleteForward(nil) } else { input.deleteBackward(nil) }
            XCTAssertEqual(input.string, (draft as NSString).replacingCharacters(in: target, with: ""))
            XCTAssertEqual(view.string, source)
        }
    }

    func testWordDeletionRevealsAnyConcealedMarkupInTheProposedRange() async throws {
        let draft = "[map](https://example.invalid/trail)"
        let source = "| Notes |\n| --- |\n| \(draft) |"
        let host = try editor(source: source)
        let view = host.container.textView
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        let label = (draft as NSString).range(of: "map")
        input.setSelectedRange(NSRange(location: NSMaxRange(label), length: 0))
        input.deleteWordForward(nil)
        XCTAssertEqual(input.string, draft)
        XCTAssertEqual(input.selectedRange().location, NSMaxRange(label))
        XCTAssertGreaterThan(input.selectedRange().length, 1)
    }

    func testHardBreaksPreserveInlineFormattingAndCompositionStyleInTheDraft() async throws {
        let source = "| Notes |\n| --- |\n| ~~first<br>second~~ **中文示例** |"
        let host = try editor(source: source)
        let view = host.container.textView
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        XCTAssertEqual(input.string, "~~first\nsecond~~ **中文示例**")
        let draft = input.string as NSString
        let storage = try XCTUnwrap(input.textStorage)
        for word in ["first", "second"] {
            let index = draft.range(of: word).location
            XCTAssertEqual(
                storage.attribute(.strikethroughStyle, at: index, effectiveRange: nil) as? Int,
                NSUnderlineStyle.single.rawValue
            )
        }
        let insertion = NSRange(location: draft.range(of: "中文示例").location + 2, length: 0)
        input.setSelectedRange(insertion)
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let typingFont = try XCTUnwrap(input.typingAttributes[.font] as? NSFont)
        XCTAssertTrue(typingFont.fontDescriptor.symbolicTraits.contains(.bold))
        input.setMarkedText("语", selectedRange: NSRange(location: 1, length: 0), replacementRange: insertion)
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertEqual(input.string, "~~first\nsecond~~ **中文语示例**")
        input.unmarkText()
        XCTAssertEqual(view.string, source)
    }

    func testFinishingACellReturnsKeyboardFocusToTheDocument() throws {
        for command in [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.cancelOperation(_:)),
                        #selector(NSResponder.insertBacktab(_:))] {
            let host = try editor(source: "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter.")
            let field = try openField(in: host, row: 0)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.doCommand(by: command)
            XCTAssertNil(host.container.textView.activeTableCellField)
            XCTAssertTrue(host.window.firstResponder === host.container.textView, NSStringFromSelector(command))
        }
    }

    func testReturnContinuesInFollowingProseWhetherTheCellChangedOrNot() throws {
        let source = "Before\r\n\r\n| Name | Value |\r\n| --- | --- |\r\n| Alpha | 1 |\r\n\r\nAfter."
        let carrier = (source as NSString).range(of: "| Name").location
        for changeCell in [false, true] {
            let host = try editor(source: source)
            let view = host.container.textView
            view.setSelectedRange(NSRange(location: 0, length: 0))
            let field = try openField(in: host, row: 1, carrier: carrier)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            if changeCell { input.insertText("茶🍵", replacementRange: NSRange(location: 0, length: 5)) }

            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            XCTAssertTrue(host.window.firstResponder === view)
            XCTAssertNil(view.activeTableCellField)
            let saved = changeCell ? source.replacingOccurrences(of: "Alpha", with: "茶🍵") : source
            XCTAssertEqual(Array(view.string.utf8), Array(saved.utf8))
            let following = NSRange(location: (saved as NSString).range(of: "After.").location, length: 0)
            XCTAssertEqual(view.selectedRange(), following)

            if changeCell {
                let undo = try XCTUnwrap(view.undoManager)
                undo.undo()
                XCTAssertEqual(Array(view.string.utf8), Array(source.utf8))
                XCTAssertEqual(view.selectedRange().location, (source as NSString).range(of: "After.").location)
                undo.redo()
                XCTAssertEqual(Array(view.string.utf8), Array(saved.utf8))
                XCTAssertEqual(view.selectedRange(), following)
            }

            view.insertText("Next ", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(
                Array(view.string.utf8),
                Array(saved.replacingOccurrences(of: "After.", with: "Next After.").utf8)
            )
        }
    }

    func testEscapeAndBacktabFindVisibleProseWithoutEditingTheTable() throws {
        let source = "Before\n\n| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let carrier = (source as NSString).range(of: "| Name").location
        for (command, expected) in [
            (#selector(NSResponder.cancelOperation(_:)), (source as NSString).range(of: "After.").location),
            (#selector(NSResponder.insertBacktab(_:)), "Before".utf16.count)
        ] {
            let host = try editor(source: source)
            let view = host.container.textView
            let field = try openField(in: host, row: 0, carrier: carrier)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            if command == #selector(NSResponder.cancelOperation(_:)) {
                input.insertText("Draft", replacementRange: NSRange(location: 0, length: input.string.utf16.count))
            }

            input.doCommand(by: command)

            XCTAssertTrue(host.window.firstResponder === view)
            XCTAssertEqual(view.selectedRange(), NSRange(location: expected, length: 0))
            XCTAssertEqual(view.string, source)
        }
    }

    func testEscapeAndBacktabInAnIsolatedTableKeepTheCellFocused() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let host = try editor(source: source)
        let view = host.container.textView
        let field = try openField(in: host, row: 0)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)

        input.insertText(" draft", replacementRange: NSRange(location: 4, length: 0))
        input.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(input.string, "Name")
        XCTAssertTrue(host.window.firstResponder === input)

        input.insertText(" #", replacementRange: NSRange(location: 4, length: 0))
        input.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "Name", with: "Name #"))
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertTrue(view.activeTableCellField === field)
    }

    func testReturnAddsAParagraphAfterTheLastTableInOneUndoStep() throws {
        for (suffix, additional) in [("", "\r\n\r\n"), ("\r\n", "\r\n"), ("\r\n\r\n", ""), ("\r\n  ", "\r\n")] {
            let source = "Before\r\n\r\n| Name | Value |\r\n| --- | --- |\r\n| Alpha | 1 |" + suffix
            let host = try editor(source: source)
            let view = host.container.textView
            let carrier = (source as NSString).range(of: "| Name").location
            let field = try openField(in: host, row: 1, carrier: carrier)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.insertText("茶🍵", replacementRange: NSRange(location: 0, length: 5))

            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

            let expected = source.replacingOccurrences(of: "Alpha", with: "茶🍵") + additional
            guard host.window.firstResponder === view else {
                XCTFail("Return must focus the paragraph after the table")
                continue
            }
            XCTAssertNil(view.activeTableCellField)
            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            XCTAssertEqual(view.selectedRange(), NSRange(location: expected.utf16.count, length: 0))

            let undo = try XCTUnwrap(view.undoManager)
            undo.undo()
            XCTAssertEqual(Array(view.string.utf8), Array(source.utf8))
            let restored = try XCTUnwrap(view.activeTableCellField)
            XCTAssertEqual(restored.editContext?.displayRow, 1)
            XCTAssertEqual(restored.editContext?.column, 0)
            XCTAssertTrue(host.window.firstResponder === restored.currentEditor())
            restored.performDocumentHistory(redo: true)
            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            XCTAssertTrue(host.window.firstResponder === view)
            XCTAssertEqual(view.selectedRange(), NSRange(location: expected.utf16.count, length: 0))

            view.insertText("Next | prose", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(Array(view.string.utf8), Array((expected + "Next | prose").utf8))
            host.container.applyMarkdownRendering(preservingSelection: true)
            let rendered = try XCTUnwrap(view.frozenTableBlock(containing: carrier))
            XCTAssertLessThan(NSMaxRange(rendered), (view.string as NSString).range(of: "Next | prose").location)
        }
    }

    func testTerminalReturnPublishesTheCompletedEditOnce() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let host = try editor(source: source)
        let view = host.container.textView
        var document = source
        var writes: [String] = []
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { document }, set: { value in
            document = value
            writes.append(value)
        }))
        view.delegate = coordinator
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Edited", replacementRange: NSRange(location: 0, length: 5))

        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

        XCTAssertEqual(writes, [source.replacingOccurrences(of: "Alpha", with: "Edited") + "\n\n"])
        withExtendedLifetime(coordinator) {}
    }

    func testTabFromLastCellPublishesDraftAndNewRowAsOneUndoStep() throws {
        let examples = [
            ("Before\n\n| Name | Value |\n| --- | --- |\n| Alpha | 1 |", "\n|    |    |", "\n\nAfter."),
            (
                "Before\r\n\r\n>> | Name | Value |\n> > | --- | --- |\r\n>> | Alpha | 1 |",
                "\r\n>> |    |    |",
                "\r\n\r\nAfter."
            )
        ]
        for (table, appendedRow, suffix) in examples {
            let source = table + suffix
            let expected = table.replacingOccurrences(of: "Alpha | 1", with: "Alpha | 茶🍵") + appendedRow + suffix
            let host = try editor(source: source)
            let view = host.container.textView
            let carrier = (source as NSString).range(of: "| Name").location
            var document = source
            var writes: [String] = []
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { document }, set: { value in
                document = value
                writes.append(value)
            }))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            let field = try openField(in: host, row: 1, column: 1, carrier: carrier)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.insertText("茶🍵", replacementRange: NSRange(location: 0, length: 1))

            input.doCommand(by: #selector(NSResponder.insertTab(_:)))

            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            XCTAssertEqual(writes, [expected])
            let appended = try XCTUnwrap(view.activeTableCellField)
            XCTAssertEqual(appended.editContext?.displayRow, 2)
            XCTAssertEqual(appended.editContext?.column, 0)
            XCTAssertTrue(host.window.firstResponder === appended.currentEditor())

            writes.removeAll()
            XCTAssertTrue(host.window.firstResponder?.tryToPerform(NSSelectorFromString("undo:"), with: nil) == true)
            XCTAssertEqual(Array(view.string.utf8), Array(source.utf8))
            XCTAssertEqual(writes, [source])
            let previous = try XCTUnwrap(view.activeTableCellField)
            XCTAssertEqual(previous.editContext?.displayRow, 1)
            XCTAssertEqual(previous.editContext?.column, 1)
            XCTAssertTrue(host.window.firstResponder === previous.currentEditor())

            writes.removeAll()
            XCTAssertTrue(host.window.firstResponder?.tryToPerform(NSSelectorFromString("redo:"), with: nil) == true)
            XCTAssertEqual(Array(view.string.utf8), Array(expected.utf8))
            XCTAssertEqual(writes, [expected])
            let redone = try XCTUnwrap(view.activeTableCellField)
            XCTAssertEqual(redone.editContext?.displayRow, 2)
            XCTAssertEqual(redone.editContext?.column, 0)
            XCTAssertTrue(host.window.firstResponder === redone.currentEditor())
        }
    }

    func testVetoedLastCellTabKeepsTheDraftInTheFocusedCell() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let host = try editor(source: source)
        let view = host.container.textView
        let rejected = MarkdownTextViewDenyingChangeDelegate(deniedRange: (source as NSString).range(of: "1 |"))
        view.delegate = rejected
        defer { withExtendedLifetime(rejected) {} }
        let field = try openField(in: host, row: 1, column: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Draft", replacementRange: NSRange(location: 0, length: 1))

        input.doCommand(by: #selector(NSResponder.insertTab(_:)))

        XCTAssertEqual(view.string, source)
        XCTAssertTrue(view.activeTableCellField === field)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.string, "Draft")
        XCTAssertTrue(input.undoManager?.canUndo == true)
    }

    func testTabAppendsARowAfterSavingAVirtualCellInAHeaderlessTable() throws {
        let source = "| --- | --- |\n| Alpha |"
        let host = try editor(source: source)
        let view = host.container.textView
        let field = try openField(in: host, row: 0, column: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Tea | coffee\nWater", replacementRange: NSRange(location: 0, length: 0))

        input.doCommand(by: #selector(NSResponder.insertTab(_:)))

        XCTAssertEqual(view.string, "| --- | --- |\n| Alpha | Tea \\| coffee<br>Water |\n|    |    |")
        let appended = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(appended.editContext?.displayRow, 1)
        XCTAssertEqual(appended.editContext?.column, 0)
        XCTAssertTrue(host.window.firstResponder === appended.currentEditor())
    }

    func testTerminalReturnRevealsTheBlankParagraphBelowTheGrid() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        for theme: EditorTheme in [.daylight, .midnight] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let view = host.container.textView
            let field = try openField(in: host, row: 1)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)

            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: 0)).rect
            let screen = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            let caret = view.convert(host.window.convertFromScreen(screen), from: nil)
            XCTAssertEqual(view.string, source + "\n\n")
            XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count + 2, length: 0))
            XCTAssertGreaterThan(caret.height, 8)
            XCTAssertGreaterThanOrEqual(caret.minY, grid.maxY)
            XCTAssertTrue(view.visibleRect.contains(caret))
            try capture(host, name: "terminal-table-return-" + theme.name.lowercased())
        }
    }

    func testRedoRevealsTheParagraphAfterUndoRestoresAnOffscreenCell() throws {
        let source = "| Name | Value |\n| --- | --- |\n"
            + (1...16).map { "| Row \($0) | \($0) |" }.joined(separator: "\n")
        let host = try editor(source: source)
        let view = host.container.textView
        host.window.setContentSize(NSSize(width: 380, height: 245))
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        let field = try openField(in: host, row: 0)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        let restored = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === restored)

        XCTAssertTrue(restored.tryToPerform(NSSelectorFromString("redo:"), with: nil))

        let screen = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        let caret = view.convert(host.window.convertFromScreen(screen), from: nil)
        XCTAssertEqual(view.string, source + "\n\n")
        XCTAssertTrue(host.window.firstResponder === view)
        XCTAssertGreaterThan(caret.height, 8)
        XCTAssertTrue(view.visibleRect.contains(caret))
    }

    func testExitingATableBesideCodePreservesTheFenceDelimiters() throws {
        let table = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let code = "```swift\nlet value = 1\n```"
        for forward in [true, false] {
            let source = forward ? table + "\n" + code : code + "\n" + table
            let host = try editor(source: source)
            let view = host.container.textView
            let field = try openField(in: host, row: 0, carrier: (source as NSString).range(of: "| Name").location)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.doCommand(
                by: forward
                    ? #selector(NSResponder.insertNewline(_:))
                    : #selector(NSResponder.insertBacktab(_:))
            )

            XCTAssertTrue(host.window.firstResponder === view)
            view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, source.replacingOccurrences(
                of: "let value = 1",
                with: forward
                    ? "Xlet value = 1"
                    : "let value = 1X"
            ))
        }
    }

    func testLeavingATableBesideQuotedCodeKeepsTheQuoteAndBothFences() throws {
        let table = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let code = "> > ```swift\n> > let value = 1\n> > ```"
        for forward in [true, false] {
            let source = forward ? table + "\n\n" + code : code + "\n\n" + table
            let host = try editor(source: source)
            let view = host.container.textView
            let carrier = (source as NSString).range(of: "| Name").location
            let field = try openField(in: host, row: 0, carrier: carrier)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.doCommand(
                by: forward
                    ? #selector(NSResponder.insertNewline(_:))
                    : #selector(NSResponder.insertBacktab(_:))
            )

            XCTAssertTrue(host.window.firstResponder === view)
            view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, source.replacingOccurrences(
                of: "let value = 1",
                with: forward
                    ? "Xlet value = 1"
                    : "let value = 1X"
            ))
        }
    }

    func testReturnCreatesAParagraphBeforeTheNextRuleWhenNoTextFollows() throws {
        let table = "| Name | Value |\r\n| --- | --- |\r\n| Alpha | 1 |"
        let appearances: [(EditorTheme, String)] = [(.daylight, ""), (.midnight, "Before\r\n\r\n")]
        for (theme, priorText) in appearances {
            let source = priorText + table + "\r\n\r\n***"
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let view = host.container.textView
            let carrier = priorText.utf16.count
            let field = try openField(in: host, row: 1, carrier: carrier)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.insertText("茶🍵", replacementRange: NSRange(location: 0, length: 5))
            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

            let savedTable = priorText + table.replacingOccurrences(of: "Alpha", with: "茶🍵")
            let saved = savedTable + "\r\n\r\n\r\n\r\n***"
            guard host.window.firstResponder === view else {
                XCTFail("Return must open a paragraph after the table")
                continue
            }
            let destination = NSRange(location: savedTable.utf16.count + 4, length: 0)
            XCTAssertEqual(Array(view.string.utf8), Array(saved.utf8))
            XCTAssertEqual(view.selectedRange(), destination)
            let undo = try XCTUnwrap(view.undoManager)
            undo.undo()
            XCTAssertEqual(Array(view.string.utf8), Array(source.utf8))
            let restored = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
            XCTAssertTrue(host.window.firstResponder === restored)
            XCTAssertTrue(restored.tryToPerform(NSSelectorFromString("redo:"), with: nil))
            XCTAssertEqual(view.selectedRange(), destination)
            XCTAssertTrue(view.tableToolbar?.isHidden ?? true)
            let screen = view.firstRect(forCharacterRange: destination, actualRange: nil)
            let caret = view.convert(host.window.convertFromScreen(screen), from: nil)
            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect
            XCTAssertGreaterThan(caret.height, 8)
            XCTAssertGreaterThanOrEqual(caret.minY, grid.maxY)
            XCTAssertTrue(view.visibleRect.contains(caret))

            view.insertText("Between", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, savedTable + "\r\n\r\nBetween\r\n\r\n***")
            XCTAssertNotEqual(host.container.textVersion, host.container.lastRenderedTextVersion)
            let typingScreen = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            let typingCaret = view.convert(host.window.convertFromScreen(typingScreen), from: nil)
            let rule = try XCTUnwrap(view.thematicBreakRuleRects(in: view.visibleRect).first)
            XCTAssertGreaterThan(rule.minY, typingCaret.maxY, "The old rule offset must never cross newly typed prose")
            host.container.applyMarkdownRendering(preservingSelection: true)
            try capture(host, name: "table-before-rule-" + theme.name.lowercased(), visibleOnly: true)
        }
    }

    func testReturningFromATableKeepsMixedLineEndingsOutsideTheWritingLine() throws {
        let table = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        let fixtures = [
            (following: "\n\r***", beforeCaret: "\n\r", afterCaret: "\r\n\r\n***"),
            (following: "\r \n\n---", beforeCaret: "\r \n", afterCaret: "\r\n\n---"),
        ]
        for fixture in fixtures {
            let host = try editor(source: table + fixture.following)
            let view = host.container.textView
            let field = try openField(in: host, row: 1)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

            XCTAssertTrue(host.window.firstResponder === view)
            let beforeCaret = table + fixture.beforeCaret
            XCTAssertEqual(view.selectedRange(), NSRange(location: beforeCaret.utf16.count, length: 0))
            XCTAssertEqual(Array(view.string.utf8), Array((beforeCaret + fixture.afterCaret).utf8))
            view.insertText("Between", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, beforeCaret + "Between" + fixture.afterCaret)

            host.container.applyMarkdownRendering(preservingSelection: true)
            let rule = try XCTUnwrap(view.string.last.map { String(repeating: String($0), count: 3) })
            let ruleRange = (view.string as NSString).range(of: rule, options: .backwards)
            XCTAssertTrue(view.hasGeneratedBlockLine(at: ruleRange.location))
        }
    }

    func testEscapeAndBacktabCanReuseAnExistingBlankParagraph() throws {
        let table = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |"
        for (suffix, additionalBeforeCaret) in [("\n\n", 2), ("\n\n\n\n***", 2)] {
            for action in [#selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.insertBacktab(_:))] {
                let source = table + suffix
                let host = try editor(source: source)
                let view = host.container.textView
                let field = try openField(in: host, row: 0)
                let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
                input.doCommand(by: action)

                XCTAssertTrue(host.window.firstResponder === view)
                XCTAssertNil(view.activeTableCellField)
                XCTAssertEqual(
                    view.selectedRange(),
                    NSRange(location: table.utf16.count + additionalBeforeCaret, length: 0)
                )
                XCTAssertEqual(view.string, source)
            }
        }
    }

    func testReturningFromATableSkipsRenderedMathAndTypesInFollowingProse() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\n$$\nx^2\n$$\n\nAfter."
        let host = try editor(source: source)
        let view = host.container.textView
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)

        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        view.insertText("Next ", replacementRange: NSRange(location: NSNotFound, length: 0))

        XCTAssertEqual(view.string, source.replacingOccurrences(of: "After.", with: "Next After."))
    }

    func testReturnRevealsAnOffscreenDestinationBeforeTheNextKeystroke() throws {
        let source = "| Name | Value |\n| --- | --- |\n"
            + (1...16).map { "| Row \($0) | \($0) |\n" }.joined() + "\nAfter."
        for theme: EditorTheme in [.daylight, .midnight] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let view = host.container.textView
            host.window.setContentSize(NSSize(width: 380, height: 245))
            host.container.layoutSubtreeIfNeeded()
            host.container.applyMarkdownRendering(preservingSelection: true)
            let field = try openField(in: host, row: 0)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let beginning = host.container.scrollView.contentView.bounds.origin.y
            let target = NSRange(location: (source as NSString).range(of: "After.").location, length: 0)
            func caretFrame() -> CGRect {
                let screen = view.firstRect(forCharacterRange: target, actualRange: nil)
                return view.convert(host.window.convertFromScreen(screen), from: nil)
            }
            XCTAssertFalse(view.visibleRect.contains(caretFrame()))

            input.doCommand(by: #selector(NSResponder.insertNewline(_:)))

            XCTAssertTrue(host.window.firstResponder === view)
            XCTAssertEqual(view.selectedRange(), target)
            XCTAssertTrue(view.visibleRect.contains(caretFrame()))
            XCTAssertGreaterThan(host.container.scrollView.contentView.bounds.origin.y, beginning)
            try capture(host, name: "table-exit-" + theme.name.lowercased(), visibleOnly: true)
        }
    }

    func testFinishingCellForDocumentCommandRestoresItsResponder() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        let view = host.container.textView
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Beta", replacementRange: NSRange(location: 0, length: 5))
        XCTAssertTrue(host.window.firstResponder === input)

        NotificationCenter.default.post(name: .commitHiMarkdownPendingEditorEdits, object: host.window)

        XCTAssertTrue(host.window.firstResponder === view)
        XCTAssertNil(view.activeTableCellField)
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "Alpha", with: "Beta"))
    }

    func testImmediateTypingAfterTabReachesTheNextCell() throws {
        let host = try editor(source: "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter.")
        let view = host.container.textView
        var focus: MarkdownEditorFocus?
        host.container.editorFocusChanged = { focus = $0 }
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Edited", replacementRange: NSRange(location: 0, length: 5))
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))
        let next = try XCTUnwrap(view.activeTableCellField)
        let nextInput = try XCTUnwrap(next.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === nextInput)
        XCTAssertEqual(next.editContext?.column, 1)
        XCTAssertEqual(focus, .tableCell)
        nextInput.insertText("2", replacementRange: nextInput.selectedRange())
        nextInput.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertTrue(view.string.contains("| Edited | 12 |"), view.string)
        XCTAssertEqual(focus, .document)
    }

    func testTabIntoAPartlyVisibleTallCellRevealsItsInsertionLine() throws {
        let lines = (1...24).map { "Entry \($0)" }
        let source = "| Name | Value |\n| --- | --- |\n| " + lines.joined(separator: "<br>") + " | 1 |\n\nAfter."
        let host = try editor(source: source)
        host.window.setContentSize(NSSize(width: 380, height: 235))
        host.container.layoutSubtreeIfNeeded()
        let view = host.container.textView
        let header = try openField(in: host, row: 0, column: 1)
        host.container.scrollView.contentView.scroll(to: .zero)
        let initialX = view.visibleRect.minX
        let target = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(view.visibleRect.intersects(target.cellFrame))
        XCTAssertGreaterThan(target.cellFrame.maxY, view.visibleRect.maxY + 40)

        let input = try XCTUnwrap(header.currentEditor() as? NSTextView)
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))

        let field = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(field.editContext?.displayRow, 1)
        XCTAssertEqual(field.editContext?.column, 0)
        let active = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let selection = active.selectedRange()
        XCTAssertEqual(selection, NSRange(location: lines.joined(separator: "\n").utf16.count, length: 0))
        let manager = try XCTUnwrap(active.layoutManager)
        manager.ensureLayout(for: try XCTUnwrap(active.textContainer))
        let lastGlyph = manager.glyphIndexForCharacter(at: selection.location - 1)
        let line = manager.lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil)
            .offsetBy(dx: active.textContainerOrigin.x, dy: active.textContainerOrigin.y)
        let documentLine = view.convert(line, from: active)
        XCTAssertGreaterThan(documentLine.height, 0)
        XCTAssertGreaterThanOrEqual(documentLine.minY, view.visibleRect.minY - 1)
        XCTAssertLessThanOrEqual(documentLine.maxY, view.visibleRect.maxY + 1)
        XCTAssertEqual(view.visibleRect.minX, initialX)
        XCTAssertEqual(view.string, source)
        try capture(host, name: "tab-into-tall-cell", visibleOnly: true)
    }

    func testTabToAnAppendedRowRevealsTheEmptyCell() throws {
        let rows = (1...12).map { "| Row \($0) | Value \($0) |" }
        let source = "| Name | Value |\n| --- | --- |\n" + rows.joined(separator: "\n")
        let host = try editor(source: source)
        host.window.setContentSize(NSSize(width: 380, height: 235))
        host.container.layoutSubtreeIfNeeded()
        let view = host.container.textView
        let field = try openField(in: host, row: rows.count, column: 1)
        let clip = host.container.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: field.frame.maxY - clip.bounds.height))

        let current = try XCTUnwrap(field.currentEditor() as? NSTextView)
        current.doCommand(by: #selector(NSResponder.insertTab(_:)))

        let next = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(next.editContext?.displayRow, rows.count + 1)
        XCTAssertEqual(next.editContext?.column, 0)
        let entry = try XCTUnwrap(next.currentEditor() as? NSTextView)
        XCTAssertEqual(entry.string, "")
        let manager = try XCTUnwrap(entry.layoutManager)
        let line = manager.extraLineFragmentRect.offsetBy(
            dx: entry.textContainerOrigin.x,
            dy: entry.textContainerOrigin.y
        )
        let documentLine = view.convert(line, from: entry)
        XCTAssertGreaterThan(documentLine.height, 0)
        XCTAssertGreaterThanOrEqual(documentLine.minY, view.visibleRect.minY - 1)
        XCTAssertLessThanOrEqual(documentLine.maxY, view.visibleRect.maxY + 1)
        XCTAssertTrue(view.string.hasPrefix(source))
    }

    func testGrowingCellDraftKeepsItsLastLineVisibleInsideTheGrid() throws {
        let hardBreaks = (1...12).map { "\nNew line \($0)" }.joined()
        let softWrap = String(repeating: " A phrase with several words.", count: 12)
        let cases = [
            ("Compact", hardBreaks),
            ("Line 1<br>Line 2<br>Line 3", hardBreaks),
            ("Compact", softWrap)
        ]
        for (value, draft) in cases {
            let source = "| Name | Value |\n| --- | --- |\n| \(value) | Another cell |\n| Next | Row |\n\nAfter."
            let host = try editor(source: source)
            let view = host.container.textView
            let field = try openField(in: host, row: 1)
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
                XCTAssertGreaterThanOrEqual(documentLine.minY, originalFrame.minY - 1)
                XCTAssertLessThanOrEqual(documentLine.maxY, originalFrame.maxY + 1)
            }
            XCTAssertGreaterThan(try lineStarts(in: input).count, 1)
            try assertLastLineVisible()
            XCTAssertEqual(field.frame, originalFrame, "typing must keep neighboring rows in place")
            XCTAssertEqual(view.string, source, "the draft stays local until commit")
            if draft == softWrap {
                try capture(host, name: "wrapped-compact-cell-draft")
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

    func testTripleClickNearBottomOfTallCellKeepsTheClickedLineInView() async throws {
        let text = String(repeating: "A phrase with several words. ", count: 42) + "End."
        let source = "| Name | Value |\n| --- | --- |\n| \(text) | 1 |\n\nAfter."
        let host = try editor(source: source)
        host.window.setContentSize(NSSize(width: 380, height: 235))
        host.container.layoutSubtreeIfNeeded()
        let view = host.container.textView
        view.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        let clip = host.container.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: cell.cellFrame.maxY - clip.bounds.height + 12))
        host.container.forceVisibleTextLayout()
        let point = NSPoint(x: cell.cellFrame.minX + 20, y: cell.cellFrame.maxY - 14)
        let initialX = clip.bounds.origin.x
        XCTAssertTrue(view.visibleRect.contains(point))
        XCTAssertLessThan(cell.cellFrame.minY, view.visibleRect.minY)

        XCTAssertTrue(view.handleTableCellClick(at: point, clickCount: 3))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }

        let field = try XCTUnwrap(view.activeTableCellField)
        let active = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(active.selectedRange(), NSRange(location: 0, length: text.utf16.count))
        XCTAssertEqual(clip.bounds.origin.x, initialX, accuracy: 1)
        XCTAssertLessThan(cell.cellFrame.minY, view.visibleRect.minY)
        XCTAssertTrue(view.visibleRect.contains(point))
        XCTAssertEqual(view.string, source)
    }

    func testHorizontalArrowsAtOuterGridEdgesKeepEditingTheSameCell() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        for (row, column, position, command) in [
            (0, 0, 0, #selector(NSResponder.moveLeft(_:))),
            (1, 1, 1, #selector(NSResponder.moveRight(_:)))
        ] {
            let host = try editor(source: source)
            let field = try openField(in: host, row: row, column: column)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.setSelectedRange(NSRange(location: position, length: 0))
            input.doCommand(by: command)
            XCTAssertTrue(host.container.textView.activeTableCellField === field)
            XCTAssertTrue(host.window.firstResponder === input)
            XCTAssertEqual(host.container.textView.string, source)
        }
    }

    func testVerticalArrowsStayWithinWrappedCellUntilItsVisualEdge() throws {
        for (command, line): (Selector, Int) in [
            (#selector(NSResponder.moveDown(_:)), 0),
            (#selector(NSResponder.moveUp(_:)), 1)
        ] {
            let source = "| Name | Value |\n| --- | --- |\n| \(longCell) | 1 |\n| Next | 2 |\n\nAfter."
            let host = try editor(source: source)
            let field = try openField(in: host, row: 1)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let starts = try lineStarts(in: input)
            XCTAssertGreaterThan(starts.count, 2, "exercise actual wrapped layout")
            guard starts.count > 2 else { return }
            input.setSelectedRange(
                NSRange(location: starts[line] + 1, length: 0),
                affinity: .downstream,
                stillSelecting: false
            )

            let handled = field.control(field, textView: input, doCommandBy: command)

            XCTAssertFalse(handled, "native caret movement must handle an adjacent visual line")
            XCTAssertTrue(host.container.textView.activeTableCellField === field)
            XCTAssertEqual(Array(host.container.textView.string.utf8), Array(source.utf8))
            if !handled {
                if command == #selector(NSResponder.moveDown(_:)) { input.moveDown(nil) } else { input.moveUp(nil) }
                let target = line == 0 ? 1 : 0
                XCTAssertGreaterThanOrEqual(input.selectedRange().location, starts[target])
                XCTAssertLessThan(input.selectedRange().location, starts[target + 1])
            }
            host.container.textView.dismissTableCellEditor(commit: false)
        }
    }

    func testEditingRealCellBreaksUnderAppKitPreservesAdjacentCellsOnCommit() throws {
        let source = "| Notes | Next |\n| --- | --- |\n| First<BR />第二行 | Ready |\n"
        let host = try editor(source: source)
        try capture(host, name: "multiline-cell-reading")
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(input.string, "First\n第二行")
        try capture(host, name: "multiline-cell-editing")
        input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
        XCTAssertTrue(field.control(field, textView: input, doCommandBy: #selector(NSResponder.insertLineBreak(_:))))
        input.insertText("Third", replacementRange: input.selectedRange())
        XCTAssertEqual(input.string, "First\n第二行\nThird")
        XCTAssertTrue(field.control(field, textView: input, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(
            host.container.textView.string,
            source.replacingOccurrences(of: "第二行", with: "第二行<br>Third") + "\n"
        )
        host.container.textView.undoManager?.undo()
        XCTAssertEqual(host.container.textView.string, source)
    }

    func testCellEditorKeepsOrdinaryWordsWholeAndMatchesGridLineBreaks() throws {
        let host = try editor(source: "| Name | Value |\n| --- | --- |\n| \(longCell) | 1 |\n\nAfter.")
        try capture(host, name: "word-wrap-reading")
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setSelectedRange(NSRange(location: 0, length: 0))
        let starts = try lineStarts(in: input)
        XCTAssertGreaterThan(starts.count, 2)
        let source = input.string as NSString
        for start in starts.dropFirst() {
            let before = source.character(at: start - 1)
            let after = source.character(at: start)
            XCTAssertFalse((65...122).contains(before) && (65...122).contains(after), "a word that fits must not split")
        }
        let context = try XCTUnwrap(field.editContext)
        let styled = host.container.renderer.styledTableCell(longCell, isHeader: false)
        let storage = NSTextStorage(attributedString: MarkdownTableGridLayout.wrappedCell(styled, alignment: .left))
        let manager = NSLayoutManager()
        let width = context.cellFrame.width / context
            .cellScale - 2 * (MarkdownTableGridLayout.defaultBorder + context.horizontalPadding)
        let container = NSTextContainer(size: NSSize(width: width, height: 100_000))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        var gridStarts: [Int] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(
            location: 0,
            length: manager.numberOfGlyphs
        )) { _, _, _, glyphs, _ in
            gridStarts.append(manager.characterIndexForGlyph(at: glyphs.location))
        }
        XCTAssertEqual(
            starts,
            gridStarts,
            "editing and reading wrap at the same words at display scale \(host.window.backingScaleFactor) and width \(width)"
        )
        try capture(host, name: "word-wrap-editing")
    }

    func testVerticalArrowWithASelectionKeepsNativeSelectionBehavior() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n| Beta | 2 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setSelectedRange(NSRange(location: 0, length: 3))
        XCTAssertFalse(field.control(field, textView: input, doCommandBy: #selector(NSResponder.moveDown(_:))))
        XCTAssertTrue(host.container.textView.activeTableCellField === field)
    }

    func testInlineFormattingTargetsTheCellDraftAndAcceptsComposition() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setSelectedRange(NSRange(location: 0, length: 5))
        host.container.applyUnderlineStyle()
        XCTAssertEqual(input.string, "<u>Alpha</u>")
        host.container.applyUnderlineStyle()
        XCTAssertEqual(input.string, "Alpha")
        input.setMarkedText(
            "中文",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: 0, length: 5)
        )
        XCTAssertTrue(input.hasMarkedText())
        host.container.applyStrongStyle()
        XCTAssertFalse(input.hasMarkedText())
        XCTAssertEqual(input.string, "中文****")
        input.insertText("好", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(input.string, "中文**好**")
        XCTAssertEqual(host.container.textView.string, source)
        input.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(host.container.textView.string, source.replacingOccurrences(of: "Alpha", with: "中文**好**"))
    }

    func testNavigationAndCommitKeysLeaveInputMethodCompositionToTheSystem() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setMarkedText(
            "中",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 0, length: 5)
        )
        XCTAssertTrue(input.hasMarkedText())
        for command in [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)),
                        #selector(NSResponder.insertBacktab(_:)), #selector(NSResponder.moveUp(_:)),
                        #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveLeft(_:)),
                        #selector(NSResponder.moveRight(_:)), #selector(NSResponder.cancelOperation(_:))] {
            XCTAssertFalse(field.control(field, textView: input, doCommandBy: command))
            XCTAssertTrue(input.hasMarkedText())
            XCTAssertTrue(host.container.textView.activeTableCellField === field)
            XCTAssertEqual(Array(host.container.textView.string.utf8), Array(source.utf8))
        }
    }

    func testVerticalArrowAtCellEdgeCommitsAndOpensTheAdjacentRow() async throws {
        for forward in [false, true] {
            let source = "| Name | Value |\n| --- | --- |\n| \(longCell) | 1 |\n| \(longCell) | 2 |\n\nAfter."
            let host = try editor(source: source)
            let field = try openField(in: host, row: forward ? 1 : 2)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.setSelectedRange(NSRange(location: 0, length: 0))
            input.insertText("Edited ", replacementRange: input.selectedRange())
            input.setSelectedRange(NSRange(location: forward ? input.string.utf16.count : 0, length: 0))
            let command = forward ? #selector(NSResponder.moveDown(_:)) : #selector(NSResponder.moveUp(_:))
            XCTAssertTrue(field.control(field, textView: input, doCommandBy: command))
            for _ in 0..<50 where host.container.textView.activeTableCellField == nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            let next = try XCTUnwrap(host.container.textView.activeTableCellField)
            XCTAssertEqual(next.editContext?.displayRow, forward ? 2 : 1)
            XCTAssertEqual(next.editContext?.column, 0)
            XCTAssertTrue(host.window.firstResponder === next.currentEditor())
            XCTAssertEqual(host.container.textView.string.components(separatedBy: "Edited ").count, 2)
            host.container.textView.dismissTableCellEditor(commit: false)
        }
    }

    func testSoftWrapAffinityUsesTheVisualSideOfTheCaret() throws {
        let host = try editor(source: "| Name | Value |\n| --- | --- |\n| \(longCell) | 1 |\n\nAfter.")
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let starts = try lineStarts(in: input)
        XCTAssertGreaterThan(starts.count, 2)
        guard starts.count > 2 else { return }
        // One offset can be the end of line 1 or the start of line 2.
        input.setSelectedRange(NSRange(location: starts[1], length: 0), affinity: .upstream, stillSelecting: false)
        XCTAssertFalse(field.canMoveVerticallyWithinCell(input, forward: false))
        input.setSelectedRange(NSRange(location: starts[1], length: 0), affinity: .downstream, stillSelecting: false)
        XCTAssertTrue(field.canMoveVerticallyWithinCell(input, forward: false))
    }

    func testVerticalArrowsKeepTheCaretColumnAcrossRows() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alphabet | 1 |\n| I | 2 |\n|   | 3 |\n| Alphabet | 4 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let selection = NSRange(location: 5, length: 0)
        input.setSelectedRange(selection)

        var current = input
        for (row, caret) in [(2, 1), (3, 0), (4, 5), (3, 0), (2, 1), (1, 5)] {
            let command = row > (host.container.textView.activeTableCellField?.editContext?.displayRow ?? 0)
                ? #selector(NSResponder.moveDown(_:))
                : #selector(NSResponder.moveUp(_:))
            current.doCommand(by: command)
            let adjacent = try XCTUnwrap(host.container.textView.activeTableCellField)
            current = try XCTUnwrap(adjacent.currentEditor() as? NSTextView)
            XCTAssertEqual(adjacent.editContext?.displayRow, row)
            XCTAssertEqual(current.selectedRange(), NSRange(location: caret, length: 0), "row \(row)")
        }
        XCTAssertEqual(host.container.textView.string, source)
    }

    func testUpIntoAWrappedCellArrivesOnItsBottomVisualLine() throws {
        let source = "| Name | Value |\n| --- | --- |\n| \(longCell) | 1 |\n| Ready | 2 |\n\nAfter."
        for theme: EditorTheme in [.daylight, .midnight] {
            let settings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            let host = try editor(source: source, settings: settings)
            let field = try openField(in: host, row: 2)
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            input.setSelectedRange(NSRange(location: 2, length: 0))

            input.doCommand(by: #selector(NSResponder.moveUp(_:)))
            let next = try XCTUnwrap(host.container.textView.activeTableCellField)
            let nextInput = try XCTUnwrap(next.currentEditor() as? NSTextView)
            let starts = try lineStarts(in: nextInput)
            XCTAssertGreaterThan(starts.count, 2)
            XCTAssertEqual(next.editContext?.displayRow, 1)
            XCTAssertGreaterThan(nextInput.selectedRange().location, try XCTUnwrap(starts.last))
            XCTAssertLessThan(nextInput.selectedRange().location, nextInput.string.utf16.count)
            XCTAssertEqual(host.container.textView.string, source)
            try capture(host, name: "vertical-cell-arrow-" + theme.name.lowercased())
        }
    }

    func testUpAtTheStartOfAHardLineStaysInTheCell() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha<br>Beta | 1 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setSelectedRange(NSRange(location: 6, length: 0), affinity: .upstream, stillSelecting: false)

        input.doCommand(by: #selector(NSResponder.moveUp(_:)))

        XCTAssertTrue(host.container.textView.activeTableCellField === field)
        XCTAssertLessThan(input.selectedRange().location, 6)
        XCTAssertEqual(host.container.textView.string, source)
    }

    func testVerticalColumnSurvivesNativeMovementThroughAShortLineInAQuotedCell() throws {
        let source = "> > | Name | Count |\n>>| --- | ---: |\n> > | One | 12345678 |\n>>| Two | 12345678<br>9 |\n> > | Three | 12345678 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 3, column: 1, carrier: 4)
        var input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let command = #selector(NSResponder.moveUp(_:))
        let caret = NSRange(location: 5, length: 0)
        input.setSelectedRange(caret)

        input.doCommand(by: command)
        let middle = try XCTUnwrap(host.container.textView.activeTableCellField)
        input = try XCTUnwrap(middle.currentEditor() as? NSTextView)
        XCTAssertEqual(middle.editContext?.displayRow, 2)
        XCTAssertEqual(input.selectedRange(), NSRange(location: 9, length: 0))

        input.doCommand(by: command)
        XCTAssertTrue(host.container.textView.activeTableCellField === middle)
        XCTAssertEqual(input.selectedRange(), caret)

        input.doCommand(by: command)
        let first = try XCTUnwrap(host.container.textView.activeTableCellField)
        XCTAssertEqual(first.editContext?.displayRow, 1)
        XCTAssertEqual(first.currentEditor()?.selectedRange, caret)
        XCTAssertEqual(host.container.textView.string, source)
    }

    func testDocumentSwitchCancelsAnOpenOrQueuedCellEvenWhenTabsHaveIdenticalText() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        for fieldAlreadyOpen in [false, true] {
            let host = try editor(source: source)
            let view = host.container.textView
            host.container.installDocumentSession(UUID())
            if fieldAlreadyOpen {
                let field = try openField(in: host, row: 1)
                let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
                input.insertText("outgoing edit", replacementRange: NSRange(location: 0, length: 5))
            } else {
                view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0)
            }
            host.container.installDocumentSession(UUID())
            host.container.updateTextDeferringRender(source)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            XCTAssertNil(view.activeTableCellField)
            XCTAssertEqual(view.string, source)
        }
    }

    func testSourceEditWhileTabNavigationIsPendingKeepsFocusOutOfTheStaleCell() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        _ = try openField(in: host, row: 1)
        let view = host.container.textView
        view.navigateTableCellEditor(.forward)
        host.container.apply(
            replacementString: "Changed",
            replacementRange: NSRange(location: 2, length: 4),
            selectedRangeAfterEdit: NSRange(location: 0, length: 0)
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(view.activeTableCellField)
        XCTAssertTrue(view.string.hasPrefix("| Changed |"))
    }

    func testSavingAFieldWritesItsVisibleTextAndPreservesTheSelectionForMoreTyping() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        var document = MarkdownDocument.empty
        document.text = source
        let files = MarkdownFileService()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        try files.save(&document, to: url)
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { document.text }, set: { document.text = $0 }))
        host.container.textView.delegate = coordinator
        let field = try openField(in: host, row: 1)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("Beta 📝", replacementRange: NSRange(location: 0, length: 5))
        let selection = NSRange(location: 5, length: 2)
        editor.setSelectedRange(selection)
        XCTAssertTrue(field.hasPendingChanges)

        NotificationCenter.default.post(
            name: .commitHiMarkdownPendingEditorEdits,
            object: host.window,
            userInfo: [TableCellSaveOption.continueEditing: true]
        )
        try files.save(&document, to: url)
        XCTAssertEqual(
            try String(contentsOf: url, encoding: .utf8),
            source.replacingOccurrences(of: "Alpha", with: "Beta 📝")
        )
        let savedField = try XCTUnwrap(host.container.textView.activeTableCellField)
        let input = try XCTUnwrap(savedField.currentEditor() as? NSTextView)
        XCTAssertTrue(input === editor)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertFalse(savedField.hasPendingChanges)
        XCTAssertTrue(input.undoManager?.canUndo == true)
        input.insertText("again", replacementRange: input.selectedRange())
        XCTAssertTrue(savedField.control(
            savedField,
            textView: input,
            doCommandBy: #selector(NSResponder.cancelOperation(_:))
        ))
        XCTAssertEqual(document.text, try String(contentsOf: url, encoding: .utf8))
        withExtendedLifetime(coordinator) {}
    }

    func testSourceModeCommitIsNotReplacedByAnOlderViewSnapshot() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        var document = source
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { document }, set: { document = $0 }))
        host.container.textView.delegate = coordinator
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Beta", replacementRange: NSRange(location: 0, length: 5))

        // Applying behavior is synchronous and commits the field. The SwiftUI
        // view's pre-update source snapshot must not be reinstalled afterwards.
        host.container.applyBehaviorOptions(EditorBehaviorOptions(
            sourceCodeMode: true,
            typewriterMode: false,
            focusMode: false,
            activeLineHighlight: false
        ))
        host.container.updateTextDeferringRender(coordinator.currentText)
        XCTAssertEqual(document, source.replacingOccurrences(of: "Alpha", with: "Beta"))
        XCTAssertEqual(host.container.textView.string, document)
        withExtendedLifetime(coordinator) {}
    }

    func testCellEditorKeepsTheRenderedFontAndGridTextInset() throws {
        let settings = EditorRenderSettings(
            bodyFontSize: 23,
            lineHeightMultiple: 1.18,
            bodyFontName: "Georgia",
            palette: ThemePalette(theme: .sepia)
        )
        let host = try editor(source: "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter.", settings: settings)
        for row in [0, 1] {
            let field = try openField(in: host, row: row)
            let context = try XCTUnwrap(field.editContext)
            let styled = host.container.renderer.styledTableCell(field.stringValue, isHeader: row == 0)
            let renderedFont = try XCTUnwrap(styled.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            XCTAssertEqual(field.font?.familyName, renderedFont.familyName)
            XCTAssertEqual(
                try XCTUnwrap(field.font).pointSize,
                renderedFont.pointSize * context.cellScale,
                accuracy: 0.01
            )
            let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let textOrigin = host.container.textView.convert(input.textContainerOrigin, from: input)
            let expectedX = context.cellFrame
                .minX + (context.horizontalPadding + MarkdownTableGridLayout.defaultBorder) * context.cellScale
            XCTAssertEqual(textOrigin.x + (input.textContainer?.lineFragmentPadding ?? 0), expectedX, accuracy: 0.5)
            host.container.textView.dismissTableCellEditor(commit: false)
        }
    }

    func testWindowResizeKeepsTheActiveCellOverItsGridAndPreservesTheDraft() async throws {
        let source = "| Name | Value |\n| --- | --- |\n| \(longCell) | Original |\n\nAfter."
        let host = try editor(source: source)
        let view = host.container.textView
        view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 1)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("**Draft 📝**", replacementRange: NSRange(location: 0, length: 8))
        let selection = NSRange(location: 8, length: 2)
        input.setSelectedRange(selection)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        func draftFont(at index: Int) throws -> NSFont {
            let storage = try XCTUnwrap(input.textStorage)
            return try XCTUnwrap(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
        }
        XCTAssertLessThan(try draftFont(at: 0).pointSize, 1)
        XCTAssertTrue(try draftFont(at: 3).fontDescriptor.symbolicTraits.contains(.bold))
        let oldFrame = field.frame
        let toolbar = try XCTUnwrap(view.tableToolbar)
        let oldToolbarFrame = toolbar.frame
        XCTAssertGreaterThanOrEqual(oldToolbarFrame.minX, view.visibleRect.minX)
        XCTAssertLessThanOrEqual(oldToolbarFrame.maxX, view.visibleRect.maxX)
        host.window.setContentSize(NSSize(width: 850, height: 700))
        host.container.layoutSubtreeIfNeeded()
        for _ in 0..<100 where host.container.isDeferringWidthTracking {
            try await Task.sleep(for: .milliseconds(10))
        }
        let context = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        XCTAssertNotEqual(context.cellFrame, oldFrame)
        XCTAssertEqual(field.frame, context.cellFrame)
        let textOrigin = view.convert(input.textContainerOrigin, from: input)
        let expectedX = context.cellFrame
            .minX + (context.horizontalPadding + MarkdownTableGridLayout.defaultBorder) * context.cellScale
        XCTAssertEqual(textOrigin.x + (input.textContainer?.lineFragmentPadding ?? 0), expectedX, accuracy: 0.5)
        XCTAssertNotEqual(toolbar.frame, oldToolbarFrame)
        let positionedToolbar = toolbar.frame
        view.updateTableToolbar()
        XCTAssertEqual(toolbar.frame, positionedToolbar)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertTrue(field.hasPendingChanges)
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(input.string, "**Draft 📝**")
        XCTAssertLessThan(try draftFont(at: 0).pointSize, 1, "A resize must keep the markers concealed")
        XCTAssertTrue(try draftFont(at: 3).fontDescriptor.symbolicTraits.contains(.bold))
        input.undoManager?.undo()
        XCTAssertEqual(input.string, "Original")
    }

    func testNarrowingWindowKeepsOverflowingDraftInsertionLineVisible() async throws {
        let paragraphs = (1...28).map { "Paragraph \($0) below the table." }.joined(separator: "\n\n")
        let source = "| Name | Value |\n| --- | --- |\n| Compact | Another cell |\n\n" + paragraphs
        let host = try editor(source: source)
        let view = host.container.textView
        host.window.setContentSize(NSSize(width: 720, height: 700))
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let draft = String(repeating: " A phrase with several words.", count: 16)
        input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
        input.insertText(draft, replacementRange: input.selectedRange())
        let originalWidth = field.frame.width
        let originalLines = try lineStarts(in: input).count

        host.window.setContentSize(NSSize(width: 340, height: 700))
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }

        XCTAssertLessThan(field.frame.width, originalWidth)
        XCTAssertGreaterThan(try lineStarts(in: input).count, originalLines)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.string, "Compact" + draft)
        let caret = input.selectedRange().location
        XCTAssertEqual(caret, input.string.utf16.count)
        guard caret > 0 else { return XCTFail("Expected the insertion point at the end of the draft") }
        let manager = try XCTUnwrap(input.layoutManager)
        let glyph = manager.glyphIndexForCharacter(at: caret - 1)
        let fragment = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            .offsetBy(dx: input.textContainerOrigin.x, dy: input.textContainerOrigin.y)
        let line = view.convert(fragment, from: input)
        XCTAssertGreaterThan(line.height, 0)
        XCTAssertGreaterThanOrEqual(line.minY, field.frame.minY - 1)
        XCTAssertLessThanOrEqual(line.maxY, field.frame.maxY + 1)
        XCTAssertLessThanOrEqual(fragment.maxY, input.visibleRect.maxY + 1)
        XCTAssertEqual(view.string, source)

        let fieldClip = try XCTUnwrap(input.superview as? NSClipView)
        fieldClip.scroll(to: .zero)
        let documentClip = host.container.scrollView.contentView
        documentClip.scroll(to: NSPoint(x: 0, y: 12))
        let documentY = documentClip.bounds.minY
        XCTAssertGreaterThan(documentY, 0)
        XCTAssertGreaterThan(fragment.maxY, input.visibleRect.maxY)
        field.revealInsertionLineAfterReflow(in: input)
        XCTAssertLessThanOrEqual(fragment.maxY, input.visibleRect.maxY + 1)
        XCTAssertEqual(documentClip.bounds.minY, documentY, accuracy: 1)
    }

    func testThemeChangeRecolorsTheActiveCellWithoutEndingComposition() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .daylight)
        )
        let host = try editor(source: source, settings: settings)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setMarkedText(
            "草稿",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: 0, length: 5)
        )
        let selection = input.selectedRange()
        let night = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        host.container.renderSettings = night
        let view = host.container.textView
        let context = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertEqual(field.backgroundColor, view.tableCellFieldBackground(for: context))
        XCTAssertEqual(field.textColor, night.palette.color(.text))
        XCTAssertEqual(
            input.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor,
            night.palette.color(.text)
        )
        XCTAssertEqual(input.insertionPointColor, view.insertionPointColor)
        XCTAssertEqual(
            input.selectedTextAttributes[.backgroundColor] as? NSColor,
            view.selectedTextAttributes[.backgroundColor] as? NSColor
        )
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertEqual(input.string, "草稿")
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertEqual(view.string, source)
    }

    func testSavingExpandedCellReflowsTheSameFieldAndKeepsItsTypingUndo() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let originalHeight = field.frame.height
        let originalTypingWidth = try XCTUnwrap(input.textContainer).size.width
        input.insertText(longCell, replacementRange: NSRange(location: 0, length: 5))

        func saveCell() {
            NotificationCenter.default.post(
                name: .commitHiMarkdownPendingEditorEdits,
                object: host.window,
                userInfo: [TableCellSaveOption.continueEditing: true]
            )
        }
        saveCell()
        let context = try XCTUnwrap(host.container.textView.makeTableCellContext(
            carrierLocation: 0,
            displayRow: 1,
            displayColumn: 0
        ))
        XCTAssertEqual(field.frame, context.cellFrame)
        XCTAssertGreaterThan(field.frame.height, originalHeight)
        let freshHost = try editor(source: host.container.textView.string)
        let freshField = try openField(in: freshHost, row: 1)
        let freshEditor = try XCTUnwrap(freshField.currentEditor() as? NSTextView)
        XCTAssertEqual(try lineStarts(in: input), try lineStarts(in: freshEditor))
        XCTAssertGreaterThan(try lineStarts(in: input).count, 1)
        input.undoManager?.undo()
        XCTAssertEqual(input.string, "Alpha")
        saveCell()
        XCTAssertEqual(host.container.textView.string, source)
        XCTAssertEqual(field.frame.height, originalHeight, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(input.textContainer).size.width, originalTypingWidth, accuracy: 0.5)
    }

    func testSavingDuringCompositionKeepsTheCellAndContinuesAtTheCaret() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n\nAfter."
        let host = try editor(source: source)
        let view = host.container.textView
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setMarkedText(
            "草稿",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: 0, length: 5)
        )
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertEqual(view.string, source)

        NotificationCenter.default.post(
            name: .commitHiMarkdownPendingEditorEdits,
            object: host.window,
            userInfo: [TableCellSaveOption.continueEditing: true]
        )

        XCTAssertEqual(view.string, source.replacingOccurrences(of: "Alpha", with: "草稿"))
        XCTAssertTrue(view.activeTableCellField === field)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertFalse(input.hasMarkedText())
        XCTAssertEqual(input.selectedRange(), NSRange(location: 2, length: 0))
        input.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(input.string, "草稿x")
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "Alpha", with: "草稿x"))
        XCTAssertEqual(view.activeTableCellField?.editContext?.column, 1)
    }

    func testSavingACompositionMatchingTheOriginalCellSkipsTheDocumentEdit() throws {
        let source = "| Name | Value |\n| --- | --- |\n| 原文 | 1 |\n\nAfter."
        let host = try editor(source: source)
        let field = try openField(in: host, row: 1)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let version = host.container.textVersion
        input.setMarkedText(
            "原文",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: 0, length: 2)
        )
        XCTAssertTrue(input.hasMarkedText())

        NotificationCenter.default.post(
            name: .commitHiMarkdownPendingEditorEdits,
            object: host.window,
            userInfo: [TableCellSaveOption.continueEditing: true]
        )

        XCTAssertFalse(input.hasMarkedText())
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(host.container.textVersion, version)
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(host.container.textView.activeTableCellField?.editContext?.column, 1)
        XCTAssertEqual(host.container.textVersion, version)
        XCTAssertEqual(host.container.textView.string, source)
    }

    func testShortCellRemainsVerticallyCenteredBesideAWrappedCell() throws {
        for theme: EditorTheme in [.daylight, .midnight, .sepia] {
            for headerless in [false, true] {
                let source = (headerless ? "" : "| Name | Value |\n") + "| --- | ---: |\n| First | 0 |\n| \(longCell) | 1 |\n\nAfter."
                let settings = EditorRenderSettings(
                    bodyFontSize: 17,
                    lineHeightMultiple: 1.18,
                    palette: ThemePalette(theme: theme)
                )
                let host = try editor(source: source, settings: settings)
                let name = "\(theme.name.lowercased())-\(headerless ? "headerless" : "headed")"
                try capture(host, name: name + "-reading")
                let field = try openField(in: host, row: headerless ? 1 : 2, column: 1)
                let context = try XCTUnwrap(field.editContext)
                let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
                input.setSelectedRange(NSRange(location: 1, length: 0))
                let manager = try XCTUnwrap(input.layoutManager)
                let container = try XCTUnwrap(input.textContainer)
                func assertCentered() {
                    manager.ensureLayout(for: container)
                    let text = manager.usedRect(for: container)
                    let origin = host.container.textView.convert(input.textContainerOrigin, from: input)
                    XCTAssertEqual(origin.y + text.midY, context.cellFrame.midY, accuracy: 0.5)
                }
                XCTAssertGreaterThan(context.cellFrame.height, manager.usedRect(for: container).height * 2)
                assertCentered()
                try capture(host, name: name + "-editing")
                input.insertText(
                    headerless ? "12" : "12 34 56",
                    replacementRange: NSRange(location: 0, length: input.string.utf16.count)
                )
                XCTAssertGreaterThan(try lineStarts(in: input).count, 1)
                assertCentered()
                try capture(host, name: name + "-typing")
                // Overflow may scroll the native field editor. Shrinking back
                // to one line must restore its centered, visible position.
                input.insertText(
                    String(repeating: "More text ", count: 10),
                    replacementRange: NSRange(location: 0, length: input.string.utf16.count)
                )
                input.insertText("1", replacementRange: NSRange(location: 0, length: input.string.utf16.count))
                assertCentered()
                XCTAssertTrue(field.control(
                    field,
                    textView: input,
                    doCommandBy: #selector(NSResponder.cancelOperation(_:))
                ))
                XCTAssertEqual(Array(host.container.textView.string.utf8), Array(source.utf8))
            }
        }
    }
}

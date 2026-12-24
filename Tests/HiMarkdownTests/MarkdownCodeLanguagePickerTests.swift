import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The rendered-view code-language picker: a click in a fenced block's chrome
/// language zone resolves to that block's opening-fence source location, and the
/// chosen language rewrites the info string in place (no drop into raw source).
@MainActor
final class MarkdownCodeLanguagePickerTests: XCTestCase {
    func testCursorRectsDoNotQueryTextGeometry() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+CursorAffordance.swift")
        let resetCursorRects = try XCTUnwrap(source.range(of: "override func resetCursorRects()"))
        let cursorUpdate = try XCTUnwrap(source.range(of: "override func cursorUpdate"))
        let resetBody = source[resetCursorRects.lowerBound..<cursorUpdate.lowerBound]

        XCTAssertFalse(resetBody.contains("glyphRect"))
        XCTAssertFalse(resetBody.contains("codeBlockPanels"))
        XCTAssertFalse(resetBody.contains("enumerateAttribute"))
        XCTAssertTrue(source.contains("pointIsOverClickableGlyph"))
    }

    func testCursorUpdateSkipsClickableGlyphGeometryDuringDeferredResize() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+CursorAffordance.swift")
        let cacheStart = try XCTUnwrap(source.range(of: "private func cachedPointIsOverClickableGlyph"))
        let hitTestStart = try XCTUnwrap(source.range(of: "private func pointIsOverClickableGlyph"))
        let cacheBody = source[cacheStart.lowerBound..<hitTestStart.lowerBound]
        let deferringGuard = try XCTUnwrap(cacheBody.range(of: "guard !deferringWidthTracking else"))
        let hitTestCall = try XCTUnwrap(cacheBody.range(of: "pointIsOverClickableGlyph(point"))

        XCTAssertLessThan(deferringGuard.lowerBound, hitTestCall.lowerBound)
        XCTAssertTrue(cacheBody.contains("result: false"))
    }

    func testCursorUpdateLimitsCodePanelHitTestingToVisibleRect() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+CursorAffordance.swift")
        let hitTestStart = try XCTUnwrap(source.range(of: "private func pointIsOverClickableGlyph"))
        let hitTestBody = source[hitTestStart.lowerBound...]

        XCTAssertTrue(hitTestBody.contains("codeBlockPanels(in: visibleRect)"))
        XCTAssertFalse(hitTestBody.contains("codeBlockPanels().contains"))
    }

    func testLanguageHitTestingLimitsCodePanelScanToClickRect() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+CodeLanguagePicker.swift")
        let hitTestStart = try XCTUnwrap(source.range(of: "func codeBlockLanguageHitZone"))
        let languageZoneStart = try XCTUnwrap(source.range(of: "func languageZone"))
        let hitTestBody = source[hitTestStart.lowerBound..<languageZoneStart.lowerBound]

        XCTAssertTrue(hitTestBody.contains("let hitRect = NSRect"))
        XCTAssertTrue(hitTestBody.contains("codeBlockPanels(in: hitRect)"))
        XCTAssertFalse(hitTestBody.contains("codeBlockPanels()"))
    }

    private func laidOutEditor(_ source: String, caret: Int) throws -> MarkdownTextView {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        return textView
    }

    func testClickOnLanguageLabelResolvesToOpeningFence() throws {
        let source = "Intro paragraph.\n\n```swift\nlet x = 1\n```\n\nAfter."
        let openingFence = (source as NSString).range(of: "```swift").location
        // Caret in the intro, outside the code block, so it renders as a panel.
        let textView = try laidOutEditor(source, caret: 0)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        let labelFrame = try XCTUnwrap(
            MarkdownCodeLanguageLabelLayout.frame(for: panel.style.language, in: panel.rect, bodyFontSize: 17)
        )
        let hit = try XCTUnwrap(textView.codeBlockLanguageHitZone(at: NSPoint(x: labelFrame.midX, y: labelFrame.midY)))
        XCTAssertEqual(hit.blockOriginID, openingFence)
        XCTAssertEqual(hit.language, "swift")
    }

    /// The label goes to the first line when the last one gets too long, and away when both are.
    func testTheLabelNeverCoversCode() throws {
        func character(_ location: Int, in textView: MarkdownTextView) throws -> NSRect {
            try XCTUnwrap(textView.glyphRect(forCharacterRange: NSRange(location: location, length: 1)))
        }
        let sample = try laidOutEditor("```swift\nxx\n```\n\nAfter.", caret: 14)
        let start = try character(9, in: sample), advance = try character(10, in: sample).minX - start.minX
        let room = try XCTUnwrap(sample.codeBlockPanels().first).rect.maxX
            - MarkdownCodeBlockMetrics.sourceHorizontalInset - start.minX
        let short = "let x = 1", long = String(repeating: "x", count: Int(room / advance))
        for (first, last, expected) in [
            (short, short, "bottom"), (long, short, "bottom"), (short, long, "top"), (long, long, "none"),
            (short, long + long + short, "bottom")
        ] {
            let source = "Intro.\n\n```swift\n\(first)\nlet y = 2\n\(last)\n```\n\nAfter."
            let textView = try laidOutEditor(source, caret: 0)
            let panel = try XCTUnwrap(textView.codeBlockPanels().first)
            let label = textView.pageDecorations?.languageLabel(in: panel)
            let place = label.map { $0.midY > panel.rect.midY ? "bottom" : "top" } ?? "none"
            XCTAssertEqual(place, expected, "\(first) / \(last)")
            let code = (source as NSString).range(of: "\(first)\nlet y = 2\n\(last)")
            for location in code.location..<NSMaxRange(code)
                where (source as NSString).character(at: location) != 10 {
                let glyph = try character(location, in: textView)
                if let label { XCTAssertFalse(label.intersects(glyph), "\(place), character \(location)") }
                XCTAssertNil(
                    textView.codeBlockLanguageHitZone(at: NSPoint(x: glyph.midX, y: glyph.midY)),
                    "A click on code places the caret: \(place), character \(location)"
                )
            }
        }
    }

    func testClickOutsideLanguageZoneDoesNotResolve() throws {
        let source = "Intro paragraph.\n\n```swift\nlet x = 1\n```\n\nAfter."
        let textView = try laidOutEditor(source, caret: 0)
        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        // Center of the panel (over the code text) is not the language zone.
        XCTAssertNil(textView.codeBlockLanguageHitZone(at: NSPoint(x: panel.rect.midX, y: panel.rect.midY)))
    }

    func testTypingAfterLanguageUndoOrRedoStillEditsTheCodeBody() {
        for redo in [false, true] {
            let host = makeMarkdownTextViewFocusedEditor()
            let source = "~~~python\r\ncode 📝\r\n~~~"
            host.container.updateText(source)
            let view = host.container.textView
            let bodyEnd = NSMaxRange((source as NSString).range(of: "code 📝"))
            view.setSelectedRange(NSRange(location: bodyEnd, length: 0))
            view.applyPickedCodeLanguage(forOpeningFenceAt: 0, language: "js")
            view.undoManager?.undo()
            if redo { view.undoManager?.redo() }
            view.insertText("!", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, redo ? "~~~js\r\ncode 📝!\r\n~~~" : "~~~python\r\ncode 📝!\r\n~~~")
        }
    }

    func testChoosingLanguagePreservesOptionsAndSelectionThroughUndoAndRedo() {
        let host = makeMarkdownTextViewFocusedEditor()
        let source = "~~~  python\t title=\"Example 📝\"\r\ncode\r\n~~~"
        host.container.updateText(source)
        let view = host.container.textView
        let selection = (source as NSString).range(of: "thon\t title=\"Example 📝\"")
        view.setSelectedRange(selection)
        view.applyPickedCodeLanguage(forOpeningFenceAt: 0, language: "js")
        let expected = source.replacingOccurrences(of: "python", with: "js")
        let adjusted = (expected as NSString).range(of: "\t title=\"Example 📝\"")
        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), adjusted)
        view.undoManager?.undo()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), selection)
        view.undoManager?.redo()
        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), adjusted)
    }

    func testQuotedCodeLabelAndPickerUseTheSameLanguageToken() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let source = "Intro.\n\n> > ```python title=Example\n> > value = 1\n> > ```"
        host.container.updateText(source)
        let view = host.container.textView
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let panel = try XCTUnwrap(view.codeBlockPanels().first)
        XCTAssertEqual(panel.style.language, "python")
        view.applyPickedCodeLanguage(forOpeningFenceAt: panel.style.blockOriginID, language: "js")
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "python", with: "js"))
    }

    func testPickedLanguageRewritesInfoStringInPlace() throws {
        let source = "Intro paragraph.\n\n```swift\nlet x = 1\n```\n\nAfter."
        let openingFence = (source as NSString).range(of: "```swift").location
        let edit = try XCTUnwrap(
            MarkdownBlockEditor.setFencedCodeLanguageEdit(
                text: source, openingFenceLineLocation: openingFence, language: "python"
            )
        )
        let result = (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        XCTAssertTrue(result.contains("```python"))
        XCTAssertFalse(result.contains("```swift"))
        XCTAssertTrue(result.contains("let x = 1"), "the block body is untouched")
    }

    func testUnlabeledBlockExposesABottomRightChromeZone() throws {
        // A fenced block with no language still offers a clickable zone so it can
        // be assigned one without dropping to source.
        let source = "Intro.\n\n```\nplain code\n```\n\nAfter."
        let textView = try laidOutEditor(source, caret: 0)
        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        let bottomRight = NSPoint(
            x: panel.rect.maxX - MarkdownCodeLanguageLabelLayout.trailingInset - 8,
            y: panel.rect.maxY - MarkdownCodeLanguageLabelLayout.bottomInset
        )
        let hit = try XCTUnwrap(textView.codeBlockLanguageHitZone(at: bottomRight))
        XCTAssertNil(hit.language)
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}

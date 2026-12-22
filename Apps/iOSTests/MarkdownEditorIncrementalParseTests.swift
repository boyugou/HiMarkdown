import MarkdownCore
import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownEditorIncrementalParseTests: XCTestCase {
    private func editor() -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = (1...40).map {
            "# Section \($0)\n\nParagraph \($0) with **bold _and italic_**, 中文 and [a link](https://example.com).\n\n"
        }.joined()
        return controller
    }

    private func assertFreshParse(
        _ editor: MarkdownEditorController,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let source = editor.source
        let actual = editor.parseCache.current()
        var statistics = ParseStatistics()
        let expected = MarkdownParser().resolveParse(
            source: source,
            prior: nil,
            pendingRange: nil,
            spliceAllowed: false,
            statistics: &statistics
        ).state
        XCTAssertEqual(Array(actual.document.source.utf8), Array(source.utf8), file: file, line: line)
        XCTAssertEqual(actual.sourceOrderedBlocks, expected.sourceOrderedBlocks, file: file, line: line)
        XCTAssertEqual(actual.sourceOrderedSpans, expected.sourceOrderedSpans, file: file, line: line)
        XCTAssertEqual(actual.sourceOrderedNestedEmphasis, expected.sourceOrderedNestedEmphasis, file: file, line: line)
        XCTAssertEqual(actual.sourceOrderedNestedLinks, expected.sourceOrderedNestedLinks, file: file, line: line)
        XCTAssertEqual(actual.sourceOrderedLinkedImages, expected.sourceOrderedLinkedImages, file: file, line: line)
        XCTAssertEqual(
            editor.parseCache.renderIndex?.multiLineSpans,
            expected.multiLineSpanRanges,
            file: file,
            line: line
        )
    }

    func testPreparedFileSupportsAnIncrementalFirstEdit() async throws {
        let editor = MarkdownEditorController()
        let source = String(repeating: "# Section\n\nA **bold [link](url)** in 中文.\n\n", count: 40)
        let prepared = await editor.parseCache.prepareForOpening(source)
        editor.replaceSource(source, prepared: try XCTUnwrap(prepared))
        assertFreshParse(editor)
        let initial = editor.parseCache.statistics
        let view = editor.textView
        let location = NSMaxRange((source as NSString).range(of: "中文"))
        view.selectedRange = NSRange(location: location, length: 0)
        XCTAssertTrue(editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "字"))
        view.textStorage.replaceCharacters(in: view.selectedRange, with: "字")
        view.selectedRange = NSRange(location: location + 1, length: 0)
        editor.textViewDidChange(view)
        editor.applyRendering(preservingSelection: true)
        assertFreshParse(editor)
        XCTAssertEqual(editor.parseCache.statistics.incrementalParses, initial.incrementalParses + 1)
        XCTAssertEqual(editor.parseCache.statistics.fullParses, initial.fullParses)
    }

    /// `insertText` sets attributes along with the text, which must not make
    /// the rest of the paragraph count as typed.
    func testTypingBeforeFormattedTextUsesALocalParse() {
        for line in [
            "Words, then **bold** text.",
            "Words, then `code` here.",
            "- Words, then *emphasis*.",
            "Words, then $x$."
        ] {
            let editor = MarkdownEditorController()
            editor.replaceSource(String(repeating: line + "\n\n", count: 60))
            let view = editor.textView
            view.selectedRange = NSRange(location: (line.utf16.count + 2) * 30 + 5, length: 0)
            editor.applyRendering(preservingSelection: true)
            let initial = editor.parseCache.statistics
            XCTAssertTrue(editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "a"))
            view.insertText("a")
            editor.applyRendering(preservingSelection: true)
            assertFreshParse(editor)
            XCTAssertEqual(editor.parseCache.statistics.incrementalParses, initial.incrementalParses + 1, line)
            XCTAssertEqual(editor.parseCache.statistics.fullParses, initial.fullParses, line)
        }
    }

    /// Only the edited paragraph is parsed again, but the formulas that use the command it
    /// defines are drawn anew, wherever they are.
    func testEditingADefinitionRedrawsTheFormulasThatUseIt() throws {
        let filler = String(repeating: "A paragraph of text.\n\n", count: 200)
        func lastFormulaSize(_ editor: MarkdownEditorController) throws -> CGSize {
            var size: CGSize?
            let storage = editor.textView.textStorage
            storage.enumerateAttribute(
                .hiMarkdownInlineImageGlyph,
                in: NSRange(location: 0, length: storage.length)
            ) { value, _, _ in
                if let glyph = value as? MarkdownInlineImageGlyph { size = glyph.drawSize }
            }
            return try XCTUnwrap(size)
        }
        func opened(_ body: String) -> MarkdownEditorController {
            let editor = MarkdownEditorController()
            editor.replaceSource("$\\newcommand{\\hmEdit}{\(body)}$\n\n\(filler)See $\\hmEdit$ here.")
            editor.applyRendering(preservingSelection: true)
            return editor
        }
        let editor = opened("x")
        let view = editor.textView
        let short = try lastFormulaSize(editor)
        let initial = editor.parseCache.statistics

        view.selectedRange = NSRange(location: (editor.source as NSString).range(of: "{x}").location + 2, length: 0)
        XCTAssertTrue(editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "+y+z"))
        view.insertText("+y+z")
        editor.applyRendering(preservingSelection: true)

        XCTAssertEqual(editor.parseCache.statistics.fullParses, initial.fullParses)
        XCTAssertGreaterThan(try lastFormulaSize(editor).width, short.width)
        XCTAssertEqual(try lastFormulaSize(editor), try lastFormulaSize(opened("x+y+z")))
    }

    func testPreparedFileRechecksSourceBytesAndSyntaxOptions() async throws {
        let original = "Café **[link](url)** and ==highlight=="
        let updated = "Cafe\u{301} **[link](url)** and ==highlight=="
        let editor = MarkdownEditorController()
        let candidate = await editor.parseCache.prepareForOpening(original)
        let prepared = try XCTUnwrap(candidate)
        editor.replaceSource(updated, prepared: prepared)
        assertFreshParse(editor)
        XCTAssertEqual(Array(editor.source.utf8), Array(updated.utf8))

        let other = MarkdownEditorController(syntaxOptions: MarkdownSyntaxOptions(highlight: false))
        other.replaceSource(original, prepared: prepared)
        let state = other.parseCache.current()
        XCTAssertFalse(state.document.spans.contains { $0.kind == .highlight })
        XCTAssertTrue(state.document.spans.contains { $0.kind == .strong })
    }

    func testTypingAndBackspacingUseLocalParsesThroughSelectionAndRender() {
        let editor = editor()
        let view = editor.textView
        let location = NSMaxRange((editor.source as NSString).range(of: "Paragraph 20"))
        let initial = editor.parseCache.statistics
        for (range, replacement) in [(NSRange(location: location, length: 0), "é"),
                                     (NSRange(location: location, length: 1), "")] {
            view.selectedRange = NSRange(location: NSMaxRange(range), length: 0)
            XCTAssertTrue(editor.textView(view, shouldChangeTextIn: range, replacementText: replacement))
            view.textStorage.replaceCharacters(in: range, with: replacement)
            view.selectedRange = NSRange(location: location + replacement.utf16.count, length: 0)
            editor.textViewDidChange(view)
            editor.textViewDidChangeSelection(view)
            editor.applyRendering(preservingSelection: true)
            assertFreshParse(editor)
        }
        XCTAssertEqual(editor.parseCache.statistics.incrementalParses - initial.incrementalParses, 2)
        XCTAssertEqual(editor.parseCache.statistics.fullParses, initial.fullParses)
    }

    func testSeveralNativeEditsThenMultilinePasteAndReloadMatchFreshParses() {
        let editor = editor()
        let storage = editor.textView.textStorage
        let original = editor.source
        for needle in ["Paragraph 24", "Paragraph 12"] {
            let range = (storage.string as NSString).range(of: needle)
            storage.replaceCharacters(in: range, with: "中文 **word**")
        }
        assertFreshParse(editor)
        let beforePaste = editor.parseCache.statistics.fullParses
        let location = (storage.string as NSString).range(of: "Paragraph 16").location
        storage.replaceCharacters(in: NSRange(location: location, length: 0), with: "```swift\nlet a = 1\n```\n\n")
        assertFreshParse(editor)
        XCTAssertEqual(editor.parseCache.statistics.fullParses, beforePaste, "a paste parses its surroundings")
        editor.source = original
        assertFreshParse(editor)
    }

    func testEditsBeforeAndAfterMultilineMarkupKeepItsShiftedRanges() throws {
        let controller = MarkdownEditorController()
        let spacer = String(repeating: "Plain prose with a **word**.\r\n\r\n", count: 16)
        controller
            .source = "Start here.\r\n\r\n" + spacer + "**bold\r\ncontinued** and [two\r\nlines](url).\r\n\r\n" +
            spacer + "Finish here."
        let storage = controller.textView.textStorage
        let original = try XCTUnwrap(controller.parseCache.renderIndex?.multiLineSpans)
        XCTAssertGreaterThanOrEqual(original.count, 2)
        let before = controller.parseCache.statistics.incrementalParses
        for word in ["Start", "Finish"] {
            let location = (storage.string as NSString).range(of: word).location + 1
            storage.replaceCharacters(in: NSRange(location: location, length: 0), with: "字🍎")
            assertFreshParse(controller)
        }
        XCTAssertEqual(controller.parseCache.statistics.incrementalParses, before + 2)
        XCTAssertEqual(controller.parseCache.renderIndex?.multiLineSpans, original.map {
            NSRange(location: $0.location + "字🍎".utf16.count, length: $0.length)
        })
        storage.replaceCharacters(in: (storage.string as NSString).range(of: "bold\r\ncontinued"), with: "one line")
        assertFreshParse(controller)
        XCTAssertLessThan(try XCTUnwrap(controller.parseCache.renderIndex?.multiLineSpans.count), original.count)
    }

    func testInspectingOtherSnapshotsPreservesUnconsumedNativeEdits() {
        let editor = editor()
        let original = editor.source
        let storage = editor.textView.textStorage
        let word = (original as NSString).range(of: "Paragraph 20")
        storage.replaceCharacters(in: NSRange(location: word.location + 1, length: 1), with: "字")
        let foreign = original.replacingOccurrences(of: "bold", with: "read")
        XCTAssertEqual(editor.parseCache.resolve(foreign).document.source, foreign)
        XCTAssertEqual(editor.parseCache.resolve(original).document.source, original)
        let before = editor.parseCache.statistics.incrementalParses
        assertFreshParse(editor)
        XCTAssertEqual(editor.parseCache.statistics.incrementalParses, before + 1)
    }

    func testTextSizeChangeReusesParseAndUpdatesVisibleFont() throws {
        let editor = editor()
        let initial = editor.parseCache.statistics
        editor.updateRenderSettings(EditorRenderSettings(bodyFontSize: 24, lineHeightMultiple: 1.3))
        let location = (editor.source as NSString).range(of: "Paragraph 20").location
        let font = try XCTUnwrap(editor.textView.textStorage.attribute(
            .font,
            at: location,
            effectiveRange: nil
        ) as? UIFont)
        XCTAssertEqual(font.pointSize, 24, accuracy: 0.01)
        XCTAssertEqual(editor.parseCache.statistics, initial)
    }

    func testCoalescedNativeChangesAndReturningToOriginalSourceKeepRangesCurrent() {
        let controller = editor()
        let storage = controller.textView.textStorage
        let range = (controller.source as NSString).range(of: "Paragraph 12")
        storage.replaceCharacters(in: range, with: "other")
        storage.replaceCharacters(in: NSRange(location: range.location, length: 5), with: "Paragraph 12")
        assertFreshParse(controller)
        storage.beginEditing()
        storage.replaceCharacters(in: (storage.string as NSString).range(of: "Paragraph 9"), with: "短")
        storage.replaceCharacters(in: (storage.string as NSString).range(of: "Paragraph 18"), with: "# Title")
        storage.endEditing()
        assertFreshParse(controller)
    }

    func testLiteralTypingRegionTracksEditsInsideANativeTransaction() {
        let editor = editor()
        let storage = editor.textView.textStorage
        let word = (storage.string as NSString).range(of: "Paragraph 15")
        storage.beginEditing()
        storage.replaceCharacters(in: word, with: "`tool -flag`")
        XCTAssertEqual(editor.typingRegion(at: word.location + 7), .inlineCode)
        storage.replaceCharacters(
            in: NSRange(location: word.location, length: "`tool -flag`".utf16.count),
            with: "plain prose"
        )
        XCTAssertNil(editor.typingRegion(at: word.location + 7))
        storage.endEditing()
        XCTAssertNil(editor.typingRegion(at: word.location + 7))
        assertFreshParse(editor)
    }

    func testLiveParseSeesCharactersInsideAnOpenStorageTransaction() {
        let editor = editor()
        let storage = editor.textView.textStorage
        let revision = editor.parseCache.characterRevision
        storage.beginEditing()
        for label in ["Paragraph 2 ", "Paragraph 18 "] {
            let range = (storage.string as NSString).range(of: label)
            storage.replaceCharacters(in: range, with: "**changed** ")
            let live = editor.parseCache.current()
            XCTAssertTrue(live.document.source.isLiterallyEqual(to: storage.string))
            XCTAssertEqual(
                live.sourceOrderedSpans,
                MarkdownReparseWindowPlanner.sourceOrderedSpans(MarkdownParser().parse(storage.string).spans)
            )
        }
        storage.endEditing()
        XCTAssertGreaterThan(editor.parseCache.characterRevision, revision)
        assertFreshParse(editor)
    }
}

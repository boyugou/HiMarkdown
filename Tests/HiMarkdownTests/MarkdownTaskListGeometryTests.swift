import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTaskListGeometryTests: XCTestCase {
    func testCheckboxesAlignWithTaskTextAcrossFontsAndLineSpacing() throws {
        let source = "- [x] Charge the camera\n- [ ] Pack the hand lens\n- [ ] Print the tide chart"
        for (theme, fontName, lineHeight) in [
            (EditorTheme.daylight, nil as String?, 1.18),
            (.midnight, "Georgia", 1.55)
        ] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.renderSettings = EditorRenderSettings(
                bodyFontSize: 18,
                lineHeightMultiple: lineHeight,
                bodyFontName: fontName,
                palette: ThemePalette(theme: theme)
            )
            host.container.updateText(source)
            host.container.layoutSubtreeIfNeeded()
            let storage = try XCTUnwrap(view.textStorage)
            let layoutManager = try XCTUnwrap(view.layoutManager)
            layoutManager.ensureLayout(for: try XCTUnwrap(view.textContainer))

            var placed: [NSRect] = []
            for (marker, title) in [("[x]", "Charge"), ("[ ]", "Pack")] {
                let markerIndex = (source as NSString).range(of: marker).location
                let markerRange = NSRange(location: markerIndex, length: 1)
                let glyph = try XCTUnwrap(storage.attribute(
                    .hiMarkdownCheckboxGlyph,
                    at: markerIndex,
                    effectiveRange: nil
                ) as? MarkdownCheckboxGlyph)
                let placement = try XCTUnwrap(view.checkboxPlacement(glyph, markerRange: markerRange))
                let titleIndex = (source as NSString).range(of: title).location
                let titleGlyph = layoutManager.glyphIndexForCharacter(at: titleIndex)
                let fragment = layoutManager.lineFragmentRect(forGlyphAt: titleGlyph, effectiveRange: nil)
                let baseline = view.textContainerOrigin.y + fragment.minY + layoutManager
                    .location(forGlyphAt: titleGlyph).y
                let font = try XCTUnwrap(storage.attribute(.font, at: titleIndex, effectiveRange: nil) as? NSFont)
                let lowercaseCenter = baseline - font.xHeight / 2
                let capitalCenter = baseline - font.capHeight / 2
                XCTAssertEqual(placement.rect.midY, (lowercaseCenter + capitalCenter) / 2, accuracy: 0.25)
                let strike = storage.attribute(.strikethroughStyle, at: titleIndex, effectiveRange: nil) as? Int ?? 0
                XCTAssertEqual(strike, glyph.isChecked ? NSUnderlineStyle.single.rawValue : 0)
                placed.append(placement.rect)
            }
            let capture = NSRect(
                x: 20,
                y: 8,
                width: view.bounds.width - 40,
                height: min(view.bounds.height - 8, (placed.last?.maxY ?? 0) + 55)
            )
            try captureAffordance(view, rect: capture, name: "task-list-\(theme.name.lowercased())")
        }
    }

    func testNumberedCheckboxesAlignAndToggleThroughThePaintedTarget() throws {
        let source = "9. [ ] Collect samples\n10. [x] Label bottles\n11. Store samples"
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))

        let text = source as NSString
        let storage = try XCTUnwrap(view.textStorage)
        var targets: [NSRect] = []
        for (marker, number) in [("[ ]", "9."), ("[x]", "10.")] {
            let index = text.range(of: marker).location
            let range = NSRange(location: index, length: 1)
            let checkbox = try XCTUnwrap(storage.attribute(
                .hiMarkdownCheckboxGlyph,
                at: index,
                effectiveRange: nil
            ) as? MarkdownCheckboxGlyph)
            let target = try XCTUnwrap(view.checkboxTarget(checkbox, markerRange: range))
            targets.append(target)

            let numberRange = text.range(of: number)
            let color = try XCTUnwrap(storage.attribute(
                .foregroundColor,
                at: numberRange.location,
                effectiveRange: nil
            ) as? NSColor)
            XCTAssertGreaterThan(color.alphaComponent, 0)
            XCTAssertLessThan(try XCTUnwrap(view.glyphRect(forCharacterRange: numberRange)).maxX, target.midX)
        }
        XCTAssertEqual(targets[0].midX, targets[1].midX, accuracy: 0.75)
        try captureAffordance(
            view,
            rect: NSRect(x: 20, y: 12, width: view.bounds.width - 40, height: 150),
            name: "numbered-tasks"
        )

        let selection = view.selectedRange()
        XCTAssertTrue(view.handleTaskCheckboxClick(at: NSPoint(x: targets[0].midX, y: targets[0].midY)))
        XCTAssertEqual(view.selectedRange(), selection)
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "9. [ ]", with: "9. [x]"))

        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("Tasks.md")
        var document = MarkdownDocument.empty
        document.text = view.string
        let files = MarkdownFileService()
        try files.save(&document, to: destination)
        XCTAssertEqual(try files.load(destination).text, view.string)

        container.undoManager?.undo()
        XCTAssertEqual(view.string, source)
    }

    func testTaskCommandPreservesNumberingAndReturnContinuesWithAnUncheckedItem() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "7) Collect samples\n12) Label bottles"
        host.container.updateText(source)
        let caret = (source as NSString).range(of: "samples").upperBound
        view.setSelectedRange(NSRange(location: caret, length: 0))
        host.container.applyTaskListEdit()
        XCTAssertEqual(view.string, "7) [ ] Collect samples\n12) Label bottles")
        XCTAssertEqual(view.selectedRange().location, caret + 4)

        host.container.toggleTaskCheckboxAtCaret()
        XCTAssertEqual(view.string, "7) [x] Collect samples\n12) Label bottles")
        // Keep the synthetic menu commands and Return in separate undo steps.
        host.container.undoManager?.removeAllActions()
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "7) [x] Collect samples\n8) [ ] \n9) Label bottles")

        host.container.undoManager?.undo()
        XCTAssertEqual(view.string, "7) [x] Collect samples\n12) Label bottles")
        host.container.applyTaskListEdit()
        XCTAssertEqual(view.string, source)
    }

    func testQuotedTabIndentedTaskSharesTheOrdinaryNumberColumn() throws {
        let source = "> \t7. Collect samples\n> \t8. [ ] Label bottles"
        let view = MarkdownAttributeRenderer().render(source, width: 640, activeRanges: [])
        let text = source as NSString
        let plain = try XCTUnwrap(view.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        let taskStart = text.range(of: "> \t8.").location
        let task = try XCTUnwrap(view.attribute(
            .paragraphStyle,
            at: taskStart,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertEqual(task.firstLineHeadIndent, plain.firstLineHeadIndent, accuracy: 0.01)
        XCTAssertGreaterThan(task.headIndent, plain.headIndent)
    }

    func testTaskMenuRecognizesAQuotedNumberedTaskButNotASampleInCode() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let source = "> 3. [x] Pack the lens\n\n```md\n4. [ ] Example\n```"
        container.updateText(source)
        let text = source as NSString
        let quoteCaret = text.range(of: "Pack").location
        let codeCaret = text.range(of: "Example").location
        XCTAssertTrue(container.isTaskContextAvailable(at: quoteCaret))
        XCTAssertFalse(container.isTaskContextAvailable(at: codeCaret))
        XCTAssertTrue(container.toggleTaskListCompletionOnCurrentLine(at: quoteCaret))
        XCTAssertEqual(container.textView.string, source.replacingOccurrences(of: "[x]", with: "[ ]"))
        XCTAssertFalse(container.toggleTaskListCompletionOnCurrentLine(at: codeCaret))
    }

    func testCheckboxMouseClickUsesPaintedPositionInsideAQuote() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "> - [ ] Pack the hand lens"
        host.container.updateText(source)
        host.container.layoutSubtreeIfNeeded()
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))

        let index = (source as NSString).range(of: "[ ]").location
        let range = NSRange(location: index, length: 1)
        let glyph = try XCTUnwrap(view.textStorage?.attribute(
            .hiMarkdownCheckboxGlyph,
            at: index,
            effectiveRange: nil
        ) as? MarkdownCheckboxGlyph)
        let target = try XCTUnwrap(view.checkboxTarget(glyph, markerRange: range))
        let point = NSPoint(x: target.maxX - 0.5, y: target.midY)
        XCTAssertEqual(view.checkboxLocation(at: point), index)
        XCTAssertNil(view.checkboxLocation(at: NSPoint(x: target.maxX + 1, y: target.midY)))
        let selection = view.selectedRange()
        XCTAssertTrue(view.handleTaskCheckboxClick(at: point))
        XCTAssertEqual(view.string, "> - [x] Pack the hand lens")
        XCTAssertEqual(view.selectedRange(), selection)
    }

    func testTaskCommandsRespectQuotedCodeAndTheEmptyFinalLine() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let source = "> ~~~text\n> 7) [x] Literal example\n> ~~~\n\n9) [ ] Actual task\n"
        let text = source as NSString
        let literal = text.range(of: "[x]").location
        let actual = text.range(of: "[ ]").location
        container.updateText(source)
        XCTAssertNil(container.textView.textStorage?.attribute(
            .hiMarkdownCheckboxGlyph,
            at: literal,
            effectiveRange: nil
        ))
        XCTAssertFalse(container.toggleTaskListCompletion(at: literal))
        XCTAssertFalse(container.toggleTaskListCompletionOnCurrentLine(at: literal))
        XCTAssertFalse(container.toggleTaskListCompletionOnCurrentLine(at: text.length))
        XCTAssertEqual(container.textView.string, source)

        container.sourceCodeMode = true
        XCTAssertFalse(container.isTaskContextAvailable(at: literal))
        XCTAssertFalse(container.isTaskContextAvailable(at: text.length))
        XCTAssertTrue(container.isTaskContextAvailable(at: actual))
        XCTAssertTrue(container.toggleTaskListCompletionOnCurrentLine(at: actual))
        XCTAssertEqual(container.textView.string, source.replacingOccurrences(of: "9) [ ]", with: "9) [x]"))
    }

    func testNumberedTaskContinuationAlignsWithItsLabel() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "1. [ ] First  \n   second"
        host.container.updateText(source)
        host.container.ensureFullDocumentLayout()
        let text = source as NSString
        let first = try XCTUnwrap(view.glyphRect(forCharacterRange: text.range(of: "F")))
        let second = try XCTUnwrap(view.glyphRect(forCharacterRange: text.range(of: "s", options: .backwards)))
        XCTAssertEqual(first.minX, second.minX, accuracy: 1)
    }
}

@MainActor
func captureAffordance(_ view: NSView, rect: NSRect, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_AFFORDANCES"] else { return }
    let rect = view.bounds.intersection(rect).integral
    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
    view.cacheDisplay(in: rect, to: bitmap)
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
}

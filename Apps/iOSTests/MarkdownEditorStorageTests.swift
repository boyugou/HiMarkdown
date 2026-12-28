import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownEditorStorageTests: XCTestCase {
    private func editor(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textViewDidBeginEditing(controller.textView)
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        return controller
    }

    func testCompositionPublishesOnlyTheCommittedCandidate() {
        let original = "# Notes\n\nDraft: 📝 "
        let controller = editor(original)
        let view = controller.textView
        view.selectedRange = NSRange(location: original.utf16.count, length: 0)
        var published: [String] = []
        var outlineUpdates = 0
        controller.onSourceChange = { published.append($0) }
        controller.onOutlineChange = { outlineUpdates += 1 }
        for candidate in ["z", "zhong", "中文"] {
            view.setMarkedText(candidate, selectedRange: NSRange(location: candidate.utf16.count, length: 0))
            XCTAssertNotNil(view.markedTextRange)
        }
        XCTAssertTrue(published.isEmpty, "Autosave must not publish provisional input: \(published)")
        XCTAssertEqual(outlineUpdates, 0, "The outline should wait for the candidate")
        view.unmarkText()
        XCTAssertEqual(published, [original + "中文"])
        XCTAssertGreaterThan(outlineUpdates, 0)
        XCTAssertEqual(view.selectedRange, NSRange(location: (original + "中文").utf16.count, length: 0))
        view.insertText("。")
        XCTAssertEqual(published.last, original + "中文。")
    }

    func testIMEReplacementAndRemoteReloadPublishOnlyLocalCommits() {
        let controller = editor("📝 ")
        let view = controller.textView
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
        var published: [String] = []
        controller.onSourceChange = { published.append($0) }
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        view.insertText("你")
        XCTAssertNil(view.markedTextRange)
        XCTAssertEqual(published, ["📝 你"])
        view.setMarkedText("hao", selectedRange: NSRange(location: 3, length: 0))
        var outlineTitles: [[String]] = []
        controller.onOutlineChange = { outlineTitles.append(controller.parseCache.outline().entries.map(\.title)) }
        controller.replaceSource("# Synced 📝")
        XCTAssertNil(view.markedTextRange)
        XCTAssertEqual(controller.source, "# Synced 📝")
        XCTAssertEqual(published, ["📝 你"], "Accepting an external version must not save the discarded composition")
        XCTAssertEqual(outlineTitles, [["Synced 📝"]])
        controller.onOutlineChange = nil
    }

    func testOutlineTracksUTF16LocationsAndReadsInsideAStorageTransaction() throws {
        let original = "Preamble 📝\n\n# First\n\n第二\n----\n\n## Third\n"
        let controller = editor(original)
        let view = controller.textView
        let cache = controller.parseCache
        let outline = cache.outline()
        XCTAssertEqual(outline.entries.map(\.title), ["First", "第二", "Third"])
        XCTAssertEqual(outline.entries.map(\.level), [1, 2, 2])
        XCTAssertNil(outline.entry(atOrBefore: 0))
        for entry in outline.entries {
            view.selectedRange = NSRange(location: entry.location, length: 0)
            XCTAssertIdentical(cache.outline(), outline)
            XCTAssertEqual(outline.entry(atOrBefore: entry.location), entry)
        }
        let second = try XCTUnwrap(outline.entries.dropFirst().first)
        XCTAssertEqual(outline.entry(atOrBefore: second.location - 1), outline.entries.first)
        let storage = view.textStorage
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "# 新\n\n")
        XCTAssertEqual(cache.outline().entries.map(\.title), ["新", "First", "第二", "Third"])
        storage.replaceCharacters(in: NSRange(location: 2, length: 1), with: "📝")
        storage.endEditing()
        let edited = cache.outline()
        XCTAssertEqual(edited.entries.first?.title, "📝")
        XCTAssertEqual(edited.entries[2].location, second.location + "# 📝\n\n".utf16.count)
        XCTAssertIdentical(cache.outline(), edited)
    }

    func testCommittedInputKeepsNativeUndoAndRedoAfterReflow() async throws {
        let original = "Draft 📝 "
        let controller = editor(original)
        let view = controller.textView
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(view)
        window.makeKeyAndVisible()
        defer {
            view.resignFirstResponder()
            window.isHidden = true
            previous?.makeKey()
        }
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: original.utf16.count, length: 0)
        // Start input, select the candidate and invoke Undo on separate keyboard events.
        try await Task.sleep(for: .milliseconds(100))
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        try await Task.sleep(for: .milliseconds(120))
        view.insertText("你")
        try await Task.sleep(for: .milliseconds(120))
        let selection = view.selectedRange
        view.frame.size.width = 620
        view.layoutIfNeeded()
        XCTAssertEqual(view.selectedRange, selection)
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(controller.source, original)
        controller.applyRendering(preservingSelection: true)
        undo.redo()
        XCTAssertEqual(controller.source, original + "你")
    }

    func testOutlinePanelSelectsTheCurrentSectionAfterEditsAndCaretMoves() async throws {
        let controller = editor("Intro\n\n# One\n\nBody\n\n## Two")
        let panel = DocumentOutlineViewController()
        panel.loadViewIfNeeded()
        let list = try XCTUnwrap(panel.view.subviews.compactMap { $0 as? UICollectionView }.first)
        var outline = controller.parseCache.outline()
        panel.update(outline: outline, activeLocation: outline.entries[1].location)
        await Task.yield()
        XCTAssertEqual(list.numberOfItems(inSection: 0), 2)
        XCTAssertEqual(list.indexPathsForSelectedItems?.first?.item, 1)
        panel.update(outline: outline, activeLocation: outline.entries[0].location)
        XCTAssertEqual(list.indexPathsForSelectedItems?.first?.item, 0)
        panel.update(outline: outline, activeLocation: 0)
        XCTAssertTrue(list.indexPathsForSelectedItems?.isEmpty ?? true)
        controller.source = "# New\n\n" + controller.source
        outline = controller.parseCache.outline()
        panel.update(outline: outline, activeLocation: outline.entries[2].location)
        await Task.yield()
        XCTAssertEqual(list.numberOfItems(inSection: 0), 3)
        XCTAssertEqual(list.indexPathsForSelectedItems?.first?.item, 2)
    }

    func testOpeningFromEmptyInstallsCompleteStylesWithTheSource() {
        let source = "# Heading\r\n\r\n中文 e\u{301} with **bold**.\r\n\r\n| A | B |\r\n|---|---|\r\n| 1 | 2 |"
        let controller = editor("")
        let view = controller.textView
        let recorder = StorageEditRecorder()
        view.textStorage.delegate = recorder
        var published = 0
        controller.onSourceChange = { _ in published += 1 }
        let revision = controller.parseCache.characterRevision
        let before = controller.parseCache.statistics.fullParses
        controller.source = source
        XCTAssertEqual(view.selectedRange, NSRange(location: 0, length: 0))
        XCTAssertEqual(controller.parseCache.characterRevision, revision + 1)
        XCTAssertEqual(controller.parseCache.statistics.fullParses, before + 1)
        XCTAssertEqual(published, 0)
        XCTAssertEqual(Array(view.textStorage.string.utf8), Array(source.utf8))
        let reference = fullRenderReference(for: source, frame: view.frame, selection: view.selectedRange)
        assertSemanticallyEqual(view.textStorage, reference.textView.textStorage, caret: view.selectedRange.location)
        XCTAssertEqual(recorder.masks.filter { $0.contains(.editedCharacters) }.count, 1)
        XCTAssertFalse(recorder.masks.contains(.editedAttributes), "The initial source should arrive already styled")
    }

    func testOpeningInsideAStorageTransactionPreservesFollowingEdits() {
        let controller = editor("")
        let view = controller.textView
        let storage = view.textStorage
        storage.beginEditing()
        controller.source = "# Title\n\nPlain body."
        let word = (storage.string as NSString).range(of: "Plain")
        storage.replaceCharacters(in: word, with: "**字🍎**")
        XCTAssertTrue(controller.parseCache.current().document.source.isLiterallyEqual(to: storage.string))
        storage.endEditing()

        view.selectedRange = NSRange(location: storage.length, length: 0)
        controller.applyRendering(preservingSelection: true)
        let expected = "# Title\n\n**字🍎** body."
        XCTAssertEqual(Array(controller.source.utf8), Array(expected.utf8))
        let reference = fullRenderReference(for: expected, frame: view.frame, selection: view.selectedRange)
        assertSemanticallyEqual(storage, reference.textView.textStorage, caret: view.selectedRange.location)
    }

    func testRestyleDoesNotReportCharacterEditsOrMoveTheSelection() {
        let source = "# Heading\r\n\r\nA **bold** word and e\u{301} 中文.\r\n"
        let controller = editor(source)
        let view = controller.textView
        let selection = (source as NSString).range(of: "e\u{301} 中文")
        view.selectedRange = selection
        controller.applyRendering(preservingSelection: true)
        let recorder = StorageEditRecorder()
        view.textStorage.delegate = recorder
        var sourceChanges = 0
        controller.onSourceChange = { _ in sourceChanges += 1 }

        for width: CGFloat in [620, 280, 390] {
            view.frame.size.width = width
            view.layoutIfNeeded()
            view.layoutManager.ensureLayout(for: view.textContainer)
            XCTAssertEqual(view.selectedRange, selection)
            XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
        }

        XCTAssertFalse(recorder.masks.isEmpty)
        XCTAssertTrue(
            recorder.masks.allSatisfy { $0 == .editedAttributes },
            "Restyling must not announce a source replacement to TextKit"
        )
        XCTAssertEqual(sourceChanges, 0)
    }

    func testRestyleKeepsNativeUndoAndRedoForAnEdit() {
        let source = "- first"
        let controller = editor(source)
        let view = controller.textView
        view.selectedRange = NSRange(location: source.utf16.count, length: 0)
        _ = controller.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "\n")
        let afterEdit = controller.source
        XCTAssertEqual(afterEdit, "- first\n- ")
        let selection = view.selectedRange

        view.frame.size.width = 620
        view.layoutIfNeeded()
        XCTAssertEqual(view.selectedRange, selection)
        view.undoManager?.undo()
        XCTAssertEqual(controller.source, source)
        controller.applyRendering(preservingSelection: true)
        view.undoManager?.redo()
        XCTAssertEqual(controller.source, afterEdit)
        controller.applyRendering(preservingSelection: true)
        XCTAssertEqual(Array(controller.source.utf8), Array(afterEdit.utf8))
    }

    func testMovingBetweenDistantParagraphsLeavesTheMiddleUntouched() {
        let source = "First **bold** word.\n\n" + String(repeating: "Middle with *emphasis*.\n\n", count: 250)
            + "Last **bold** word."
        let controller = editor(source)
        let view = controller.textView
        let ns = source as NSString
        let first = ns.range(of: "bold")
        let last = ns.range(of: "bold", options: .backwards)
        view.selectedRange = first
        controller.applyRendering(preservingSelection: true)
        let recorder = StorageEditRecorder()
        view.textStorage.delegate = recorder
        view.selectedRange = last
        controller.applyRendering(preservingSelection: true)
        let middle = NSRange(location: ns.length / 2, length: 10)
        XCTAssertFalse(recorder.ranges.isEmpty)
        XCTAssertTrue(recorder.ranges.allSatisfy { NSIntersectionRange($0, middle).length == 0 })
        XCTAssertEqual(view.selectedRange, last)
    }

    func testEditsAtBothEndsBeforeDebounceRestyleOnlyTheirParagraphs() throws {
        let source = "First **left** word.\n\n" + String(repeating: "Middle with *emphasis*.\n\n", count: 150)
            + "Last **right** word."
        let controller = editor(source)
        let view = controller.textView
        for word in ["right", "left"] {
            let range = (view.text as NSString).range(of: word)
            // Edit between letters. Replacing up to an emphasis delimiter can
            // legitimately request a full parse because its flanking changed.
            let interior = NSRange(location: range.location + 1, length: 1)
            view.selectedRange = interior
            view.textStorage.replaceCharacters(in: interior, with: NSAttributedString(string: "é字"))
            controller.textViewDidChange(view)
            controller.textViewDidChangeSelection(view)
            _ = controller.parseCache.current()
        }
        let recorder = StorageEditRecorder()
        view.textStorage.delegate = recorder
        controller.applyRendering(preservingSelection: true)
        XCTAssertFalse(recorder.ranges.isEmpty)
        let middle = NSRange(location: view.textStorage.length / 2, length: 20)
        XCTAssertTrue(recorder.ranges.allSatisfy { NSIntersectionRange($0, middle).length == 0 })
        for word in ["lé字ft", "ré字ght"] {
            let range = (view.text as NSString).range(of: word)
            let font = try XCTUnwrap(view.textStorage.attribute(
                .font,
                at: range.location + 1,
                effectiveRange: nil
            ) as? UIFont)
            XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitBold))
        }
    }

    func testReloadOfEquivalentUnicodeUpdatesSourceAndStyleOffsets() throws {
        let original = "A é **bold** word."
        let replacement = "A e\u{301} **bold** word."
        let controller = editor(original)
        controller.source = replacement
        XCTAssertEqual(Array(controller.source.utf8), Array(replacement.utf8))
        let parsed = controller.parsedDocument(for: replacement)
        XCTAssertEqual(Array(parsed.source.utf8), Array(replacement.utf8))
        let range = (replacement as NSString).range(of: "bold")
        let font = try XCTUnwrap(controller.textView.textStorage.attribute(
            .font,
            at: NSMaxRange(range) - 1,
            effectiveRange: nil
        ) as? UIFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitBold))
    }

    func testEditsAndCaretMovesMatchFreshRenderingAcrossDependentBlocks() throws {
        let spacer = String(repeating: "A paragraph of plain text.\r\n\r\n", count: 8)
        let source = "[toc]\r\n\r\nRead the note[^n].\r\n\r\n" + spacer
            + "# An early title\r\n\r\n跨行 **first\r\nsecond**.\r\n\r\n"
            + "> | Header |\r\n> | --- |\r\n> | Cell |\r\n\r\n"
            + "- List item\r\n  continued\r\n  another line\r\n\r\n" + spacer
            + "[^n]: Body\r\n    more\r\n    final line\r\n\r\n## Later title\r\n"
        let controller = editor(source)
        let view = controller.textView
        func compare(file: StaticString = #filePath, line: UInt = #line) {
            controller.applyRendering(preservingSelection: true)
            let reference = fullRenderReference(
                for: controller.source,
                frame: view.frame,
                selection: view.selectedRange
            )
            XCTAssertEqual(Array(view.textStorage.string.utf8), Array(reference.source.utf8), file: file, line: line)
            assertSemanticallyEqual(
                view.textStorage,
                reference.textView.textStorage,
                caret: view.selectedRange.location,
                file: file,
                line: line
            )
        }
        for text in ["second", "Header", "Cell", "early"] {
            view.selectedRange = (view.text as NSString).range(of: text)
            compare()
        }
        for (word, replacement) in [("early", "新标题"), ("Cell", "Edited"), ("final line", "more detail"),
                                    ("- List", "Plain"), ("**first", "first"), ("Read", "Read\r\nagain")] {
            let range = (controller.source as NSString).range(of: word)
            XCTAssertNotEqual(range.location, NSNotFound)
            view.textStorage.replaceCharacters(in: range, with: replacement)
            view.selectedRange = NSRange(location: range.location + replacement.utf16.count, length: 0)
            controller.textViewDidChange(view)
            controller.textViewDidChangeSelection(view)
            compare()
        }
        let toc = try XCTUnwrap(view.textStorage.attribute(
            .hiMarkdownTableOfContents,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownTableOfContentsGlyph)
        XCTAssertEqual(
            toc.entries.map(\.sourceLocation),
            ["# An", "## Later"].map { (controller.source as NSString).range(of: $0).location }
        )
    }

    func testReloadRestoresStylesAfterAnUnrenderedEdit() throws {
        let source = "# Title\n\nA **bold** word."
        let controller = editor(source)
        let view = controller.textView
        view.textStorage.append(NSAttributedString(string: "x"))
        controller.textViewDidChange(view)
        controller.source = source
        let word = (source as NSString).range(of: "bold")
        let font = try XCTUnwrap(view.textStorage.attribute(.font, at: word.location, effectiveRange: nil) as? UIFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitBold))
    }

    func testCaretAtFenceAndTableBoundariesMatchesFreshRendering() {
        let lines = ["Leading text", "", "```swift", "let value = 3", "```", "",
                     "$$", "a + b", "$$", "", "> | H |", "> | --- |", "> | row |",
                     "", "| H |", "| --- |", "| **body** |", "", "End."]
        let source = lines.joined(separator: "\n")
        let controller = editor(source)
        var start = 0
        for line in lines {
            for location in [start, start + line.utf16.count] {
                controller.textView.selectedRange = NSRange(location: location, length: 0)
                // A caret that is put into the gap between two blocks goes on to the line beside it.
                let selection = controller.textView.selectedRange
                controller.applyRendering(preservingSelection: true)
                let reference = fullRenderReference(for: source, frame: controller.textView.frame, selection: selection)
                assertSemanticallyEqual(
                    controller.textView.textStorage,
                    reference.textView.textStorage,
                    caret: location
                )
            }
            start += line.utf16.count + 1
        }
    }

    func testPlainReplacementWithIdenticalTextRestoresItsFormatting() throws {
        let controller = editor("Prefix **bold** suffix.")
        let view = controller.textView
        let word = (controller.source as NSString).range(of: "bold")
        view.selectedRange = NSRange(location: 0, length: 0)
        controller.applyRendering(preservingSelection: true)
        let plain = NSAttributedString(string: "bold", attributes: [.font: UIFont.systemFont(ofSize: 12)])
        view.textStorage.replaceCharacters(in: word, with: plain)
        controller.textViewDidChange(view)
        controller.applyRendering(preservingSelection: true)
        let font = try XCTUnwrap(view.textStorage.attribute(.font, at: word.location, effectiveRange: nil) as? UIFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.traitBold))
    }

    func testEquivalentUnicodeEditReachesDocumentSaveBytes() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        let document = MarkdownUIDocument(fileURL: url)
        let source = "A é\r\n"
        let type = "net.daringfireball.markdown"
        try document.load(fromContents: Data(source.utf8), ofType: type)
        let host = EditorViewController(document: document)
        host.loadViewIfNeeded()
        host.controller.source = document.source
        let view = host.controller.textView
        view.textStorage.replaceCharacters(in: NSRange(location: 2, length: 1), with: "e\u{301}")
        host.controller.textViewDidChange(view)
        let saved = try XCTUnwrap(try document.contents(forType: type) as? Data)
        XCTAssertEqual(saved, Data("A e\u{301}\r\n".utf8))
    }

    func testTableCellCommitKeepsTheTypedUnicodeBytes() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Café | 1 |\n"
        let controller = editor(source)
        let context = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        field.text = "Cafe\u{301}"
        controller.commitActiveCellEditor()
        XCTAssertEqual(
            Array(controller.source.utf8),
            Array(source.replacingOccurrences(of: "é", with: "e\u{301}").utf8)
        )
    }
}

private final class StorageEditRecorder: NSObject, NSTextStorageDelegate {
    var masks: [NSTextStorage.EditActions] = []
    var ranges: [NSRange] = []

    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorage.EditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        masks.append(editedMask)
        ranges.append(editedRange)
    }
}

import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownFormattedSelectionTests: XCTestCase {
    func testCopyCutAndTypingAcrossBoldAndLinkKeepEachFragmentValid() throws {
        let original = "A **bold phrase** and a [linked phrase](https://example.com/report \"Report\") finish here."
        var source = original
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.updateText(source)
        let raw = original as NSString
        let start = raw.range(of: "bold").location + 1
        let end = NSMaxRange(raw.range(of: "linke"))
        let selection = NSRange(location: start, length: end - start)
        view.setSelectedRange(selection)
        let plan = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
        let fragment = try XCTUnwrap(view.selectedSourceForPasteboard(using: plan))
        XCTAssertEqual(fragment, "**old phrase** and a [linke](https://example.com/report \"Report\")")

        XCTAssertTrue(host.container.deleteSelectedSource(using: plan))
        XCTAssertEqual(source, "A **b**[d phrase](https://example.com/report \"Report\") finish here.")
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(source, original)
        XCTAssertEqual(view.selectedRange(), selection)

        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(source, "A **b**x[d phrase](https://example.com/report \"Report\") finish here.")
        XCTAssertEqual(view.selectedRange(), NSRange(location: "A **b**x".utf16.count, length: 0))
        undo.undo()
        XCTAssertEqual(source, original)
        XCTAssertEqual(view.selectedRange(), selection)
    }

    /// `x_word_` is not emphasis, so typing against a neighbor changes its marker.
    func testTypingAgainstUnderscoreEmphasisKeepsItFormatted() throws {
        let cases = [
            ("One **bold words** and _slanted text_ end", "** and _", "One **bold words**Z*slanted text* end"),
            ("One _slanted_ and **bold** end", "_ and **", "One *slanted*Z**bold** end"),
            ("One **bold** and _slanted_ end", "** and ", "One **bold**Z*slanted* end")
        ]
        for (source, selected, expected) in cases {
            var text = source
            let host = makeMarkdownTextViewFocusedEditor()
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { text = $0 }))
            host.container.textView.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            host.container.updateText(source)
            host.container.textView.setSelectedRange((source as NSString).range(of: selected))
            host.container.textView.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(host.container.textView.string, expected)
        }
    }

    func testCopyPartialReferenceLabelCarriesTheDestinationToAnotherDocument() throws {
        let container = MarkdownTextViewContainer()
        let source = "Use [trail map][guide] today.\n\n[guide]: /map \"Survey\""
        container.updateText(source)
        let raw = source as NSString
        let start = raw.range(of: "trail").location + 1
        let end = NSMaxRange(raw.range(of: " today"))
        container.textView.setSelectedRange(NSRange(location: start, length: end - start))
        let plan = try XCTUnwrap(container.textView.selectionReplacementPlan(replacementLength: 0))
        XCTAssertEqual(container.textView.selectedSourceForPasteboard(using: plan), "[rail map](/map \"Survey\") today")
        container.sourceCodeMode = true
        XCTAssertEqual(container.textView.selectedSourceForPasteboard(using: plan), "rail map][guide] today")
    }

    func testCopyProseAroundReferenceIncludesItsDestinationIfDefinitionStaysBehind() throws {
        let container = MarkdownTextViewContainer()
        let source = "Read [trail][guide] now.\n\n[guide]: /map \"Survey\"\n\nLater."
        container.updateText(source)
        let view = container.textView
        view.setSelectedRange((source as NSString).range(of: "Read [trail][guide] now."))
        let fragment = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
        XCTAssertEqual(view.selectedSourceForPasteboard(using: fragment), "Read [trail](/map \"Survey\") now.")

        let withDefinition = "Read [trail][guide] now.\n\n[guide]: /map \"Survey\""
        view.setSelectedRange((source as NSString).range(of: withDefinition))
        let selfContained = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
        XCTAssertEqual(view.selectedSourceForPasteboard(using: selfContained), withDefinition)
    }

    func testCutAfterALiteralBackslashKeepsReopenedBold() throws {
        let container = MarkdownTextViewContainer()
        let source = #"Intro \ between **bold**"#
        container.updateText(source)
        let view = container.textView
        view.setSelectedRange((source as NSString).range(of: " between **b"))
        let plan = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))

        XCTAssertTrue(container.deleteSelectedSource(using: plan))
        XCTAssertEqual(view.string, #"Intro \\**old**"#)
    }

    func testPasteIntoACrossFormatSelectionAndPasteAcrossOneBoldRun() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("new", forType: .string)
        let original = "**ab** and [cd](note.md)"
        container.updateText(original)
        let source = original as NSString
        let start = source.range(of: "b").location
        let end = NSMaxRange(source.range(of: "c"))
        view.setSelectedRange(NSRange(location: start, length: end - start))
        XCTAssertTrue(view.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(view.string, "**a**new[d](note.md)")

        pasteboard.clearContents()
        pasteboard.setString("one\n\ntwo", forType: .string)
        container.updateText("**left middle right**")
        view.setSelectedRange((view.string as NSString).range(of: " middle "))
        XCTAssertTrue(view.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(view.string, "**left**one\n\ntwo**right**")
    }

    func testDeleteJoinsCompatibleFormattingAndSeparatesDifferentDelimiters() throws {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        for (source, expected) in [
            ("**ab** and **cd**", "**ad**"),
            ("**ab** and *cd*", "**a**_d_")
        ] {
            container.updateText(source)
            let raw = source as NSString
            let start = raw.range(of: "b").location
            let end = NSMaxRange(raw.range(of: "c"))
            view.setSelectedRange(NSRange(location: start, length: end - start))
            let plan = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
            XCTAssertTrue(container.deleteSelectedSource(using: plan))
            XCTAssertEqual(view.string, expected)
        }
    }

    func testUnderscoreFormattingSurvivesWordJoinsAndPastedBackslashes() throws {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        for (source, selected, expected) in [
            ("Plain and _formatted_", " and _f", "Plain*ormatted*"),
            ("_ab_ and word", "b_ and w", "*a*ord")
        ] {
            container.updateText(source)
            view.setSelectedRange((source as NSString).range(of: selected))
            let plan = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
            XCTAssertTrue(container.deleteSelectedSource(using: plan))
            XCTAssertEqual(view.string, expected)
        }
        let source = "**ab** and [cd](note.md)"
        container.updateText(source)
        view.setSelectedRange((source as NSString).range(of: "b** and [c"))
        pasteboard.setString("\\", forType: .string)
        XCTAssertTrue(view.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(view.string, "**a**\\\\[d](note.md)")
    }

    func testURLPasteUsesVisibleLabelAcrossFormatting() {
        let container = MarkdownTextViewContainer()
        let view = container.textView
        let source = "**bold** prose"
        container.updateText(source)
        view.setSelectedRange((source as NSString).range(of: "old** p"))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("https://example.com", forType: .string)
        XCTAssertTrue(view.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(view.string, "**b**[old p](https://example.com)rose")
    }

    func testCutRepairsSeparateVisualSelectionsInOneUndoStep() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "**ab** and [cd](note.md)\n\n**ef** and [gh](next.md)"
        container.updateText(source)
        let ns = source as NSString
        let ranges = [ns.range(of: "b** and [c"), ns.range(of: "f** and [g")].map(NSValue.init(range:))
        view.selectedRanges = ranges
        let plan = try XCTUnwrap(view.selectionReplacementPlan(replacementLength: 0))
        XCTAssertTrue(container.deleteSelectedSource(using: plan))
        XCTAssertEqual(view.string, "**a**[d](note.md)\n\n**e**[h](next.md)")
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRanges, ranges)
    }

    func testWindowEditCommitPublishesTheFormattedCandidateBeforeSavingOrSwitching() {
        let original = "**ab** and [cd](note.md)"
        var source = original
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.updateText(original)
        view.setSelectedRange((original as NSString).range(of: "b** and [c"))
        view.setMarkedText(
            "你",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertEqual(source, original)

        NotificationCenter.default.post(name: .commitHiMarkdownPendingEditorEdits, object: host.window)

        XCTAssertEqual(source, "**a**你[d](note.md)")
        XCTAssertFalse(view.hasMarkedText())
    }

    func testConvertingOneSyllableAcrossFormattingPreservesTheRemainingDraft() throws {
        let original = "**ab** and [cd](note.md)"
        var source = original
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.updateText(original)
        let selection = (original as NSString).range(of: "b** and [c")
        view.setSelectedRange(selection)
        view.setMarkedText(
            "nihao", selectedRange: NSRange(location: 5, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        let syllable = NSRange(location: view.markedRange().location, length: 2)
        view.insertText("你", replacementRange: syllable)
        XCTAssertEqual(view.string, "**a**你hao[d](note.md)")
        XCTAssertEqual(source, view.string)
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(source, original)
        XCTAssertEqual(view.selectedRange(), selection)
    }

    func testMarkedTextReplacementAcrossFormattingKeepsBothSidesValid() throws {
        let original = "**ab** and [cd](note.md)"
        var source = original
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.updateText(original)
        let selection = (original as NSString).range(of: "b** and [c")
        view.setSelectedRange(selection)
        view.setMarkedText(
            "ni",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(source, original, "Provisional unbalanced source must not reach autosave")
        host.container.updateTextDeferringRender(source)
        XCTAssertTrue(view.hasMarkedText(), "An unchanged binding update must not discard the candidate")
        view.insertText("你", replacementRange: view.markedRange())
        XCTAssertEqual(source, "**a**你[d](note.md)")
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(source, original)
        XCTAssertEqual(view.selectedRange(), selection)
        undo.redo()
        XCTAssertEqual(source, "**a**你[d](note.md)")
        undo.undo()
        view.setMarkedText(
            "n",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: view.markedRange())
        XCTAssertEqual(source, original)
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: view.markedRange())
        XCTAssertEqual(source, original)
        XCTAssertEqual(view.string, original)
        XCTAssertEqual(view.selectedRange(), selection)
    }
}

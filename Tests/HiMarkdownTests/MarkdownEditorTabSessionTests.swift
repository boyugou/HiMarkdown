import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

final class MarkdownEditorTabSessionTests: XCTestCase {
    @MainActor
    func testRevisitingATabRestoresItsCaretAndReadingPosition() throws {
        let alpha = (1...75).map { "Alpha paragraph \($0)." }.joined(separator: "\n\n")
        let beta = (1...75).map { "Beta paragraph \($0)." }.joined(separator: "\n\n")
        let tabs = EditorTabs(alpha: alpha, beta: beta)

        tabs.activate(tabs.alpha)
        let alphaCaret = (alpha as NSString).range(of: "Alpha paragraph 36.").upperBound
        tabs.view.setSelectedRange(NSRange(location: alphaCaret, length: 0))
        let alphaY = try tabs.setVisibleLine(at: alphaCaret)
        XCTAssertGreaterThan(alphaY, 400)

        tabs.activate(tabs.beta)
        XCTAssertEqual(tabs.view.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertEqual(tabs.viewportY, 0, accuracy: 2)
        let betaCaret = (beta as NSString).range(of: "Beta paragraph 63.").upperBound
        tabs.view.setSelectedRange(NSRange(location: betaCaret, length: 0))
        let betaY = try tabs.setVisibleLine(at: betaCaret)

        tabs.activate(tabs.alpha)
        XCTAssertEqual(tabs.view.selectedRange(), NSRange(location: alphaCaret, length: 0))
        XCTAssertEqual(tabs.viewportY, alphaY, accuracy: 2)
        tabs.view.insertText("X", replacementRange: tabs.view.selectedRange())
        XCTAssertTrue(tabs.text[tabs.alpha]?.contains("Alpha paragraph 36.X") == true)
        XCTAssertEqual(tabs.text[tabs.beta], beta)

        tabs.activate(tabs.beta)
        XCTAssertEqual(tabs.view.selectedRange(), NSRange(location: betaCaret, length: 0))
        XCTAssertEqual(tabs.viewportY, betaY, accuracy: 2)
    }

    @MainActor
    func testRevisitingATabAfterModeChangeRestoresReadingWithoutMovingOffscreenCaret() throws {
        let alpha = (1...50).map { "## Alpha section \($0)\n\nBody text." }.joined(separator: "\n\n")
        let tabs = EditorTabs(alpha: alpha, beta: "## Beta")
        tabs.activate(tabs.alpha)
        let section = (alpha as NSString).range(of: "## Alpha section 31").location
        let lineOffset: CGFloat = -2
        XCTAssertGreaterThan(try tabs.setVisibleLine(at: section, lineOffset: lineOffset), 400)
        XCTAssertEqual(tabs.view.selectedRange().location, 0)

        tabs.activate(tabs.beta)
        tabs.host.container.sourceCodeMode = true
        tabs.activate(tabs.alpha)
        XCTAssertEqual(try tabs.lineTop(at: section) - tabs.viewportY, lineOffset, accuracy: 2)
        XCTAssertEqual(tabs.view.selectedRange().location, 0)
    }

    @MainActor
    func testDeferredTabRenderRestoresReadingAndRespectsSubsequentNavigation() throws {
        var runRender: (() -> Void)?
        let scheduler = RenderScheduler(schedule: { runRender = $0 })
        let alpha = (1...1_350).map { "Section \($0) with enough words to wrap in a narrower editor." }
            .joined(separator: "\n\n")
        XCTAssertGreaterThan(alpha.utf16.count, 64_000)
        let tabs = EditorTabs(alpha: alpha, beta: "Beta", renderScheduler: scheduler)
        tabs.activate(tabs.alpha)
        let section = (alpha as NSString).range(of: "Section 650 ").location
        let position = try tabs.setVisibleLine(at: section, lineOffset: -2)

        tabs.activate(tabs.beta)
        tabs.activate(tabs.alpha)
        XCTAssertNotNil(tabs.host.container.pendingDocumentViewport)
        runRender?()
        XCTAssertEqual(tabs.viewportY, position, accuracy: 2)
        XCTAssertEqual(tabs.view.selectedRange().location, 0)

        tabs.activate(tabs.beta)
        tabs.activate(tabs.alpha)
        let revealed = (alpha as NSString).range(of: "Section 8 ")
        tabs.host.container.scrollToRange(revealed, selectsRange: true)
        runRender?()
        XCTAssertEqual(tabs.view.selectedRange(), revealed)
        XCTAssertLessThan(tabs.viewportY, position / 2)
    }

    @MainActor
    func testDocumentHistoriesSurviveSwitchingAndNeverShareUndo() throws {
        let tabs = EditorTabs(alpha: "Alpha", beta: "Beta")
        tabs.activate(tabs.alpha)
        tabs.append("1")
        let alphaUndo = try XCTUnwrap(tabs.view.undoManager)
        XCTAssertTrue(alphaUndo.canUndo)

        tabs.activate(tabs.beta)
        let betaUndo = try XCTUnwrap(tabs.view.undoManager)
        XCTAssertFalse(betaUndo.canUndo)
        tabs.append("2")

        tabs.activate(tabs.alpha)
        let currentUndo = try XCTUnwrap(tabs.view.undoManager)
        XCTAssertTrue(currentUndo === alphaUndo)
        XCTAssertTrue(currentUndo.canUndo)
        XCTAssertTrue(tabs.view.tryToPerform(NSSelectorFromString("undo:"), with: nil))
        XCTAssertEqual(tabs.text[tabs.alpha], "Alpha")
        XCTAssertEqual(tabs.text[tabs.beta], "Beta2")

        tabs.activate(tabs.beta)
        XCTAssertTrue(tabs.view.undoManager === betaUndo)
        XCTAssertTrue(betaUndo.canUndo)
        betaUndo.undo()
        XCTAssertEqual(tabs.text[tabs.beta], "Beta")

        tabs.activate(tabs.alpha)
        XCTAssertTrue(alphaUndo.canRedo)
        XCTAssertTrue(tabs.view.tryToPerform(NSSelectorFromString("redo:"), with: nil))
        XCTAssertEqual(tabs.text[tabs.alpha], "Alpha1")
        XCTAssertEqual(tabs.text[tabs.beta], "Beta")
    }

    @MainActor
    func testIdenticalTextDoesNotShareSelectionsOrRedo() throws {
        let tabs = EditorTabs(alpha: "Same text.", beta: "Same text.")
        tabs.activate(tabs.alpha)
        tabs.append("X")
        let alphaUndo = try XCTUnwrap(tabs.view.undoManager)
        alphaUndo.undo()
        let alphaSelection = NSRange(location: 5, length: 4)
        tabs.view.setSelectedRange(alphaSelection)

        tabs.activate(tabs.beta)
        XCTAssertEqual(tabs.view.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertFalse(try XCTUnwrap(tabs.view.undoManager).canRedo)

        tabs.activate(tabs.alpha)
        XCTAssertEqual(tabs.view.selectedRange(), alphaSelection)
        XCTAssertTrue(try XCTUnwrap(tabs.view.undoManager).canRedo)
    }

    @MainActor
    func testTabSwitchCommitsFormattedCompositionOnlyInItsOriginalDocument() throws {
        let original = "**ab** and [cd](note.md)"
        let tabs = EditorTabs(alpha: original, beta: "Beta")
        tabs.activate(tabs.alpha)
        let selection = (original as NSString).range(of: "b** and [c")
        tabs.view.setSelectedRange(selection)
        tabs.view.setMarkedText(
            "你",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(tabs.view.hasMarkedText())
        XCTAssertEqual(tabs.text[tabs.alpha], original)

        tabs.activate(tabs.beta)

        XCTAssertEqual(tabs.text[tabs.alpha], "**a**你[d](note.md)")
        XCTAssertEqual(tabs.text[tabs.beta], "Beta")
        XCTAssertFalse(tabs.view.hasMarkedText())
        XCTAssertFalse(try XCTUnwrap(tabs.view.undoManager).canUndo)
        tabs.activate(tabs.alpha)
        try XCTUnwrap(tabs.view.undoManager).undo()
        XCTAssertEqual(tabs.text[tabs.alpha], original)
        XCTAssertEqual(tabs.view.selectedRange(), selection)
    }

    @MainActor
    func testExternalReplacementInvalidatesOnlyTheHistoryOfTheChangedDocument() throws {
        let tabs = EditorTabs(alpha: "Alpha", beta: "Beta")
        tabs.activate(tabs.alpha)
        tabs.append("1")
        tabs.view.setSelectedRange(NSRange(location: 2, length: 3))
        tabs.activate(tabs.beta)
        tabs.append("2")

        tabs.text[tabs.alpha] = "Reloaded Alpha"
        tabs.activate(tabs.alpha)
        XCTAssertEqual(tabs.view.string, "Reloaded Alpha")
        XCTAssertEqual(tabs.view.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertFalse(try XCTUnwrap(tabs.view.undoManager).canUndo)

        tabs.activate(tabs.beta)
        XCTAssertTrue(try XCTUnwrap(tabs.view.undoManager).canUndo)
        tabs.text[tabs.beta] = "Reloaded Beta"
        tabs.activate(tabs.beta)
        XCTAssertEqual(tabs.view.string, "Reloaded Beta")
        XCTAssertFalse(try XCTUnwrap(tabs.view.undoManager).canUndo)
    }
}

@MainActor
private final class EditorTabs {
    let alpha = UUID()
    let beta = UUID()
    let host: MarkdownTextViewFocusedEditor
    var text: [UUID: String]
    lazy var coordinator = MarkdownEditorCoordinator(text: binding(for: alpha))

    var view: MarkdownTextView { host.container.textView }
    var viewportY: CGFloat { host.container.scrollView.contentView.bounds.minY }

    init(alpha: String, beta: String, renderScheduler: RenderScheduler = RenderScheduler()) {
        host = makeMarkdownTextViewFocusedEditor(renderScheduler: renderScheduler)
        text = [self.alpha: alpha, self.beta: beta]
        host.window.setContentSize(NSSize(width: 640, height: 250))
        host.container.layoutSubtreeIfNeeded()
        view.delegate = coordinator
    }

    func activate(_ id: UUID) {
        host.container.installDocumentSession(id)
        coordinator.installTextBinding(binding(for: id))
        host.container.updateTextDeferringRender(coordinator.currentText)
    }

    func append(_ value: String) {
        let end = NSRange(location: view.string.utf16.count, length: 0)
        view.setSelectedRange(end)
        view.insertText(value, replacementRange: end)
    }

    func setVisibleLine(at location: Int, lineOffset: CGFloat = 40) throws -> CGFloat {
        host.container.applyMarkdownRendering(preservingSelection: true)
        host.container.ensureFullDocumentLayout()
        let line = try lineTop(at: location)
        host.container.scrollView.contentView.scroll(to: NSPoint(x: 0, y: line - lineOffset))
        return viewportY
    }

    func lineTop(at location: Int) throws -> CGFloat {
        let manager = try XCTUnwrap(view.layoutManager)
        manager.ensureLayout(forCharacterRange: NSRange(location: location, length: 1))
        let glyph = manager.glyphIndexForCharacter(at: location)
        return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + view.textContainerOrigin.y
    }

    private func binding(for id: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.text[id] ?? "" },
            set: { [weak self] in self?.text[id] = $0 }
        )
    }
}

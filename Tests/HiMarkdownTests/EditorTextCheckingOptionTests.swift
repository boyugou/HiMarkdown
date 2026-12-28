import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

/// The spelling and substitution options: kept for the app, applied to every
/// editor, and shown by the menus with a checkmark.
@MainActor
final class EditorTextCheckingOptionTests: XCTestCase {
    /// These tests change the stored values, which an override would hide.
    override func setUp() async throws {
        let defaults = UserDefaults.standard
        for key in EditorTextCheckingOption.allCases.map(\.preferenceKey) {
            let stored = defaults.object(forKey: key)
            defaults.removeObject(forKey: key)
            addTeardownBlock { @MainActor in defaults.set(stored, forKey: key) }
        }
    }

    private func makeEditor(_ text: String) -> MarkdownTextViewContainer {
        let editor = MarkdownTextViewContainer()
        editor.updateText(text)
        return editor
    }

    private func states(of view: NSTextView) -> [Bool] {
        [
            view.isContinuousSpellCheckingEnabled, view.isGrammarCheckingEnabled,
            view.isAutomaticSpellingCorrectionEnabled, view.smartInsertDeleteEnabled,
            view.isAutomaticQuoteSubstitutionEnabled, view.isAutomaticDashSubstitutionEnabled,
            view.isAutomaticLinkDetectionEnabled, view.isAutomaticTextReplacementEnabled,
        ]
    }

    func testEditorsStartWithTheDefaults() {
        let editor = makeEditor("Text")
        XCTAssertEqual(states(of: editor.textView), [true, false, false, true, false, false, false, false])
    }

    func testEveryActionOfTheTextViewReachesAllEditorsAndTheNextOne() {
        let first = makeEditor("One")
        let second = makeEditor("Two")
        let actions: [(MarkdownTextView) -> Void] = [
            { $0.toggleContinuousSpellChecking(nil) }, { $0.toggleGrammarChecking(nil) },
            { $0.toggleAutomaticSpellingCorrection(nil) }, { $0.toggleSmartInsertDelete(nil) },
            { $0.toggleAutomaticQuoteSubstitution(nil) }, { $0.toggleAutomaticDashSubstitution(nil) },
            { $0.toggleAutomaticLinkDetection(nil) }, { $0.toggleAutomaticTextReplacement(nil) },
        ]
        var expected = states(of: first.textView)
        for (index, action) in actions.enumerated() {
            action(first.textView)
            expected[index].toggle()
            XCTAssertEqual(states(of: first.textView), expected)
            XCTAssertEqual(states(of: second.textView), expected)
        }
        XCTAssertEqual(states(of: makeEditor("Three").textView), expected)
        XCTAssertEqual(second.textView.string, "Two")
    }

    /// Drawing the page switches spelling off for a moment. That is not a choice.
    func testDrawingDoesNotChangeTheChoice() {
        let editor = makeEditor("# Title\n\nText")
        editor.updateText("# Title\n\nOther text")
        XCTAssertTrue(EditorBehaviorPreferenceToggle.Target.textChecking(.checkSpelling).value())
        XCTAssertTrue(editor.textView.isContinuousSpellCheckingEnabled)
    }

    func testTheMenuItemShowsAndChangesTheState() async throws {
        let command = try XCTUnwrap(AppCommandDefinition.textSubstitutionCommands.first { $0.id == "smart-quotes" })
        let target = try XCTUnwrap(command.behaviorPreferenceTarget)
        let menu = NSHostingMenu(rootView: CommandPreferenceToggle(command, target: target))
        func item() throws -> NSMenuItem {
            menu.update()
            return try XCTUnwrap(menu.items.first)
        }
        XCTAssertEqual(try item().state, .off)

        let editor = makeEditor("Text")
        editor.textView.toggleAutomaticQuoteSubstitution(nil)
        for _ in 0..<100 where try item().state == .off {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(try item().state, .on)

        let shown = try item()
        XCTAssertTrue(NSApplication.shared.sendAction(try XCTUnwrap(shown.action), to: shown.target, from: shown))
        for _ in 0..<100 where try item().state == .on {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(try item().state, .off)
        XCTAssertFalse(editor.textView.isAutomaticQuoteSubstitutionEnabled)
    }

    func testContextMenuOffersAllHeadingLevels() throws {
        let editor = makeMarkdownTextViewFocusedEditor().container
        editor.updateText("Title")
        let menu = NSMenu()
        editor.textView.appendWritingContextMenuItems(to: menu)
        let headings = try XCTUnwrap(menu.items.last?.submenu?.items.first?.submenu)
        XCTAssertEqual(headings.items.count, 7, "\(headings.items.map(\.title))")

        for level in 1...6 {
            let action = try XCTUnwrap(headings.items[level].action)
            editor.perform(action)
            XCTAssertEqual(editor.textView.string, String(repeating: "#", count: level) + " Title")
        }
    }
}

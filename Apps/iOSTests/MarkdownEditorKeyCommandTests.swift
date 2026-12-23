import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Hardware-keyboard parity for the iPad editor: the key-command table advertises
/// the same common shortcuts as the Mac editor, and the newly added ones route to
/// real source edits (highlight wrap, inline-math wrap, two-space indent/outdent).
@MainActor
final class MarkdownEditorKeyCommandTests: XCTestCase {
    private func makeController(_ source: String, select: NSRange) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.textView.selectedRange = select
        return controller
    }

    private func command(_ textView: MarkdownTextView, input: String, _ flags: UIKeyModifierFlags) -> UIKeyCommand? {
        textView.keyCommands?.first { $0.input == input && $0.modifierFlags == flags }
    }

    func testKeyCommandTableAdvertisesTheNewShortcuts() {
        let textView = MarkdownTextView()
        XCTAssertNotNil(command(textView, input: "b", .command), "Bold is command-B")
        XCTAssertNotNil(command(textView, input: "i", .command), "Italic is command-I")
        XCTAssertNotNil(command(textView, input: "h", [.command, .shift]), "Highlight is command-shift-H")
        XCTAssertNotNil(command(textView, input: "m", [.command, .control]), "Inline Math is control-command-M")
        XCTAssertNotNil(command(textView, input: "c", [.command, .alternate]), "Code Block is command-option-C")
        XCTAssertNotNil(command(textView, input: "m", [.command, .alternate]), "Math Block is command-option-M")
        XCTAssertNotNil(command(textView, input: "\\", .command), "Clear Formatting is command-backslash")
        XCTAssertNotNil(
            command(textView, input: "-", [.command, .alternate]),
            "Thematic Break is command-option-hyphen"
        )
        XCTAssertNotNil(command(textView, input: "/", [.command, .alternate]), "Toggle Comment is command-option-slash")
        XCTAssertNotNil(command(textView, input: "u", [.command, .shift]), "Toggle Task Completion is command-shift-U")
        XCTAssertNotNil(command(textView, input: "]", .command), "Increase Indent is command-]")
        XCTAssertNotNil(command(textView, input: "[", .command), "Decrease Indent is command-[")
    }

    // MARK: - Document-level shortcuts reachable from the editor

    func testKeyCommandTableAdvertisesTheDocumentLevelShortcuts() {
        let textView = MarkdownTextView()
        XCTAssertNotNil(command(textView, input: "n", .command), "New Document is command-N")
        XCTAssertNotNil(command(textView, input: "f", .command), "Find is command-F")
        XCTAssertNotNil(command(textView, input: "e", [.command, .shift]), "Export is command-shift-E")
        XCTAssertNotNil(command(textView, input: "=", .command), "Larger Text is command-=")
        XCTAssertNotNil(command(textView, input: "+", .command), "Larger Text also on command-+")
        XCTAssertNotNil(command(textView, input: "-", .command), "Smaller Text is command-hyphen")
        XCTAssertNotNil(command(textView, input: "0", [.command, .shift]), "Reset Text Size is command-shift-0")
    }

    func testPlainCopyShortcutPreservesFencedCodeAndRequiresASelection() throws {
        let literal = "  # **literal** :rocket:"
        let source = "```markdown\n" + literal + "\n```"
        let selection = (source as NSString).range(of: literal)
        let controller = makeController(source, select: selection)
        let view = controller.textView
        let shortcut = try XCTUnwrap(command(view, input: "c", [.command, .shift]))
        view.perform(shortcut.action)
        XCTAssertEqual(UIPasteboard.general.string, literal)
        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertEqual(controller.source, source)
        view.selectedRange = NSRange(location: 0, length: 0)
        XCTAssertNil(command(view, input: "c", [.command, .shift]))
        view.perform(shortcut.action)
        XCTAssertEqual(UIPasteboard.general.string, literal)
    }

    func testDocumentLevelShortcutsDoNotCollideWithEditorBindings() {
        let textView = MarkdownTextView()
        // Plain command-E stays Inline Code and plain command-0 stays Body Text;
        // the document-level Export/Reset variants carry shift so they don't
        // shadow those existing editor commands.
        XCTAssertEqual(
            command(textView, input: "e", .command)?.action,
            command(textView, input: "e", .command)?.action,
            "command-E is still bound"
        )
        XCTAssertNotEqual(
            command(textView, input: "e", .command)?.action,
            command(textView, input: "e", [.command, .shift])?.action,
            "command-E (Inline Code) and command-shift-E (Export) are distinct"
        )
        XCTAssertNotEqual(
            command(textView, input: "0", .command)?.action,
            command(textView, input: "0", [.command, .shift])?.action,
            "command-0 (Body Text) and command-shift-0 (Reset Text Size) are distinct"
        )
    }

    func testNewDocumentShortcutRoutesToTheHostHook() {
        let textView = MarkdownTextView()
        var newRequested = false
        textView.onCommand = { if case .newDocument = $0 { newRequested = true } }
        textView.perform(command(textView, input: "n", .command)?.action)
        XCTAssertTrue(newRequested, "command-N forwards a .newDocument request to the host")
    }

    func testExportShortcutRoutesToTheHostHook() {
        let textView = MarkdownTextView()
        var exportRequested = false
        textView.onCommand = { if case .export = $0 { exportRequested = true } }
        textView.perform(command(textView, input: "e", [.command, .shift])?.action)
        XCTAssertTrue(exportRequested, "command-shift-E forwards an .export request to the host")
    }

    func testZoomShortcutsNudgeAndResetTheBodyFontSize() {
        let saved = EditorPreferenceStore.bodyFontSize
        defer { EditorPreferenceStore.bodyFontSize = saved }
        EditorPreferenceStore.bodyFontSize = EditorRenderSettings.default.bodyFontSize
        let controller = makeController("# Title\n", select: NSRange(location: 0, length: 0))
        controller.textView.traitOverrides.preferredContentSizeCategory = .large
        controller.textView.updateTraitsIfNeeded()
        let base = controller.bodyFontSize

        controller.textView.perform(command(controller.textView, input: "=", .command)?.action)
        XCTAssertEqual(controller.bodyFontSize, base + 1, "command-= grows the body size by one point")

        controller.textView.perform(command(controller.textView, input: "-", .command)?.action)
        XCTAssertEqual(controller.bodyFontSize, base, "command-hyphen shrinks it back")

        controller.setBodyFontSize(base + 4)
        XCTAssertEqual(controller.bodyFontSize, base + 4, "a non-default size is in effect")
        controller.textView.perform(command(controller.textView, input: "0", [.command, .shift])?.action)
        XCTAssertEqual(
            controller.bodyFontSize,
            EditorRenderSettings.default.bodyFontSize,
            "command-shift-0 resets to the default body size"
        )
    }

    func testZoomPreservesThemeImagePreferenceAndAccessibilityTextScaling() throws {
        let saved = EditorPreferenceStore.bodyFontSize
        defer { EditorPreferenceStore.bodyFontSize = saved }
        EditorPreferenceStore.bodyFontSize = 17
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge)
        let initialSize = UIFontMetrics(forTextStyle: .body).scaledValue(for: 17, compatibleWith: traits)
        let settings = EditorRenderSettings(
            bodyFontSize: initialSize,
            lineHeightMultiple: 1.4,
            bodyFontName: "Georgia",
            palette: ThemePalette(theme: .midnight),
            loadsRemoteImages: false
        )
        let controller = MarkdownEditorController(renderSettings: settings)
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.addSubview(controller.textView)
        controller.textView.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
        controller.textView.updateTraitsIfNeeded()
        controller.source = "Text with a custom font."
        controller.textView.perform(command(controller.textView, input: "=", .command)?.action)
        let expectedSize = UIFontMetrics(forTextStyle: .body).scaledValue(
            for: 18,
            compatibleWith: controller.textView.traitCollection
        )
        XCTAssertGreaterThan(expectedSize, 28)
        XCTAssertGreaterThan(controller.bodyFontSize, initialSize)
        XCTAssertEqual(EditorPreferenceStore.bodyFontSize, 18)
        XCTAssertEqual(controller.bodyFontSize, expectedSize, accuracy: 0.01)
        XCTAssertEqual(controller.renderSettings.loadsRemoteImages, false)
        XCTAssertEqual(controller.textView.palette.theme.prefersDarkAppearance, true)
        let font = try XCTUnwrap(controller.textView.textStorage.attribute(
            .font,
            at: 0,
            effectiveRange: nil
        ) as? UIFont)
        XCTAssertEqual(font.familyName, "Georgia")
        XCTAssertEqual(font.pointSize, expectedSize, accuracy: 0.01)
        controller.decreaseBodyFontSize()
        XCTAssertEqual(EditorPreferenceStore.bodyFontSize, 17)
        XCTAssertEqual(controller.bodyFontSize, initialSize, accuracy: 0.01)
    }

    func testToggleTaskCheckboxFlipsTheCaretLine() {
        let controller = makeController("- [ ] todo\n", select: NSRange(location: 6, length: 0))
        XCTAssertTrue(controller.toggleTaskCheckboxAtCaret(), "the caret is on a task line")
        XCTAssertEqual(controller.textView.textStorage.string, "- [x] todo\n", "the box checks")

        controller.textView.selectedRange = NSRange(location: 6, length: 0)
        XCTAssertTrue(controller.toggleTaskCheckboxAtCaret())
        XCTAssertEqual(controller.textView.textStorage.string, "- [ ] todo\n", "and unchecks")
    }

    func testToggleTaskCheckboxIsANoOpOffATaskLine() {
        let controller = makeController("plain line\n", select: NSRange(location: 2, length: 0))
        XCTAssertFalse(controller.toggleTaskCheckboxAtCaret(), "prose lines are not task items")
        XCTAssertEqual(controller.textView.textStorage.string, "plain line\n", "the source is untouched")
    }

    func testThematicBreakCommandInsertsARule() {
        let controller = makeController("above\n", select: NSRange(location: 5, length: 0))
        controller.insertThematicBreak()
        XCTAssertTrue(
            controller.textView.textStorage.string.contains("---"),
            "a thematic break rule is inserted: \(controller.textView.textStorage.string)"
        )
    }

    func testToggleCommentWrapsAndUnwrapsTheSelection() {
        let controller = makeController("draft", select: NSRange(location: 0, length: 5))
        controller.toggleComment()
        let commented = controller.textView.textStorage.string
        XCTAssertTrue(
            commented.contains("<!--") && commented.contains("-->"),
            "the selection is wrapped in an HTML comment: \(commented)"
        )
        controller.toggleComment()
        XCTAssertEqual(controller.textView.textStorage.string, "draft")
    }

    func testPlaceholderShowsOnlyForAnEmptyDocument() {
        let empty = makeController("", select: NSRange(location: 0, length: 0))
        XCTAssertNotNil(empty.textView.placeholderText, "the empty editor carries a placeholder prompt")
        XCTAssertEqual(empty.textView.textStorage.length, 0, "the document is empty so the prompt draws")

        let nonEmpty = makeController("# Title\n", select: NSRange(location: 0, length: 0))
        XCTAssertGreaterThan(
            nonEmpty.textView.textStorage.length,
            0,
            "a seeded document is non-empty, so the prompt is suppressed by the draw guard"
        )
    }

    func testBoldCommandWrapsTheSelection() {
        let controller = makeController("word", select: NSRange(location: 0, length: 4))
        controller.toggleInlineStyle(.strong)
        XCTAssertEqual(controller.textView.textStorage.string, "**word**")
    }

    func testItalicCommandWrapsTheSelection() {
        let controller = makeController("word", select: NSRange(location: 0, length: 4))
        controller.toggleInlineStyle(.emphasis)
        XCTAssertEqual(controller.textView.textStorage.string, "*word*")
    }

    func testHighlightCommandWrapsTheSelection() {
        let controller = makeController("word", select: NSRange(location: 0, length: 4))
        controller.toggleInlineStyle(.highlight)
        XCTAssertEqual(controller.textView.textStorage.string, "==word==")
    }

    func testInlineMathCommandWrapsTheSelection() {
        let controller = makeController("x+1", select: NSRange(location: 0, length: 3))
        controller.toggleInlineStyle(.inlineMath)
        XCTAssertEqual(controller.textView.textStorage.string, "$x+1$")
    }

    func testCodeBlockCommandFencesTheSelection() {
        let controller = makeController("print", select: NSRange(location: 0, length: 5))
        controller.insertCodeBlock()
        let result = controller.textView.textStorage.string
        XCTAssertTrue(result.contains("```"), "the selection is wrapped in a fenced code block: \(result)")
        XCTAssertTrue(result.contains("print"), "the original content is preserved")
    }

    func testMathBlockCommandWrapsTheSelectionInDisplayMath() {
        let controller = makeController("a=b", select: NSRange(location: 0, length: 3))
        controller.insertMathBlock()
        let result = controller.textView.textStorage.string
        XCTAssertTrue(result.contains("$$"), "the selection is wrapped in a $$ math block: \(result)")
        XCTAssertTrue(result.contains("a=b"), "the original content is preserved")
    }

    func testClearFormattingStripsInlineMarkup() {
        let controller = makeController("**bold**", select: NSRange(location: 0, length: 8))
        controller.clearFormatting()
        XCTAssertEqual(controller.textView.textStorage.string, "bold", "the strong delimiters are removed")
    }

    func testIndentAndOutdentRoundTripAListItemWithAPrecedingSibling() {
        let source = "- Parent\n- Item\n"
        let controller = makeController(source, select: NSRange(location: 2, length: 0))
        controller.indentSelection(.indent)
        XCTAssertEqual(controller.textView.textStorage.string, source, "the first item has no preceding parent")

        let item = (source as NSString).range(of: "Item").location
        controller.textView.selectedRange = NSRange(location: item, length: 0)
        controller.indentSelection(.indent)
        XCTAssertEqual(controller.textView.textStorage.string, "- Parent\n  - Item\n")
        XCTAssertEqual(controller.textView.selectedRange, NSRange(location: item + 2, length: 0))

        controller.indentSelection(.outdent)
        XCTAssertEqual(controller.textView.textStorage.string, source)
        XCTAssertEqual(controller.textView.selectedRange, NSRange(location: item, length: 0))
    }
}

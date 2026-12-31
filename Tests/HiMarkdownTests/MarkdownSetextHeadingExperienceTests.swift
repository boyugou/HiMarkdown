import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownSetextHeadingExperienceTests: XCTestCase {
    func testReturnAndTypingAtTheEndOfTheTitleLeaveItsUnderlineInPlace() {
        for (title, underline, newline) in [("Archive heading", "===============", "\n"),
                                            ("Secondary heading", "-----------------", "\r\n")] {
            let markup = title + newline + underline
            let suffix = newline + newline + "Following paragraph."
            let source = markup + suffix
            let host = editor(source)
            let container = host.container
            let view = container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            view.setSelectedRange(NSRange(location: title.utf16.count, length: 0))

            view.insertNewline(nil)
            let prefix = markup + newline + newline
            XCTAssertEqual(view.string, prefix + suffix)
            XCTAssertEqual(view.selectedRange(), NSRange(location: prefix.utf16.count, length: 0))
            view.insertText("n", replacementRange: view.selectedRange())
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.string, prefix + "n" + suffix)
        }
    }

    func testBackspaceJoinsProseToTheTitleAndKeepsTheUnderlineOnItsOwnLine() {
        for newline in ["\n", "\r\n", "\r"] {
            let title = "Secondary heading"
            let source = title + newline + "---" + newline + newline + "Following paragraph."
            let host = editor(source)
            let container = host.container
            let view = container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            let next = (source as NSString).range(of: "Following paragraph.").location
            view.setSelectedRange(NSRange(location: next, length: 0))

            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            XCTAssertEqual(view.string, title + "Following paragraph." + newline + "---")
            XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count, length: 0))
            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            XCTAssertEqual(view.string, String(title.dropLast()) + "Following paragraph." + newline + "---")
        }
    }

    func testSplitThenRejoinRestoresTheOriginalHeadingAndUndoIsReversible() throws {
        for (first, rest, rule) in [("Pl", "an", "==="), ("花🌿", "园", "  ----  ")] {
            let title = first + rest
            let trailing = "\n\nUnrelated **text**."
            let source = title + "\n" + rule + trailing
            let host = editor(source)
            let view = host.container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime((host, coordinator)) {} }
            let undo = try XCTUnwrap(view.undoManager)
            // Deliver two distinct keyboard events without relying on run-loop timing.
            undo.groupsByEvent = false
            let initial = NSRange(location: first.utf16.count, length: 0)
            view.setSelectedRange(initial)
            undo.beginUndoGrouping()
            view.insertNewline(nil)
            undo.endUndoGrouping()
            let split = first + "\n" + rule + "\n\n" + rest + trailing
            let body = NSRange(location: (first + "\n" + rule + "\n\n").utf16.count, length: 0)
            XCTAssertEqual(view.string, split)
            XCTAssertEqual(view.selectedRange(), body)
            undo.beginUndoGrouping()
            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            undo.endUndoGrouping()
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), initial)
            undo.undo()
            XCTAssertEqual(view.string, split)
            XCTAssertEqual(view.selectedRange(), body)
            undo.undo()
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), initial)
            undo.redo()
            XCTAssertEqual(view.string, split)
            XCTAssertEqual(view.selectedRange(), body)
            undo.redo()
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), initial)
        }
    }

    func testReturnInsideSetextTitleKeepsTheLeadingTitleAndInlineStyle() {
        for newline in ["\n", "\r\n"] {
            let title = "**Alpha beta**"
            let following = newline + newline + "Following."
            let source = title + newline + "===" + following
            let host = editor(source)
            let view = host.container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            view.setSelectedRange(NSRange(location: "**Alpha".utf16.count, length: 0))
            view.insertNewline(nil)
            let expectedTitle = "**Alpha**" + newline + "===" + newline + newline
            XCTAssertEqual(view.string, expectedTitle + "**beta**" + following)
            XCTAssertEqual(view.selectedRange().location, (expectedTitle + "**").utf16.count)
            view.undoManager?.undo()
            XCTAssertEqual(view.string, source)
        }
    }

    func testRejoiningAtTheCaretAfterReturnReopensTheSameFormatting() {
        for (left, right) in [("**Pl", "an**"), ("_Al", "pha_"), ("[pi", "ano](https://example.org)")] {
            let source = left + right + "\n==="
            for forward in [false, true] {
                let host = editor(source)
                let view = host.container.textView
                let coordinator = MarkdownEditorCoordinator(text: .constant(source))
                view.delegate = coordinator
                defer { withExtendedLifetime((host, coordinator)) {} }
                let original = NSRange(location: left.utf16.count, length: 0)
                view.setSelectedRange(original)
                view.insertNewline(nil)
                XCTAssertNotEqual(view.string, source)
                if forward { view.setSelectedRange(original) }
                view.doCommand(
                    by: forward
                        ? #selector(NSResponder.deleteForward(_:))
                        : #selector(NSResponder.deleteBackward(_:))
                )
                XCTAssertEqual(view.string, source)
                XCTAssertEqual(view.selectedRange(), original)
            }
        }
    }

    func testSplittingOnEitherSideOfASoftBreakKeepsTheRuleWithTheTitle() {
        for newline in ["\n", "\r\n"] {
            let source = "One" + newline + "Two" + newline + "==="
            for place in [3, 3 + newline.utf16.count] {
                let host = editor(source)
                let view = host.container.textView
                let coordinator = MarkdownEditorCoordinator(text: .constant(source))
                view.delegate = coordinator
                defer { withExtendedLifetime((host, coordinator)) {} }
                view.setSelectedRange(NSRange(location: place, length: 0))
                view.insertNewline(nil)
                let prefix = "One" + newline + "===" + newline + newline
                XCTAssertEqual(view.string, prefix + "Two")
                XCTAssertEqual(view.selectedRange().location, prefix.utf16.count)
                view.undoManager?.undo()
                XCTAssertEqual(view.string, source)
            }
        }
    }

    func testReturnReplacingSetextTitleTextKeepsOnlyTheRuleForRemainingText() {
        let title = "Alpha beta"
        let tail = "\n\nFollowing."
        let source = title + "\n===" + tail
        for (range, expected) in [(NSRange(location: 5, length: 5), "Alpha\n===\n\n" + tail),
                                  (NSRange(location: 0, length: 10), tail)] {
            let host = editor(source)
            let view = host.container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            view.setSelectedRange(range)
            view.insertNewline(nil)
            XCTAssertEqual(view.string, expected)
        }
    }

    func testDirectReturnAfterTypingInATitleUsesTheCurrentParsedBoundary() {
        let source = "Setext title\n==="
        let host = editor(source)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.setSelectedRange(NSRange(location: "Setext title".utf16.count, length: 0))

        view.insertText("!", replacementRange: view.selectedRange())
        XCTAssertNotEqual(host.container.textVersion, host.container.lastRenderedTextVersion)
        view.insertText("\n", replacementRange: view.selectedRange())

        XCTAssertEqual(view.string, "Setext title!\n===\n\n")
        XCTAssertEqual(view.selectedRange(), NSRange(location: view.string.utf16.count, length: 0))
    }

    func testReturnKeepsAnAdjacentSetextTitleSeparateFromTheNewProse() {
        let title = "First title"
        let source = title + "\n===\nSecond title\n---"
        let host = editor(source)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.setSelectedRange(NSRange(location: title.utf16.count, length: 0))

        view.insertNewline(nil)
        view.insertText("Body", replacementRange: view.selectedRange())
        host.container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(view.string, title + "\n===\n\nBody\n\nSecond title\n---")
        XCTAssertEqual(host.container.lastRenderedDocument?.blocks.filter { $0.setextUnderlineRange != nil }.count, 2)
    }

    func testForwardDeleteFromTheTitleJoinsOnlyTheFirstLineOfProse() {
        let title = "Setext title"
        let source = title + "\n===\n\nFollowing paragraph.\nMore."
        let host = editor(source)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.setSelectedRange(NSRange(location: title.utf16.count, length: 0))

        view.doCommand(by: #selector(NSResponder.deleteForward(_:)))

        XCTAssertEqual(view.string, title + "Following paragraph.\n===\nMore.")
        XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count, length: 0))
    }

    func testBackspaceRemovesAnExtraVisibleBlankBeforeReachingTheHeading() {
        let title = "Setext title"
        let source = title + "\n===\n\n\nFollowing paragraph."
        let host = editor(source)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let next = (source as NSString).range(of: "Following paragraph.").location
        view.setSelectedRange(NSRange(location: next, length: 0))

        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        let withOneSeparator = title + "\n===\n\nFollowing paragraph."
        XCTAssertEqual(view.string, withOneSeparator)
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(view.string, title + "Following paragraph.\n===")
        XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count, length: 0))
    }

    func testForwardDeleteDoesNotPullAnAdjacentStructureIntoTheHeading() {
        for following in [
            "# Next", "- List", "> Quote", "Next\n---", "~~~\na\n~~~",
            "![Preview](local.png)", "[Wrapped\nlink](https://example.org)", "**Wrapped\ntext**"
        ] {
            let source = "Title\n===\n\n" + following
            let host = editor(source)
            let view = host.container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime((host, coordinator)) {} }
            view.setSelectedRange(NSRange(location: 5, length: 0))
            view.doCommand(by: #selector(NSResponder.deleteForward(_:)))
            XCTAssertEqual(view.string, source)
        }
    }

    func testReturnStillEditsLiteralUnderlinesInSourceModeAndCode() {
        let literal = "Literal title\n-----"
        for source in [literal, "```\n" + literal + "\n```"] {
            let host = editor(source)
            let view = host.container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            host.container.sourceCodeMode = source == literal
            let title = (source as NSString).range(of: "Literal title")
            view.setSelectedRange(NSRange(location: NSMaxRange(title), length: 0))

            view.insertNewline(nil)

            XCTAssertEqual(view.string, source.replacingOccurrences(of: "title\n", with: "title\n\n"))
        }
    }

    func testBothHeadingSyntaxesKeepTheSameDistanceToTheText() throws {
        for (underlined, marked) in [("Archive\n===", "# Archive"), ("Archive\n---", "## Archive")] {
            let distances = try [underlined, marked].map { title in
                let source = title + "\n\nAFTER"
                let view = editor(source).container.textView
                let manager = try XCTUnwrap(view.layoutManager)
                manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
                func baseline(of word: String) -> CGFloat {
                    let glyph = manager.glyphIndexForCharacter(at: (source as NSString).range(of: word).location)
                    return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                        + manager.location(forGlyphAt: glyph).y
                }
                return baseline(of: "AFTER") - baseline(of: "Archive")
            }
            XCTAssertEqual(distances[0], distances[1], accuracy: 0.5, underlined)
        }
    }

    private func editor(_ source: String, theme: EditorTheme = .daylight) -> MarkdownTextViewFocusedEditor {
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: theme)
        )
        host.window.layoutIfNeeded()
        host.container.updateText(source)
        host.container.forceVisibleTextLayout()
        return host
    }
}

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

    func testBackspaceFromFollowingProseCannotSpliceItIntoTheUnderline() {
        for newline in ["\n", "\r\n"] {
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
            XCTAssertEqual(view.string, source)
            XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count, length: 0))
            guard view.string == source else { continue }
            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            XCTAssertEqual(view.string, source.replacingOccurrences(of: title, with: String(title.dropLast())))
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

    func testForwardDeleteFromTheTitleSkipsToFollowingProse() {
        let title = "Setext title"
        let source = title + "\n===\n\nFollowing paragraph."
        let host = editor(source)
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.setSelectedRange(NSRange(location: title.utf16.count, length: 0))

        view.doCommand(by: #selector(NSResponder.deleteForward(_:)))

        XCTAssertEqual(view.string, source)
        let next = (source as NSString).range(of: "Following paragraph.").location
        XCTAssertEqual(view.selectedRange(), NSRange(location: next, length: 0))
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
        XCTAssertEqual(view.string, withOneSeparator)
        XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count, length: 0))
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

    func testHeadingDividersClearTheFollowingTextForBothHeadingSyntaxes() throws {
        let titles = ["Archive heading\n===============", "Secondary heading\n-----------------", "## ATX control"]
        for theme in [EditorTheme.daylight, .midnight] {
            for (index, title) in titles.enumerated() {
                let body = "AFTER-MARKER."
                let source = title + "\n\n" + body
                let host = editor(source, theme: theme)
                let view = host.container.textView
                let manager = try XCTUnwrap(view.layoutManager)
                manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
                let divider = try XCTUnwrap(view.headingDividerRects(in: view.bounds).first)
                let bodyLocation = (source as NSString).range(of: body).location
                let bodyGlyph = manager.glyphIndexForCharacter(at: bodyLocation)
                let bodyLine = manager.lineFragmentRect(forGlyphAt: bodyGlyph, effectiveRange: nil)
                let baseline = view.textContainerOrigin.y + bodyLine.minY + manager.location(forGlyphAt: bodyGlyph).y
                let font = try XCTUnwrap(view.textStorage?.attribute(
                    .font,
                    at: bodyLocation,
                    effectiveRange: nil
                ) as? NSFont)
                XCTAssertLessThan(divider.maxY + 2, baseline - font.capHeight, title)
                let stripe = divider.insetBy(dx: 0, dy: -0.5)
                XCTAssertEqual(view.headingDividerRects(in: stripe), [divider], title)
                let renderRect = NSRect(x: 0, y: 0, width: view.bounds.width, height: baseline + 20)
                try captureAffordance(
                    view,
                    rect: renderRect,
                    name: "setext-divider-\(theme.name.lowercased())-\(index)"
                )
            }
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

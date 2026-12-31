import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownHeadingTypingExperienceTests: XCTestCase {
    private func drawCapture(_ view: MarkdownTextView, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["HIMARKDOWN_CAPTURE_HEADING_TYPING"] else { return }
        let rect = NSRect(x: 0, y: 0, width: view.bounds.width, height: min(view.bounds.height, 180))
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
    }

    private func lineMinY(_ view: MarkdownTextView, character: Int) throws -> CGFloat {
        let layout = try XCTUnwrap(view.layoutManager)
        layout.ensureLayout(for: try XCTUnwrap(view.textContainer))
        return layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: character), effectiveRange: nil)
            .minY
            + view.textContainerOrigin.y
    }

    func testTypingHeadingMarkersFromAnEmptyDocumentKeepsTheNativeCaretVisible() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.window.layoutIfNeeded()
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }

        var typed = ""
        for key in ["#", "#", " ", "T", "i", "t", "l", "e"] {
            typed += key
            view.insertText(key, replacementRange: NSRange(location: NSNotFound, length: 0))
            if key == " " {
                host.container.applyMarkdownRendering(preservingSelection: true)
                let marker = try XCTUnwrap(view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
                XCTAssertGreaterThan(marker.pointSize, 20, "The line has its final height before the title")
            }
            if key == "T" {
                let storage = try XCTUnwrap(view.textStorage)
                let title = try XCTUnwrap(storage.attribute(
                    .font,
                    at: typed.utf16.count - 1,
                    effectiveRange: nil
                ) as? NSFont)
                XCTAssertGreaterThan(
                    title.pointSize,
                    20,
                    "Leading title text should immediately take its heading style"
                )
            }
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.string, typed)
            XCTAssertEqual(view.selectedRange(), NSRange(location: typed.utf16.count, length: 0))
            let caret = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            XCTAssertGreaterThan(caret.height, 8, typed)
        }
    }

    func testReturnFromTheFirstHeadingUsesTheBodyCaretBeforeTyping() throws {
        try assertBodyCaretAfterHeading(followingText: "", firstInput: "b", theme: .daylight)
    }

    func testReturnFromAHeadingWithBodyTextBelowKeepsTheNewWritingLine() throws {
        try assertBodyCaretAfterHeading(
            followingText: "\r\n\r\nFollowing paragraph.",
            firstInput: "中",
            theme: .midnight
        )
    }

    private func assertBodyCaretAfterHeading(followingText: String, firstInput: String, theme: EditorTheme) throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17, lineHeightMultiple: 1.18, palette: ThemePalette(theme: theme)
        )
        host.window.layoutIfNeeded()
        container.updateText(followingText)
        let coordinator = MarkdownEditorCoordinator(text: .constant(followingText))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        view.setSelectedRange(NSRange(location: 0, length: 0))

        for key in ["#", " ", "t"] {
            view.insertText(key, replacementRange: NSRange(location: NSNotFound, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
        }
        let headingY = try lineMinY(view, character: 2)
        let newline = followingText.isEmpty ? "\n" : "\r\n"
        let prefix = "# t" + newline + newline
        func caret() -> NSRect {
            let screen = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            return view.convert(host.window.convertFromScreen(screen), from: nil)
        }

        view.insertNewline(nil)
        XCTAssertEqual(view.string, prefix + followingText)
        XCTAssertEqual(view.selectedRange(), NSRange(location: prefix.utf16.count, length: 0))
        let empty = caret()
        XCTAssertGreaterThan(empty.minY, headingY)
        XCTAssertGreaterThan(empty.height, 10)
        try drawCapture(view, name: "heading-body-empty-\(theme.name.lowercased())")

        view.insertText(firstInput, replacementRange: NSRange(location: NSNotFound, length: 0))
        let immediate = caret()
        container.applyMarkdownRendering(preservingSelection: true)
        let styled = caret()
        XCTAssertEqual(view.string, prefix + firstInput + followingText)
        XCTAssertEqual(try lineMinY(view, character: 2), headingY, accuracy: 0.5)
        for (phase, rect) in [("native input", immediate), ("styled render", styled)] {
            XCTAssertEqual(rect.minY, empty.minY, accuracy: 1, phase)
            XCTAssertEqual(rect.height, empty.height, accuracy: 1, phase)
        }
        XCTAssertEqual(empty.minY, try lineMinY(view, character: prefix.utf16.count), accuracy: 1)
        try drawCapture(view, name: "heading-body-typed-\(theme.name.lowercased())")
    }

    func testAnUnfinishedHeadingIsStillReadableAfterTheCaretLeaves() throws {
        let fixtures: [(EditorTheme, String, String)] = [
            (.daylight, "#", "\n"),
            (.daylight, "> # ", "\n"),
            (.midnight, "- ## ", "\r\n"),
            (.daylight, "> 1. ### ", "\n"),
            (.midnight, "##  ", "\r\n"),
            (.daylight, "# ###", "\n"),
            (.daylight, "> > #  ", "\n"),
            (.midnight, "> ## ###", "\r\n"),
            (.daylight, "- #  ", "\n"),
        ]
        for (theme, marker, newline) in fixtures {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.renderSettings = EditorRenderSettings(
                bodyFontSize: 17, lineHeightMultiple: 1.18, palette: ThemePalette(theme: theme)
            )
            host.window.layoutIfNeeded()
            let source = marker + newline + newline + "Following paragraph."
            host.container.updateText(source)
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }

            view.setSelectedRange(NSRange(location: marker.utf16.count, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
            let storage = try XCTUnwrap(view.textStorage)
            let hash = (marker as NSString).range(of: "#").location
            let originalFont = try XCTUnwrap(storage.attribute(.font, at: hash, effectiveRange: nil) as? NSFont)
            XCTAssertGreaterThan(originalFont.pointSize, 10, marker)
            let following = (source as NSString).range(of: "Following paragraph.").location
            let paragraph = NSRange(location: following, length: 0)
            let originalParagraphY = try lineMinY(view, character: following)
            let container = [">": "quoted-", "-": "item-"][marker.prefix(1)] ?? ""
            let label = container + "heading-draft-"
            if !marker.contains("###") { try drawCapture(view, name: label + "active-" + theme.name.lowercased()) }

            view.setSelectedRange(paragraph)
            host.container.applyMarkdownRendering(preservingSelection: true)

            XCTAssertEqual(view.string, source)
            let font = try XCTUnwrap(storage.attribute(.font, at: hash, effectiveRange: nil) as? NSFont)
            let color = try XCTUnwrap(storage.attribute(.foregroundColor, at: hash, effectiveRange: nil) as? NSColor)
            XCTAssertEqual(font.pointSize, originalFont.pointSize, accuracy: 0.01, marker)
            XCTAssertGreaterThan(color.alphaComponent, 0.5, marker)
            XCTAssertEqual(try lineMinY(view, character: following), originalParagraphY, accuracy: 1, marker)
            if !marker.contains("###") {
                try drawCapture(view, name: label + theme.name.lowercased())
            }

            view.setSelectedRange(NSRange(location: marker.utf16.count, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertGreaterThan(
                view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil).height,
                8,
                marker
            )
        }
    }

    func testClearingTheLastHeadingContentShowsAReadableDraftBeforeTheNextFrame() throws {
        let fixtures = [
            (source: "# T", caret: 3, expected: "# "),
            (source: "> > # T", caret: 7, expected: "> > # "),
            (source: "- # T", caret: 5, expected: "- # "),
            (source: "> 1. # T", caret: 8, expected: "> 1. # "),
            (source: "# ()", caret: 3, expected: "# "),
        ]
        for fixture in fixtures {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.window.layoutIfNeeded()
            host.container.updateText(fixture.source)
            let coordinator = MarkdownEditorCoordinator(text: .constant(fixture.source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            view.setSelectedRange(NSRange(location: fixture.caret, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
            let storage = try XCTUnwrap(view.textStorage)

            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))

            XCTAssertEqual(view.string, fixture.expected)
            XCTAssertEqual(view.selectedRange(), NSRange(location: fixture.expected.utf16.count, length: 0))
            let hash = (fixture.source as NSString).range(of: "#").location
            let draft = try XCTUnwrap(host.container.headingDraft(at: view.selectedRange().location), fixture.source)
            let font = try XCTUnwrap(storage.attribute(.font, at: hash, effectiveRange: nil) as? NSFont)
            XCTAssertEqual(draft.level, 1)
            XCTAssertEqual(draft.font, font)
            XCTAssertGreaterThan(view.placeholderDrawingColor.alphaComponent, 0.5, fixture.source)
            XCTAssertGreaterThan(font.pointSize, 10, fixture.source)
            view.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: hash, length: 1))
            XCTAssertGreaterThan(
                view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil).height,
                8,
                fixture.source
            )
        }
    }

    func testCommittingAHeadingPlacesTheCaretAtTheStartOfItsFutureText() throws {
        for prefix in [
            "# ", "## ", "### ", "#### ", "##### ", "###### ", "  ## ", "> ## ", "- # ", "> 1. ### ",
            "> Before\n> # "
        ] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(""))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            let here = NSRange(location: NSNotFound, length: 0)
            let existing = prefix.lastIndex(of: "\n").map { String(prefix[...$0]) } ?? ""
            if !existing.isEmpty {
                container.updateText(existing)
                view.setSelectedRange(NSRange(location: existing.utf16.count, length: 0))
            }
            for character in prefix.dropFirst(existing.count) {
                view.insertText(String(character), replacementRange: here)
            }
            XCTAssertEqual(view.string, prefix)
            let index = prefix.utf16.count
            let draft = try XCTUnwrap(container.headingDraft(at: index), prefix)
            XCTAssertEqual(draft.level, prefix.filter { $0 == "#" }.count)
            func rect(_ location: Int) -> NSRect {
                let range = NSRange(location: location, length: 0)
                return view.firstRect(forCharacterRange: range, actualRange: nil)
            }
            let start = rect(index)
            XCTAssertGreaterThan(start.height, 10)
            for syllable in ["h", "hui", "hui'yi"] {
                view.setMarkedText(
                    syllable, selectedRange: NSRange(location: syllable.utf16.count, length: 0), replacementRange: here
                )
                XCTAssertTrue(view.hasMarkedText(), prefix)
                XCTAssertEqual(rect(index).minX, start.minX, accuracy: 1, prefix)
                XCTAssertEqual(rect(index).maxY, start.maxY, accuracy: 1, prefix)
                let font = try XCTUnwrap(view.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
                XCTAssertEqual(font.pointSize, draft.font.pointSize, accuracy: 0.1, prefix)
            }
            view.insertText("会议", replacementRange: here)
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.string, prefix + "会议")
            XCTAssertEqual(rect(index).minX, start.minX, accuracy: 1, prefix)
            XCTAssertEqual(rect(index).maxY, start.maxY, accuracy: 1, prefix)
            XCTAssertGreaterThan(rect(index + 2).minX, start.minX, prefix)
            XCTAssertNil(container.headingDraft(at: index))
        }
    }

    func testAHashWithoutASpaceAndClosingMarkersAreStillReadable() throws {
        for source in ["#", "######", "# ### ", "Not a heading # ", "\u{60}\u{60}\u{60}\n## "] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            container.updateText(source)
            let caret = source.utf16.count
            container.textView.setSelectedRange(NSRange(location: caret, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertNil(container.headingDraft(at: caret))
            let index = (source as NSString).range(of: "#", options: .backwards).location
            let ink = try XCTUnwrap(container.sourceTextStorage.attribute(
                .foregroundColor,
                at: index,
                effectiveRange: nil
            ) as? NSColor)
            XCTAssertGreaterThan(ink.alphaComponent, 0.5, source)
        }
    }
}

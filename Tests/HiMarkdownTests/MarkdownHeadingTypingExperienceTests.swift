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
        return layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: character), effectiveRange: nil).minY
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
            if key == "T" {
                let storage = try XCTUnwrap(view.textStorage)
                let title = try XCTUnwrap(storage.attribute(.font, at: typed.utf16.count - 1, effectiveRange: nil) as? NSFont)
                XCTAssertGreaterThan(title.pointSize, 20, "Leading title text should immediately take its heading style")
            }
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.string, typed)
            XCTAssertEqual(view.selectedRange(), NSRange(location: typed.utf16.count, length: 0))
            let caret = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            XCTAssertGreaterThan(caret.height, 8, typed)
        }
    }

    func testAnUnfinishedHeadingIsStillReadableAfterTheCaretLeaves() throws {
        let fixtures: [(EditorTheme, String, String)] = [
            (.daylight, "#", "\n"),
            (.midnight, "##  ", "\r\n"),
            (.daylight, "# ###", "\n"),
            (.daylight, "> > #  ", "\n"),
            (.midnight, "> ## ###", "\r\n"),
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
            let label = marker.hasPrefix(">") ? "quoted-heading-draft-" : "heading-draft-"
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
            XCTAssertGreaterThan(view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil).height, 8, marker)
        }
    }

    func testClearingTheLastHeadingContentRevealsTheMarkersBeforeTheNextFrame() throws {
        let fixtures = [
            (source: "# T", caret: 3, expected: "# "),
            (source: "> > # T", caret: 7, expected: "> > # "),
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
            let color = try XCTUnwrap(storage.attribute(.foregroundColor, at: hash, effectiveRange: nil) as? NSColor)
            let font = try XCTUnwrap(storage.attribute(.font, at: hash, effectiveRange: nil) as? NSFont)
            XCTAssertGreaterThan(color.alphaComponent, 0.2, fixture.source)
            XCTAssertGreaterThan(font.pointSize, 10, fixture.source)
            view.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: hash, length: 1))
            XCTAssertGreaterThan(view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil).height, 8, fixture.source)
        }
    }
}

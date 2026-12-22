import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownImagePasteTests: XCTestCase {
    func testPastingABlockImageKeepsTheNativeCaretTextHeight() throws {
        try assertBlockImageCaret(prefix: "Note\n\n")
        try assertBlockImageCaret(prefix: "Note\n\n   ")
    }

    private func assertBlockImageCaret(prefix: String) throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        editor.window.layoutIfNeeded()
        let layout = try XCTUnwrap(view.layoutManager)
        layout.delegate = container.spellCheckLayoutDelegate
        container.updateText(prefix)
        let textContainer = try XCTUnwrap(view.textContainer)
        let insertion = NSRange(location: view.string.utf16.count, length: 0)
        view.setSelectedRange(insertion)
        layout.ensureLayout(for: textContainer)
        let prose = view.firstRect(forCharacterRange: insertion, actualRange: nil)
        XCTAssertGreaterThan(prose.height, 10)

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 240, height: 144))
        pasteboard.setData(png, forType: .png)
        XCTAssertTrue(view.pasteMarkdown(from: pasteboard))
        container.applyMarkdownRendering(preservingSelection: true)
        layout.ensureLayout(for: textContainer)

        let source = prefix + "![image](data:image/png;base64,\(png.base64EncodedString()))"
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))
        let caret = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        let carrier = insertion.location + 2
        let image = try XCTUnwrap(view.textStorage?.attribute(
            .hiMarkdownImagePreview,
            at: carrier,
            effectiveRange: nil
        ) as? MarkdownImagePreview)
        let glyph = layout.glyphIndexForCharacter(at: carrier)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        XCTAssertGreaterThan(fragment.height, 100)
        XCTAssertGreaterThan(caret.height, 10)
        XCTAssertLessThanOrEqual(caret.height, prose.height * 1.5)
        let imageRightEdge = NSRect(
            x: view.textContainerOrigin.x + fragment.minX + layout.location(forGlyphAt: glyph).x + image.bounds.width,
            y: 0,
            width: 0,
            height: 0
        )
        let screenEdge = editor.window.convertToScreen(view.convert(imageRightEdge, to: nil))
        XCTAssertEqual(caret.minX, screenEdge.minX, accuracy: 3)

        view.insertNewline(nil)
        view.insertText("Next", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, source + "\n\nNext")
    }

    func testPastedImageDrawsUprightAndUsesItsPaintedBoundsForClicks() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        editor.window.layoutIfNeeded()
        let layout = try XCTUnwrap(view.layoutManager)
        layout.delegate = editor.container.spellCheckLayoutDelegate
        let size = NSSize(width: 100, height: 80)
        let source = NSImage(size: size, flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            NSColor.red.setFill()
            NSRect(x: 0, y: rect.midY, width: rect.width, height: rect.height / 2).fill()
            return true
        }
        let sourceBitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(source.tiffRepresentation)))
        let png = try XCTUnwrap(sourceBitmap.representation(using: .png, properties: [:]))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setData(png, forType: .png)
        XCTAssertTrue(view.pasteMarkdown(from: pasteboard))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        layout.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let carrier = try XCTUnwrap(view.textStorage?.attribute(
            .hiMarkdownImagePreview,
            at: 2,
            effectiveRange: nil
        ) as? MarkdownImagePreview)
        let glyph = layout.glyphIndexForCharacter(at: 2)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let crop = NSRect(
            x: view.textContainerOrigin.x + fragment.minX + layout.location(forGlyphAt: glyph).x,
            y: view.textContainerOrigin.y + fragment.midY - carrier.bounds.height / 2,
            width: carrier.bounds.width,
            height: carrier.bounds.height
        ).integral
        let rendered = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: crop))
        view.cacheDisplay(in: crop, to: rendered)
        let sampleX = rendered.pixelsWide / 2
        let top = try XCTUnwrap(rendered.colorAt(x: sampleX, y: rendered.pixelsHigh / 4)?.usingColorSpace(.sRGB))
        let bottom = try XCTUnwrap(rendered.colorAt(x: sampleX, y: rendered.pixelsHigh * 3 / 4)?.usingColorSpace(.sRGB))
        // Upside down, both differences would be negative. The exact value
        // depends on the color profile of the display.
        XCTAssertGreaterThan(top.redComponent - top.blueComponent, 0.5)
        XCTAssertGreaterThan(bottom.blueComponent - bottom.redComponent, 0.5)
        XCTAssertTrue(view.imagePreview(at: NSPoint(x: crop.maxX - 3, y: crop.minY + 3)) === carrier)
        XCTAssertTrue(view.imagePreview(at: NSPoint(x: crop.midX, y: crop.maxY - 3)) === carrier)
        XCTAssertNil(view.imagePreview(at: NSPoint(x: crop.maxX + 3, y: crop.midY)))
    }

    func testImageOnlyClipboardPastesIntoUntitledDocument() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Before  after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        pasteboard.setData(png, forType: .png)

        XCTAssertTrue(MarkdownTextView.pasteboardCanPasteImage(pasteboard))
        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(
            container.textView.string,
            "Before ![image](data:image/png;base64,\(png.base64EncodedString())) after"
        )

        let reopened = MarkdownTextViewContainer()
        reopened.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        reopened.updateText(container.textView.string)
        let preview = try XCTUnwrap(reopened.textView.textStorage?.attribute(
            .hiMarkdownImagePreview, at: 9, effectiveRange: nil
        ) as? MarkdownImagePreview)
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 1.5, accuracy: 0.01)
    }

    func testCopiedImageFilePastesIntoUntitledDocument() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("camera.png")
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        try png.write(to: file)
        let editor = makeMarkdownTextViewFocusedEditor()

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(pasteboard.writeObjects([file as NSURL]))

        XCTAssertTrue(MarkdownTextView.pasteboardCanPasteImage(pasteboard))
        XCTAssertTrue(editor.container.textView.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(editor.container.textView.string, "![image](data:image/png;base64,\(png.base64EncodedString()))")
    }

    func testPastingImageKeepsImageWhenSiblingFolderCannotBeWritten() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blockedParent = directory.appendingPathComponent("BlockedParent")
        try Data("not a directory".utf8).write(to: blockedParent)
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.documentURL = blockedParent.appendingPathComponent("note.md")
        container.updateText("Before selected text after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 13))

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        pasteboard.setData(png, forType: .png)

        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
        let markup = "![selected text](data:image/png;base64,\(png.base64EncodedString()))"
        XCTAssertEqual(container.textView.string, "Before \(markup) after")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 7 + markup.utf16.count, length: 0))
    }

    func testJPEGClipboardPasteCreatesAnImageFileUsingItsActualType() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.documentURL = directory.appendingPathComponent("note.md")

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
        let jpeg = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [:]))
        pasteboard.setData(jpeg, forType: NSPasteboard.PasteboardType("public.jpeg"))

        XCTAssertTrue(MarkdownTextView.pasteboardCarriesImageData(pasteboard))
        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
        let assets = directory.appendingPathComponent("assets")
        let images = try FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil)
        let image = try XCTUnwrap(images.first)
        XCTAssertEqual(try Data(contentsOf: image), jpeg)
        XCTAssertTrue(["jpeg", "jpg"].contains(image.pathExtension))
        XCTAssertTrue(container.textView.string.hasSuffix("(assets/\(image.lastPathComponent))"))
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownImagePasteTests: XCTestCase {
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
        XCTAssertEqual(container.textView.string, "Before ![image](data:image/png;base64,\(png.base64EncodedString())) after")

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

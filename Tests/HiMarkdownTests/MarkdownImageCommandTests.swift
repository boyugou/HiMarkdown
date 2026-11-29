import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageCommandTests: XCTestCase {
    @MainActor
    func testImageCommandUsesClipboardImageFileForSelectedAltText() throws {
        let directory = try makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageDirectory = directory.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
        let imageURL = imageDirectory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 24, height: 16)).write(to: imageURL)

        let editor = makeFocusedEditor()
        let container = editor.container

        container.documentURL = directory.appendingPathComponent("note.md")
        container.updateText("Before architecture diagram after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 20))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([imageURL as NSURL])
        NotificationCenter.default.post(name: .applyHiMarkdownImage, object: nil)

        XCTAssertEqual(container.textView.string, "Before ![architecture diagram](images/diagram.png) after")
    }

    @MainActor
    func testImageCommandFallsBackToEmptyDestinationWhenClipboardIsNotImage() {
        let editor = makeFocusedEditor()
        let container = editor.container

        container.updateText("Before diagram after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 7))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("not an image", forType: .string)
        NotificationCenter.default.post(name: .applyHiMarkdownImage, object: nil)

        XCTAssertEqual(container.textView.string, "Before ![diagram]() after")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makePNGImage(size: NSSize) throws -> Data {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()

        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    @MainActor
    private func makeFocusedEditor() -> FocusedEditor {
        let container = MarkdownTextViewContainer()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = container
        window.makeFirstResponder(container.textView)
        return FocusedEditor(container: container, window: window)
    }
}

private struct FocusedEditor {
    let container: MarkdownTextViewContainer
    let window: NSWindow
}

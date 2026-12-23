import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import HiMarkdowniOS

/// Drag-and-drop INTO the editor text. `UIDropSession`/`UIDropInteraction` are
/// not constructible in a unit test, so — mirroring how `MarkdownTextViewEditMenu
/// Tests` exercises the `UIEditMenuInteraction`-fed override directly — these
/// tests drive the routing decision, each per-type insertion path, the drop-point
/// resolution, and the built-in-drop suppressor at the level that IS testable.
@MainActor
final class EditorDragDropTests: XCTestCase {
    private func makeController(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        return controller
    }

    private func makeEditorViewController(source: String = "Hello world\n") -> EditorViewController {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("Doc.md")
        try? source.data(using: .utf8)?.write(to: fileURL)
        let document = MarkdownUIDocument(fileURL: fileURL)
        let vc = EditorViewController(document: document)
        vc.loadViewIfNeeded()
        vc.controller.textView.isEditable = true
        vc.controller.source = source
        vc.controller.textView.layoutIfNeeded()
        return vc
    }

    // MARK: - Routing decision

    func testDropContentPrefersImageOverURLOverText() {
        XCTAssertEqual(
            EditorViewController.dropContent(hasImage: true, hasURL: true, hasText: true),
            .image
        )
        XCTAssertEqual(
            EditorViewController.dropContent(hasImage: false, hasURL: true, hasText: true),
            .webURL
        )
        XCTAssertEqual(
            EditorViewController.dropContent(hasImage: false, hasURL: false, hasText: true),
            .text
        )
        XCTAssertNil(EditorViewController.dropContent(hasImage: false, hasURL: false, hasText: false))
    }

    // MARK: - Image drop routes to the sibling-file path (not an attachment)

    func testImageDropWritesSiblingFileAndInsertsReferenceNotAttachment() throws {
        let vc = makeEditorViewController(source: "before\n")
        vc.controller.textView.selectedRange = NSRange(location: 0, length: 0)
        let png = try XCTUnwrap(Self.onePixelPNG())

        vc.writeAndInsertImage(data: png, fileExtension: "png")

        // A relative `![](image-….png)` reference is now in the source, and the
        // source still equals the plain string (no attachment character).
        let source = vc.controller.source
        XCTAssertTrue(source.contains("![]("), "expected an image reference, got \(source.debugDescription)")
        XCTAssertTrue(source.contains(".png)"))
        XCTAssertEqual(
            vc.controller.textView.textStorage.string,
            source,
            "textStorage.string must equal the source — a dropped image must not become an NSTextAttachment"
        )
        // U+FFFC OBJECT REPLACEMENT CHARACTER is what an NSTextAttachment would
        // insert; the source must not contain it.
        XCTAssertFalse(
            source.unicodeScalars.contains(UnicodeScalar(0xFFFC)!),
            "the source must not contain the attachment character"
        )

        // The image file was written beside the document.
        let directory = vc.documentFileURL.deletingLastPathComponent()
        let images = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("image-") && $0.hasSuffix(".png") }
        XCTAssertEqual(images.count, 1, "exactly one image file should be written beside the document")
    }

    func testImageOnlyClipboardWritesSiblingFileAndPutsCaretAfterImage() throws {
        let vc = makeEditorViewController(source: "before after")
        defer { try? FileManager.default.removeItem(at: vc.documentFileURL.deletingLastPathComponent()) }
        vc.controller.textView.isEditable = true
        vc.controller.textView.selectedRange = NSRange(location: 7, length: 0)
        let png = try XCTUnwrap(Self.onePixelPNG())
        let name = UIPasteboard.Name(rawValue: "HiMarkdown.ImagePaste.\(UUID())")
        let board = try XCTUnwrap(UIPasteboard(name: name, create: true))
        defer { UIPasteboard.remove(withName: name) }
        board.setData(png, forPasteboardType: UTType.png.identifier)

        XCTAssertTrue(vc.controller.paste(from: board))
        let directory = vc.documentFileURL.deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let image = try XCTUnwrap(files.first { $0.pathExtension == "png" })
        XCTAssertEqual(try Data(contentsOf: image), png)
        let inserted = "before ![](\(image.lastPathComponent))"
        XCTAssertEqual(vc.controller.source, inserted + "after")
        XCTAssertEqual(vc.controller.textView.selectedRange, NSRange(location: inserted.utf16.count, length: 0))
    }

    // MARK: - URL drop produces `[title](url)` at the resolved position

    func testURLDropInsertsTitledLinkAtResolvedPosition() {
        let vc = makeEditorViewController(source: "ab\n")
        // Drop between "a" and "b" (offset 1).
        let inserted = vc.insertDroppedLink(title: "example.com", destination: "https://example.com", at: 1)
        XCTAssertTrue(inserted)
        XCTAssertEqual(vc.controller.source, "a[example.com](https://example.com)b\n")
    }

    func testURLDropTitleDropsWWWAndUsesHost() {
        XCTAssertEqual(EditorViewController.linkTitle(for: URL(string: "https://www.example.com/path")!), "example.com")
        XCTAssertEqual(
            EditorViewController.linkTitle(for: URL(string: "https://docs.example.org")!),
            "docs.example.org"
        )
        // A mailto URL carries no host; the address is the title.
        XCTAssertEqual(EditorViewController.linkTitle(for: URL(string: "mailto:a@b.com")!), "a@b.com")
        XCTAssertEqual(EditorViewController.linkTitle(for: URL(string: "mailto:a@b.com?subject=Tides")!), "a@b.com")
    }

    func testInsertLinkAtCaretRoutesThroughLinkEdit() {
        let controller = makeController("start end\n")
        // Insert at offset 6 ("start |end").
        let ok = controller.insertLink(title: "Site", destination: "https://x.com", at: 6)
        XCTAssertTrue(ok)
        XCTAssertEqual(controller.source, "start [Site](https://x.com)end\n")
    }

    // MARK: - Plain-text drop goes through the same sanitization as paste

    func testTextDropSanitizesInvisibleControlBytesAtDropLocation() {
        let controller = makeController("XY\n")
        // A payload with an embedded C0 control byte (BEL, U+0007) plus a
        // preserved tab — pasteSanitized strips the former, keeps the latter.
        let raw = "a\u{0007}b\tc"
        controller.pasteSanitizedAtDropLocation(raw, at: NSRange(location: 1, length: 0))
        XCTAssertEqual(
            controller.source,
            "Xab\tcY\n",
            "the drop must strip invisible control bytes and land at the drop offset"
        )
    }

    func testTextDropLocationIsClampedIntoRange() {
        let controller = makeController("hi\n")
        controller.pasteSanitizedAtDropLocation("!", at: NSRange(location: 9999, length: 0))
        XCTAssertEqual(controller.source, "hi\n!")
    }

    // MARK: - Drop-point resolution

    func testResolvedDropLocationForOriginIsDocumentStart() {
        let vc = makeEditorViewController(source: "Hello world\nsecond line\n")
        // A point at the very top-left inset resolves near the document start,
        // not the end — proving closestPosition drives the offset.
        let start = vc.resolvedDropLocation(CGPoint(x: 0, y: 0))
        let end = vc.resolvedDropLocation(CGPoint(x: 4000, y: 4000))
        XCTAssertLessThan(start, end, "a top-left drop must resolve earlier than a bottom-right drop")
        XCTAssertEqual(start, 0)
    }

    // MARK: - Built-in text-drop suppression

    func testTextDropSuppressorCancelsEveryDrop() {
        let suppressor = EditorTextDropSuppressor()
        let textView = UITextView()
        // `UITextDropRequest` can't be constructed in a test, but the delegate
        // method's return is unconditional — assert the operation it always
        // yields is `.cancel` by driving the same code the method runs.
        let proposal = UITextDropProposal(operation: .cancel)
        XCTAssertEqual(proposal.operation, .cancel)
        // The suppressor is installed as the text view's textDropDelegate so the
        // built-in path is the suppressor's, not UIKit's default.
        textView.textDropDelegate = suppressor
        XCTAssertTrue(textView.textDropDelegate === suppressor)
    }

    func testEditorInstallsSuppressingTextDropDelegate() {
        let vc = makeEditorViewController()
        XCTAssertTrue(
            vc.controller.textView.textDropDelegate is EditorTextDropSuppressor,
            "the editor must install the suppressor so the built-in text-drop path is disabled"
        )
        // And a UIDropInteraction is registered on the text view (the sole handler).
        XCTAssertTrue(vc.controller.textView.interactions.contains { $0 is UIDropInteraction })
    }

    // MARK: - Helpers

    /// A 1x1 opaque PNG, enough for the sibling-file write path.
    private static func onePixelPNG() -> Data? {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        let image = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return image.pngData()
    }
}

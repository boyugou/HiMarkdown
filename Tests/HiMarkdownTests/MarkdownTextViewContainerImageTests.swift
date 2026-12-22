import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewContainerImageTests: XCTestCase {
    @MainActor
    func testInsertImageReferenceUsesRelativePathAtRequestedLocation() {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText("Before after")

        XCTAssertTrue(container.insertImageReference(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/diagram.png"),
            at: 7
        ))

        XCTAssertEqual(container.textView.string, "Before ![diagram](images/diagram.png)after")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 37, length: 0))
    }

    @MainActor
    func testInsertSelectedImageFileReferenceUsesSelectionAsAltText() {
        let container = MarkdownTextViewContainer(
            selectImageURL: { URL(fileURLWithPath: "/Users/example/Notes/images/chart one.png") }
        )
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText("Before Revenue chart after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 13))

        XCTAssertTrue(container.insertSelectedImageFileReference())

        XCTAssertEqual(container.textView.string, "Before ![Revenue chart](images/chart%20one.png) after")
    }

    @MainActor
    func testInsertSelectedImageFileReferenceDoesNotOpenPanelForMultipleSelections() {
        var didOpenPanel = false
        let container = MarkdownTextViewContainer(
            selectImageURL: {
                didOpenPanel = true
                return URL(fileURLWithPath: "/Users/example/Notes/images/chart.png")
            }
        )
        let source = "Before Revenue chart and diagram after"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 13)),
            NSValue(range: NSRange(location: 25, length: 7))
        ]
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.insertSelectedImageFileReference())
        XCTAssertFalse(didOpenPanel)
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testInsertImageReferenceReplacingSelectionUsesSelectionAsAltText() {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText("Before diagram after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 7))

        XCTAssertTrue(container.insertImageReferenceReplacingSelection(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/screenshot 1.png")
        ))

        XCTAssertEqual(container.textView.string, "Before ![diagram](images/screenshot%201.png) after")
    }

    @MainActor
    func testInsertImageReferenceReplacingSelectionDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        let source = "Before diagram and chart after"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 7)),
            NSValue(range: NSRange(location: 19, length: 5))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.insertImageReferenceReplacingSelection(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/screenshot 1.png")
        ))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testInsertImageReferenceReplacingSelectionParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        let source = "Before diagram after"
        let rendered = "Before ![diagram](images/screenshot%201.png) after"
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 7, length: 7))

        XCTAssertTrue(container.insertImageReferenceReplacingSelection(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/screenshot 1.png")
        ))
        XCTAssertEqual(container.textView.string, rendered)
        let insertionEnd = ("Before ![diagram](images/screenshot%201.png)" as NSString).length
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: insertionEnd, length: 0))

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 14, length: 0))

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, rendered)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: insertionEnd, length: 0))
    }

    @MainActor
    func testRenderingKeepsSourcePreservingImagePreviewInEditorStorage() async throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 320, height: 160)).write(to: imageURL)

        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        container.documentURL = directory.appendingPathComponent("note.md")
        let source = "Look ![Diagram](diagram.png) here."
        container.updateText(source)

        let imageLocation = (source as NSString).range(of: "Diagram").location
        try await waitForLocalImageRender {
            container.sourceTextStorage
                .attribute(.hiMarkdownImagePreview, at: imageLocation, effectiveRange: nil) != nil
        }
        let preview = try XCTUnwrap(container.textView.textStorage?.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)

        XCTAssertEqual(container.textView.string, source)
        XCTAssertNil(container.textView.textStorage?.attribute(.attachment, at: imageLocation, effectiveRange: nil))
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 2.0, accuracy: 0.01)
    }

    @MainActor
    func testImportedImageFileEscapesMarkdownSensitiveAltText() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let sourceURL = directory.appendingPathComponent(#"Revenue [chart]\final.png"#)
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = directory.appendingPathComponent("note.md")
        container.updateText("Before  after")

        XCTAssertTrue(container.importImageFiles([sourceURL], at: 7))

        XCTAssertEqual(
            container.textView.string,
            #"Before ![Revenue \[chart\]\\final](assets/Revenue%20%5Bchart%5D%5Cfinal.png) after"#
        )
    }

    @MainActor
    func testImportingMultipleImageFilesUsesDocumentLineEnding() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let firstURL = directory.appendingPathComponent("first.png")
        let secondURL = directory.appendingPathComponent("second.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: firstURL)
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: secondURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = directory.appendingPathComponent("note.md")
        container.preferredLineEnding = .crlf
        container.updateText("Before\r\nAfter")

        XCTAssertTrue(container.importImageFiles([firstURL, secondURL], at: 8))

        XCTAssertEqual(
            container.textView.string,
            "Before\r\n![first](assets/first.png)\r\n![second](assets/second.png)After"
        )
    }

    @MainActor
    func testDroppedImageFileInUnsavedDocumentIsConsumedWithoutInsertingAbsolutePath() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let sourceURL = directory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = nil
        container.updateText("Before  after")

        XCTAssertEqual(
            DroppedImageFileHandling.decision(for: [sourceURL], documentURL: container.documentURL),
            .promptForSave
        )
        XCTAssertEqual(container.textView.string, "Before  after")
    }

    @MainActor
    func testPastedImageFileImportsIntoAssetsInsteadOfReferencingExternalPath() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        let externalDirectory = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)

        let sourceURL = externalDirectory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before  after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([sourceURL as NSURL])
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before ![diagram](assets/diagram.png) after")
        XCTAssertTrue(
            FileManager.default
                .fileExists(atPath: documentDirectory.appendingPathComponent("assets/diagram.png").path)
        )
    }

    @MainActor
    func testPastedImageFileReplacesSelectedText() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        let externalDirectory = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)

        let sourceURL = externalDirectory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before selected text after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 13))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([sourceURL as NSURL])
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before ![selected text](assets/diagram.png) after")
    }

    @MainActor
    func testPastedImageFileUsesSelectedTextAsAltTextWhenReplacingSelection() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        let externalDirectory = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)

        let sourceURL = externalDirectory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before architecture diagram after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 20))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([sourceURL as NSURL])
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before ![architecture diagram](assets/diagram.png) after")
    }

    @MainActor
    func testPastedImageDataUsesSelectedTextAsAltTextWhenReplacingSelection() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before product screenshot after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 18))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)), forType: .png)
        container.textView.paste(nil)

        let prefix = "Before ![product screenshot](assets/pasted-"
        XCTAssertTrue(container.textView.string.hasPrefix(prefix), container.textView.string)
        XCTAssertTrue(container.textView.string.hasSuffix(".png) after"), container.textView.string)
    }

    @MainActor
    func testPastedImageDataConsumesWithoutChangingMultipleSelections() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        let source = "Before product screenshot and diagram after"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 18)),
            NSValue(range: NSRange(location: 30, length: 7))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)), forType: .png)

        XCTAssertTrue(container.importImageData(from: pasteboard))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testImportedImageDataUsesExplicitReplacementRangeInsteadOfCurrentSelection() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Start drop target end")
        container.textView.setSelectedRange(NSRange(location: 0, length: 5))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)), forType: .png)

        XCTAssertTrue(container.importImageData(from: pasteboard, replacing: NSRange(location: 6, length: 11)))

        XCTAssertTrue(
            container.textView.string.hasPrefix("Start ![drop target](assets/pasted-"),
            container.textView.string
        )
        XCTAssertTrue(container.textView.string.hasSuffix(".png) end"), container.textView.string)
    }

    @MainActor
    func testResizeRecomputesSourcePreservingImagePreviewWidth() async throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("wide.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 1000, height: 500)).write(to: imageURL)

        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 300, height: 480)
        container.documentURL = directory.appendingPathComponent("note.md")
        let source = "Look ![Wide](wide.png)"
        container.updateText(source)

        let imageLocation = (source as NSString).range(of: "Wide").location
        try await waitForLocalImageRender {
            container.sourceTextStorage
                .attribute(.hiMarkdownImagePreview, at: imageLocation, effectiveRange: nil) != nil
        }
        let narrowPreview = try XCTUnwrap(container.textView.textStorage?.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)

        container.setFrameSize(NSSize(width: 900, height: 480))
        // setFrameSize defers the re-style to keep sidebar-collapse animation
        // smooth; flush it synchronously so the test reads the post-resize
        // image preview attribute.
        container.applyMarkdownRendering(preservingSelection: true)

        let widePreview = try XCTUnwrap(container.textView.textStorage?.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)

        XCTAssertLessThan(narrowPreview.bounds.width, widePreview.bounds.width)
        // Image previews fit the text COLUMN (view width minus the centered
        // column inset), not the full view width: the elastic wide column is
        // ~758.64pt here, so the preview caps at ~678.64pt after the fit margin.
        XCTAssertEqual(narrowPreview.bounds.width, 132, accuracy: 0.01)
        XCTAssertEqual(widePreview.bounds.width, 678.64, accuracy: 0.01)
    }

    @MainActor
    func testImagePreviewDrawingRangeIsLimitedToDirtyRect() {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        let source = (0..<400)
            .map { "Paragraph \($0) with enough text to wrap and occupy real layout space." }
            .joined(separator: "\n")
        container.updateText(source)
        container.textView.layoutManager?.ensureLayout(for: container.textView.textContainer!)

        let visibleRange = try! XCTUnwrap(container.textView.imagePreviewCharacterRange(
            for: NSRect(x: 0, y: 0, width: 640, height: 180)
        ))

        XCTAssertLessThan(visibleRange.length, (source as NSString).length)
        XCTAssertLessThan(visibleRange.upperBound, (source as NSString).length)
    }
}

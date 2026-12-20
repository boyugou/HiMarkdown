import AppKit
import EditorKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentSaveAsControllerTests: XCTestCase {
    func testSaveAsResolvesSelectedURLBeforeSaving() {
        let selectedURL = URL(fileURLWithPath: "/tmp/Draft")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Draft.md")
        let controller = DocumentSaveAsController(saveDocument: { document, destinationURL in
            XCTAssertEqual(destinationURL, resolvedURL)
            document.fileURL = destinationURL
            document.displayName = destinationURL.lastPathComponent
            document.savedText = document.text
            document.loadedFileModificationDate = Date(timeIntervalSince1970: 1)
        })
        var document = dirtyUntitledDocument()

        let result = controller.saveAs(&document, selectedURL: selectedURL)

        XCTAssertTrue(result.didSave)
        XCTAssertNil(result.alert)
        XCTAssertEqual(document.fileURL, resolvedURL)
        XCTAssertEqual(document.displayName, "Draft.md")
        XCTAssertFalse(document.isDirty)
    }

    func testSaveAsFailureLeavesDocumentDirtyAndReturnsAlertForResolvedURL() {
        let selectedURL = URL(fileURLWithPath: "/tmp/Denied")
        let controller = DocumentSaveAsController(saveDocument: { document, destination in
            document.fileURL = destination
            document.text = "provisional change"
            throw CocoaError(.fileWriteNoPermission)
        })
        var document = dirtyUntitledDocument()

        let result = controller.saveAs(&document, selectedURL: selectedURL)

        XCTAssertFalse(result.didSave)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Could not save Denied.md:") == true)
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.displayName, "Untitled")
        XCTAssertEqual(document.text, "# Draft\n")
        XCTAssertTrue(document.isDirty)
    }

    func testSavingInAnotherFolderKeepsTheOriginalImageAndAnchoredNoteTargets() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceFolder = directory.appendingPathComponent("South station", isDirectory: true)
        let copyFolder = directory.appendingPathComponent("Copies", isDirectory: true)
        let assets = sourceFolder.appendingPathComponent("assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: copyFolder, withIntermediateDirectories: false)
        let sourceURL = sourceFolder.appendingPathComponent("Index.md")
        let imageURL = assets.appendingPathComponent("map.png")
        let noteURL = sourceFolder.appendingPathComponent("Detail note.md")
        let image = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        try image.write(to: imageURL)
        try "# Route\n".write(to: noteURL, atomically: true, encoding: .utf8)
        let source = "# South station\r\n\r\n![South map](./assets/map.png)\r\n\r\n[Detail](./Detail%20note.md#route \"Survey\")\r\n"
        try source.write(to: sourceURL, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        var document = try service.load(sourceURL)
        let copyURL = copyFolder.appendingPathComponent("South copy.md")

        let controller = DocumentSaveAsController { document, url in
            try service.saveAs(&document, to: url, syntaxOptions: .default)
        }
        let result = controller.saveAs(&document, selectedURL: copyURL)

        XCTAssertTrue(result.didSave)
        let copied = try String(contentsOf: copyURL, encoding: .utf8)
        XCTAssertEqual(
            copied,
            "# South station\r\n\r\n![South map](../South%20station/assets/map.png)\r\n\r\n[Detail](../South%20station/Detail%20note.md#route \"Survey\")\r\n"
        )
        XCTAssertEqual(document.text, copied)
        XCTAssertFalse(document.isDirty)
        let parsed = MarkdownParser().parse(copied)
        let imageDestination = try XCTUnwrap(parsed.spans.compactMap { span -> String? in
            if case .image(_, let destination, _) = span.kind { return destination }
            return nil
        }.first)
        XCTAssertEqual(MarkdownLocalImageResolver.resolve(
            destination: imageDestination, imageBaseURL: copyFolder, requireReadable: true
        ), imageURL.standardizedFileURL)
        let preview = MarkdownAttributeRenderer().render(copied, width: 800, imageBaseURL: copyFolder)
        let altLocation = (copied as NSString).range(of: "South map").location
        XCTAssertNotNil(preview.attribute(.hiMarkdownImagePreview, at: altLocation, effectiveRange: nil))
        let detail = (copied as NSString).range(of: "Detail").location
        let noteDestination = try XCTUnwrap(MarkdownLinkActivationResolver.destination(
            in: parsed,
            characterLocation: detail
        ))
        XCTAssertEqual(
            MarkdownLinkActivationResolver.target(forDestination: noteDestination, documentURL: copyURL),
            .localFile(noteURL.standardizedFileURL, heading: "#route")
        )
        XCTAssertEqual(try String(contentsOf: sourceURL, encoding: .utf8), source)
        XCTAssertEqual(try Data(contentsOf: imageURL), image)
    }

    private func dirtyUntitledDocument() -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Untitled",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
    }
}

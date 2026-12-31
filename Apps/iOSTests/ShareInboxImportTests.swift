import MarkdownCore
import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

final class ShareInboxImportTests: XCTestCase {
    private let files = FileManager.default
    private var root: URL!
    private var inbox: URL!
    private var documents: URL!

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        inbox = root.appendingPathComponent("Inbox")
        documents = root.appendingPathComponent("Documents")
        try files.createDirectory(at: documents, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    @discardableResult
    private func stage(_ bytes: Data, kind: ShareInboxItemKind = .text, title: String = "Notes") throws -> URL {
        try ShareInboxWriter.write(
            kind: kind,
            payload: bytes,
            payloadFileExtension: kind == .image ? "png" : nil,
            urlString: nil,
            suggestedTitle: title,
            sourceApp: nil,
            createdAt: Date(),
            into: inbox
        )
    }

    private func names() throws -> [String] {
        try files.contentsOfDirectory(atPath: documents.path).sorted()
    }

    func testUnavailableDestinationRetainsShareAndRetriesOnce() async throws {
        let payload = Data("# 保存\r\n".utf8)
        try stage(payload)
        try files.removeItem(at: documents)
        try Data().write(to: documents)
        let first = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        XCTAssertTrue(first.isEmpty)
        XCTAssertEqual(ShareInboxDrain.pendingItems(in: inbox).count, 1)
        try files.removeItem(at: documents)
        try files.createDirectory(at: documents, withIntermediateDirectories: false)
        let inbox = try XCTUnwrap(self.inbox), documents = try XCTUnwrap(self.documents)
        async let a = ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        async let b = ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        let arrivals = await a + b
        XCTAssertEqual(arrivals.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(arrivals.first)), payload)
        XCTAssertTrue(ShareInboxDrain.pendingItems(in: inbox).isEmpty)
        XCTAssertEqual(try names(), ["Notes.md"])
    }

    func testRetryAfterPublicationPreservesUserEditsAndDoesNotDuplicateNote() async throws {
        let directory = try stage(Data("first".utf8))
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: inbox).first?.manifest)
        let published = try ShareInboxOutput(directory: directory, root: documents).write(manifest)
        let edited = Data("user edited after import".utf8)
        try edited.write(to: published, options: .atomic)
        let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        XCTAssertEqual(arrived.map(\.lastPathComponent), ["Notes.md"])
        XCTAssertEqual(try Data(contentsOf: published), edited)
        XCTAssertEqual(try names(), ["Notes.md"])
    }

    func testRetryAfterUserRenamesPublishedNoteDoesNotRecreateItsOldName() async throws {
        let directory = try stage(Data("first".utf8))
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: inbox).first?.manifest)
        let published = try ShareInboxOutput(directory: directory, root: documents).write(manifest)
        try files.moveItem(at: published, to: documents.appendingPathComponent("Renamed.md"))
        let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        XCTAssertTrue(arrived.isEmpty)
        XCTAssertTrue(ShareInboxDrain.pendingItems(in: inbox).isEmpty)
        XCTAssertEqual(try names(), ["Renamed.md"])
    }

    @MainActor
    func testSharedImageShowsItsPreviewOnOpeningAndAfterFinishingAnEdit() async throws {
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 8)).jpegData(withCompressionQuality: 0.9) {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 12, height: 8))
        }
        let draft = ShareDraft.image(jpeg, fileExtension: "tmp", suggestedTitle: "Photo")
        XCTAssertTrue(["jpeg", "jpg"].contains(draft.payloadFileExtension ?? ""))
        try ShareInboxWriter.write(
            kind: draft.kind,
            payload: draft.payload,
            payloadFileExtension: draft.payloadFileExtension,
            urlString: nil,
            suggestedTitle: draft.suggestedBaseName,
            sourceApp: nil,
            createdAt: Date(),
            into: inbox
        )
        let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        let note = try XCTUnwrap(arrived.first)
        let editor = MarkdownEditorController()
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        window.rootViewController = host
        host.view.addSubview(editor.textView)
        editor.textView.frame = window.bounds
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        editor.documentURL = note
        let source = try String(contentsOf: note, encoding: .utf8)
        editor.source = source
        let storage = editor.textView.textStorage
        func hasPreview() -> Bool {
            var found = false
            storage.enumerateAttribute(.hiMarkdownImagePreview, in: NSRange(location: 0, length: storage.length)) {
                value, _, stop in
                if value != nil { found = true; stop.pointee = true }
            }
            return found
        }
        XCTAssertTrue(hasPreview(), "A photo-only note opens directly on the image.")
        // Standalone photos stay rendered even during editing. An inline image
        // reveals its source when the writer places a caret inside it.
        let captioned = "Figure: " + source
        editor.source = captioned
        XCTAssertTrue(editor.textView.becomeFirstResponder())
        editor.textView.selectedRange = NSRange(location: 14, length: 0)
        editor.applyRendering(preservingSelection: true)
        XCTAssertFalse(hasPreview(), "Editing at the image exposes the Markdown.")
        XCTAssertTrue(editor.textView.resignFirstResponder())
        // The native end-editing callback schedules the repaint with no
        // selection movement or explicit render request.
        let deadline = ContinuousClock.now + .seconds(10)
        while !hasPreview(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(hasPreview())
        XCTAssertEqual(editor.textView.selectedRange, NSRange(location: 14, length: 0))
        XCTAssertEqual(editor.source, captioned)
    }

    func testImageRetryKeepsOneSiblingAndPreservesCollidingFiles() async throws {
        let image = Data([1, 2, 3]), original = Data([4, 5, 6])
        let directory = try stage(image, kind: .image)
        let imageBase = "image-\(directory.lastPathComponent.lowercased())"
        try original.write(to: documents.appendingPathComponent("\(imageBase).png"))
        try original.write(to: documents.appendingPathComponent("Notes.md"))
        let blocked = documents.appendingPathComponent(".himarkdown-share-\(directory.lastPathComponent)-note")
        try files.createDirectory(at: blocked, withIntermediateDirectories: false)
        let first = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        XCTAssertTrue(first.isEmpty)
        try files.removeItem(at: blocked)
        let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        let note = try XCTUnwrap(arrived.first)
        XCTAssertEqual(note.lastPathComponent, "Notes 2.md")
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "![](\(imageBase)%202.png)\n")
        XCTAssertEqual(try Data(contentsOf: documents.appendingPathComponent("\(imageBase) 2.png")), image)
        XCTAssertEqual(try Data(contentsOf: documents.appendingPathComponent("\(imageBase).png")), original)
        XCTAssertEqual(try Data(contentsOf: documents.appendingPathComponent("Notes.md")), original)
        XCTAssertEqual(try names().count, 4)
    }

    func testUnreadableItemDoesNotPreventAnotherShareAndCanRecover() async throws {
        let missing = try stage(Data("first".utf8))
        let payload = missing.appendingPathComponent("payload")
        try files.removeItem(at: payload)
        try stage(Data("second".utf8))
        let first = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        XCTAssertEqual(first.map(\.lastPathComponent), ["Notes.md"])
        XCTAssertEqual(
            ShareInboxDrain.pendingItems(in: inbox).map { $0.directory.lastPathComponent },
            [missing.lastPathComponent]
        )
        try Data("recovered".utf8).write(to: payload)
        let retry = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        XCTAssertEqual(retry.map(\.lastPathComponent), ["Notes 2.md"])
    }

    func testMarkdownFileRetainsUnicodeSignatureAndOriginalBytes() async throws {
        let body = "\u{feff}# 中文\r\nA\n"
        for (signature, encoding): ([UInt8], String.Encoding) in [
            ([0xef, 0xbb, 0xbf], .utf8), ([0xff, 0xfe], .utf16LittleEndian),
            ([0, 0, 0xfe, 0xff], .utf32BigEndian)
        ] {
            let original = try Data(signature) + XCTUnwrap(body.data(using: encoding))
            try stage(original, kind: .markdownFile)
            let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
            XCTAssertEqual(try Data(contentsOf: XCTUnwrap(arrived.first)), original)
        }
    }

    func testRenamingAWebSharePreservesPageTitleAndTappableDestination() async throws {
        let address = "https://example.com/a)b?x=1"
        try ShareInboxWriter.write(
            kind: .url,
            payload: nil,
            payloadFileExtension: nil,
            urlString: address,
            linkTitle: "图 ] 表",
            suggestedTitle: "Reading list",
            sourceApp: nil,
            createdAt: Date(),
            into: inbox
        )
        let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        let note = try XCTUnwrap(arrived.first)
        let markdown = try String(contentsOf: note, encoding: .utf8)
        XCTAssertEqual(note.lastPathComponent, "Reading list.md")
        XCTAssertEqual(markdown, "[图 \\] 表](<\(address)>)\n")
        let links = MarkdownParser().parse(markdown).spans.compactMap { span -> String? in
            if case let .link(destination, _) = span.kind { return destination }
            return nil
        }
        XCTAssertEqual(links, [address])
    }

    func testLongMultilingualTitleFitsInOneFileName() async throws {
        try stage(Data("hello".utf8), title: String(repeating: "笔记📝", count: 120))
        let arrived = await ShareInboxImporter.shared.importPending(from: inbox, into: documents)
        let file = try XCTUnwrap(arrived.first)
        XCTAssertTrue(file.lastPathComponent.hasPrefix("笔记📝"))
        XCTAssertEqual(file.pathExtension, "md")
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class AutoSaveSchedulerUntitledTests: XCTestCase {
    func testSchedulesUnsavedDocumentWhenUntitledAutosaveIsAllowed() {
        var scheduled: (() -> Void)?
        let recorder = SavedDocumentRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        scheduler.requestAutoSave(
            document,
            allowsUntitledDocuments: true,
            write: { document in
                recorder.record(document)
                return DocumentAutoSaveResult(
                    document: savedDocument(from: document, fileURL: URL(fileURLWithPath: "/tmp/Untitled.md")),
                    alert: nil
                )
            },
            applyResult: { _, _ in }
        )

        XCTAssertNotNil(scheduled)
        scheduled?()
        XCTAssertEqual(recorder.saved.map(\.displayName), ["Untitled.md"])
    }
}

/// Collects the documents handed to the (off-main) write closure. `@unchecked
/// Sendable` with an `NSLock`, since the write may run on the serial IO queue.
private final class SavedDocumentRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var documents: [MarkdownDocument] = []

    func record(_ document: MarkdownDocument) { lock.withLock { documents.append(document) } }
    var saved: [MarkdownDocument] { lock.withLock { documents } }
}

private func savedDocument(from document: MarkdownDocument, fileURL: URL) -> MarkdownDocument {
    MarkdownDocument(
        displayName: document.displayName,
        text: document.text,
        fileURL: fileURL,
        savedText: document.text,
        loadedFileModificationDate: Date(timeIntervalSince1970: 1),
        lineEnding: document.lineEnding,
        textEncoding: document.textEncoding
    )
}

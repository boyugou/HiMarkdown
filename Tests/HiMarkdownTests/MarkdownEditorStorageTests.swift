import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownEditorStorageTests: XCTestCase {
    func testStorageSurvivesTheTextKitCompatibilityTransition() throws {
        let container = MarkdownTextViewContainer()
        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertTrue(container.contentStorage.textStorage === storage)
        container.updateText("# Heading\n\nSome **bold** text.\n")

        // Drawing the editor's overlays asks for the TextKit 1 layout manager.
        let manager = try XCTUnwrap(container.textView.layoutManager)

        XCTAssertTrue(container.textView.textStorage === storage)
        XCTAssertTrue(manager.textStorage === storage)
        XCTAssertEqual(storage.string, "# Heading\n\nSome **bold** text.\n")
    }

    func testAttributedReplacementPreservesUTF16RangesAndReportsTheEdit() throws {
        let container = MarkdownTextViewContainer()
        let source = "Left \u{1F680} 中文 right\n"
        container.updateText(source)
        let storage = try XCTUnwrap(container.textView.textStorage)
        let range = (source as NSString).range(of: "中文")
        let marker = NSAttributedString.Key("InsertedStyle")
        let replacement = NSAttributedString(string: "e\u{301}", attributes: [marker: "inserted"])
        let version = container.textVersion

        storage.replaceCharacters(in: range, with: replacement)

        XCTAssertEqual(Array(storage.string.utf16), Array("Left \u{1F680} e\u{301} right\n".utf16))
        XCTAssertEqual(storage.attribute(marker, at: range.location, effectiveRange: nil) as? String, "inserted")
        XCTAssertNil(storage.attribute(marker, at: range.location - 1, effectiveRange: nil))
        XCTAssertGreaterThan(container.textVersion, version)
    }

    func testBatchedMutableStringEditsKeepSnapshotsIndependent() throws {
        let container = MarkdownTextViewContainer()
        container.updateText("First\r\n中文\r\nLast")
        let storage = try XCTUnwrap(container.textView.textStorage)
        let snapshot = storage.string
        let version = container.textVersion

        storage.beginEditing()
        storage.mutableString.replaceCharacters(in: NSRange(location: 7, length: 2), with: "Writing")
        storage.mutableString.replaceCharacters(in: NSRange(location: 0, length: 5), with: "Start")
        storage.endEditing()

        XCTAssertEqual(storage.string, "Start\r\nWriting\r\nLast")
        XCTAssertEqual(snapshot, "First\r\n中文\r\nLast")
        XCTAssertEqual(container.textVersion, version + 1)
    }

    func testDistantCaretMoveDoesNotInvalidateInterveningText() throws {
        let container = MarkdownTextViewContainer()
        let padding = String(repeating: "A paragraph between the two selections.\n\n", count: 80)
        let source = "# Start\n\nFirst paragraph.\n\n" + padding
            + "Untouched middle.\n\n" + padding + "# End\n\nLast paragraph.\n"
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "First"))
        container.applyMarkdownRendering(preservingSelection: true)
        let storage = try XCTUnwrap(container.textView.textStorage)
        let originalDelegate = storage.delegate
        let recorder = StorageEditRangeRecorder()
        storage.delegate = recorder
        defer { storage.delegate = originalDelegate }

        container.textView.setSelectedRange((source as NSString).range(of: "Last"))
        container.applyMarkdownRendering(preservingSelection: true)

        let middle = (source as NSString).range(of: "Untouched middle.")
        XCTAssertFalse(recorder.ranges.isEmpty)
        for range in recorder.ranges {
            XCTAssertEqual(
                NSIntersectionRange(range, middle).length,
                0,
                "A distant selection must not fix attributes across the gap: \(range)"
            )
        }
    }
}

private final class StorageEditRangeRecorder: NSObject, NSTextStorageDelegate {
    var ranges: [NSRange] = []

    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        ranges.append(editedRange)
    }
}

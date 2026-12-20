import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownDocumentAppenderTests: XCTestCase {
    func testAppendingToEmptyExistingContentReturnsTheTextUnchanged() {
        XCTAssertEqual(MarkdownDocumentAppender.suffix("New line", after: ""), "New line")
    }

    func testAppendingAddsASeparatingNewlineWhenTheExistingContentLacksOne() {
        XCTAssertEqual(
            "Existing" + MarkdownDocumentAppender.suffix("New line", after: "Existing"),
            "Existing\nNew line"
        )
    }

    func testAppendingDoesNotDoubleAnExistingTrailingNewline() {
        XCTAssertEqual(
            "Existing\n" + MarkdownDocumentAppender.suffix("New line", after: "Existing\n"),
            "Existing\nNew line"
        )
    }

    func testAppendingPreservesOtherWhitespaceInTheExistingContent() {
        let existing = "# Title\n\nBody with a  trailing space \n\n"
        XCTAssertEqual(
            existing + MarkdownDocumentAppender.suffix("More", after: existing),
            "# Title\n\nBody with a  trailing space \n\nMore"
        )
    }

    func testAppendToDocumentAtWritesToDiskWhenNotOpenInAnyEditor() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("journal.md")
        try Data("# Journal\n".utf8).write(to: url)

        try await MarkdownDocumentAppender.append("- did a thing", toDocumentAt: url)

        let updated = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(updated, "# Journal\n- did a thing")
    }

    func testAppendPreservesEncodedDocumentBytesAndLineEndings() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        let formats: [(String.Encoding, [UInt8])] = [
            (.utf8, []), (.utf8, [0xEF, 0xBB, 0xBF]), (.utf16LittleEndian, [0xFF, 0xFE]),
            (.utf16BigEndian, [0xFE, 0xFF]), (.utf32LittleEndian, [0xFF, 0xFE, 0, 0]),
            (.utf32BigEndian, [0, 0, 0xFE, 0xFF])
        ]
        for (encoding, bom) in formats {
            for ending in ["\n", "\r", "\r\n"] {
                let original = Data(bom) +
                    (try XCTUnwrap(("Cafe\u{301}" + ending + "筆記" + ending).data(using: encoding)))
                try original.write(to: url)
                try await MarkdownDocumentAppender.append("📝\n尾", toDocumentAt: url)
                let expected = original + (try XCTUnwrap(("📝" + ending + "尾").data(using: encoding)))
                XCTAssertEqual(
                    try Data(contentsOf: url),
                    expected,
                    "encoding \(encoding), ending \(ending.debugDescription)"
                )
            }
        }
    }

    func testAppendLeavesUndecodableFileIntact() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data([0x61, 0xFF, 0x62])
        try original.write(to: url)
        do {
            try await MarkdownDocumentAppender.append("more", toDocumentAt: url)
            XCTFail("Undecodable bytes should stop the append")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileReadInapplicableStringEncoding)
        }
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testConcurrentAppendsToAMixedEndingFileKeepEveryContribution() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = "A\r\nB\rC\n"
        try Data(original.utf8).write(to: url)
        let notes = (0..<12).map { "Entry \($0)" }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for note in notes {
                group.addTask { try await MarkdownDocumentAppender.append(note, toDocumentAt: url) }
            }
            try await group.waitForAll()
        }
        let bytes = try Data(contentsOf: url)
        XCTAssertTrue(bytes.starts(with: original.utf8))
        let added = String(decoding: bytes.dropFirst(original.utf8.count), as: UTF8.self)
        XCTAssertEqual(added.components(separatedBy: "\n").sorted(), notes.sorted())
    }

    func testAppendToDocumentAtThrowsWhenTheFileDoesNotExist() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).md")
        do {
            try await MarkdownDocumentAppender.append("text", toDocumentAt: url)
            XCTFail("Appending to a missing file should report an error")
        } catch {
            XCTAssertEqual(error as? MarkdownDocumentAppendError, .documentNotFound)
        }
    }
}

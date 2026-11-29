import XCTest
@testable import MarkdownExport

final class StoredZipArchiveTests: XCTestCase {
    func testCRC32MatchesCanonicalCheckValue() {
        // The published CRC-32 check value for the ASCII string "123456789".
        XCTAssertEqual(StoredZipArchive.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testEmptyInputCRCIsZero() {
        XCTAssertEqual(StoredZipArchive.crc32(Data()), 0)
    }

    func testArchiveBeginsWithLocalFileHeaderSignature() {
        var zip = StoredZipArchive()
        zip.addFile(path: "a.txt", string: "hello")
        XCTAssertEqual(Array(zip.archiveData().prefix(4)), [0x50, 0x4B, 0x03, 0x04])
    }

    func testArchiveExtractsWithRealUnzip() throws {
        var zip = StoredZipArchive()
        // EPUB requires `mimetype` first; the writer must preserve insertion order.
        zip.addFile(path: "mimetype", string: "application/epub+zip")
        zip.addFile(path: "word/document.xml", string: "<x>café &amp; ünïcode — ✓</x>")
        let data = zip.archiveData()

        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("StoredZipArchiveTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let zipURL = dir.appendingPathComponent("archive.zip")
        try data.write(to: zipURL)

        // `unzip` is a strict, independent ZIP parser — a clean extraction proves
        // the local headers, central directory, EOCD, and CRCs are all valid.
        XCTAssertEqual(
            try runUnzip(["-p", zipURL.path, "word/document.xml"]),
            "<x>café &amp; ünïcode — ✓</x>"
        )
        XCTAssertEqual(
            try runUnzip(["-p", zipURL.path, "mimetype"]),
            "application/epub+zip"
        )
    }

    private func runUnzip(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "unzip failed for \(arguments)")
        return String(data: data, encoding: .utf8) ?? ""
    }
}

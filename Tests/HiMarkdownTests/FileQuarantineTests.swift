import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class FileQuarantineTests: XCTestCase {
    private func makeTempFile() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-quarantine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("note.md")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    private func hasQuarantine(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path -> Bool in
            guard let path else { return false }
            return getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
        }
    }

    private func setQuarantine(_ url: URL) {
        let value = "0082;00000000;HiMarkdown;"
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return }
            _ = value.withCString { setxattr(path, "com.apple.quarantine", $0, strlen($0), 0, 0) }
        }
    }

    func testRemovesQuarantineAttribute() throws {
        let file = try makeTempFile()
        setQuarantine(file)
        XCTAssertTrue(hasQuarantine(file), "precondition: quarantine attribute present")

        FileQuarantine.remove(from: file)

        XCTAssertFalse(hasQuarantine(file), "quarantine attribute should be removed")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "hello", "file content must be untouched")
    }

    func testRemoveIsNoOpWhenAttributeAbsent() throws {
        let file = try makeTempFile()
        XCTAssertFalse(hasQuarantine(file))

        FileQuarantine.remove(from: file) // must not throw or corrupt

        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "hello")
    }
}

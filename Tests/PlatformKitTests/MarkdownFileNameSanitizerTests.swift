import XCTest
@testable import PlatformKit

final class MarkdownFileNameSanitizerTests: XCTestCase {
    func testSeparatorsBecomeSpaces() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("a/b:c\\d"), "a b c d")
    }

    func testTraversalCannotSurvive() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("../../etc/passwd"), "etc passwd")
        XCTAssertEqual(MarkdownFileNameSanitizer.component(".."), "")
        XCTAssertEqual(MarkdownFileNameSanitizer.component("../escape.md"), "escape.md")
    }

    func testLeadingDotsAreStrippedSoTheFileIsNotHidden() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("  .hidden name  "), "hidden name")
    }

    func testWhitespaceAndNewlinesCollapse() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("a\n\n  b   c"), "a b c")
        XCTAssertEqual(MarkdownFileNameSanitizer.component(" a\t\t b\u{00A0}c\u{2003}d "), "a b c d")
    }

    func testControlCharactersCannotSurvive() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("a\u{0001}b\u{001B}c\u{007F}d\u{009F}e"), "a b c d e")
        XCTAssertEqual(MarkdownFileNameSanitizer.component("  ///\t..\u{001B} "), "")
    }

    func testSeparatorsAndLeadingDotsCannotSurviveInsideAGrapheme() {
        for separator: Unicode.Scalar in ["/", ":", "\\"] {
            let sanitized = MarkdownFileNameSanitizer.component("a\(separator)\u{0301}b")
            XCTAssertFalse(sanitized.unicodeScalars.contains(separator))
            XCTAssertEqual(Array(sanitized.unicodeScalars), Array("a \u{0301}b".unicodeScalars))
            XCTAssertEqual(MarkdownFileNameSanitizer.component(sanitized), sanitized)
        }
        let visible = MarkdownFileNameSanitizer.component(".\u{0301}name")
        XCTAssertEqual(Array(visible.unicodeScalars), Array("\u{0301}name".unicodeScalars))
    }

    func testSanitizedImportedNameCanBeWrittenInsideTheChosenDirectory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sanitized = MarkdownFileNameSanitizer.component("../trip/\u{0301}notes\t👩🏽‍💻")
        let file = directory.appendingPathComponent(sanitized).appendingPathExtension("md")
        XCTAssertEqual(file.deletingLastPathComponent(), directory)
        let content = Data("Trip notes".utf8)
        try content.write(to: file)
        XCTAssertEqual(try Data(contentsOf: file), content)
    }

    func testNothingUsableYieldsEmpty() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("  ///  "), "")
        XCTAssertEqual(MarkdownFileNameSanitizer.component(""), "")
    }

    func testUnicodeAndInnerDotsSurvive() {
        XCTAssertEqual(MarkdownFileNameSanitizer.component("日本語 — café.v2.md"), "日本語 — café.v2.md")
        let authored = "cafe\u{0301} 👩🏽‍💻.md"
        XCTAssertEqual(
            Array(MarkdownFileNameSanitizer.component(authored).unicodeScalars),
            Array(authored.unicodeScalars)
        )
    }
}

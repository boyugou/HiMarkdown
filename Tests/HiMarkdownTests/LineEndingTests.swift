import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class LineEndingTests: XCTestCase {
    func testDetectsLFLineEndings() {
        XCTAssertEqual(LineEnding.detect(in: "one\ntwo\n"), .lf)
    }

    func testDetectsCRLFLineEndings() {
        XCTAssertEqual(LineEnding.detect(in: "one\r\ntwo\r\n"), .crlf)
    }

    func testDetectsCRLineEndings() {
        XCTAssertEqual(LineEnding.detect(in: "one\rtwo\r"), .cr)
    }

    func testDetectsMixedLineEndings() {
        XCTAssertEqual(LineEnding.detect(in: "one\r\ntwo\nthree\r"), .mixed)
    }

    func testDetectsNoLineEndings() {
        XCTAssertEqual(LineEnding.detect(in: "single line"), .none)
    }

    func testNormalizesTextForCRLFSaving() {
        XCTAssertEqual(LineEnding.crlf.normalizedTextForSaving("one\ntwo\rthree\r\n"), "one\r\ntwo\r\nthree\r\n")
    }

    func testNormalizesTextForLFSaving() {
        XCTAssertEqual(LineEnding.lf.normalizedTextForSaving("one\r\ntwo\rthree\n"), "one\ntwo\nthree\n")
    }

    func testLeavesMixedLineEndingsUnchangedForSaving() {
        let source = "one\r\ntwo\nthree\r"
        XCTAssertEqual(LineEnding.mixed.normalizedTextForSaving(source), source)
    }

    func testOnlyTheExactCRAndLFBytesChange() {
        let content = "\u{feff}𐀀\u{0}👩🏽‍💻\u{85}\u{2028}é/e\u{301}"
        let pieces = ["", content, "", "", content, ""]
        let source = "\r" + content + "\r\n\r\r\n" + content + "\n"
        XCTAssertEqual(LineEnding.detect(in: content), .none)
        XCTAssertEqual(LineEnding.detect(in: source), .mixed)
        for style in [LineEnding.lf, .crlf, .cr, .none, .mixed] {
            let expected = style.stringValue.map { pieces.joined(separator: $0) } ?? source
            XCTAssertEqual(Array(style.normalizedTextForSaving(source).utf8), Array(expected.utf8))
            XCTAssertEqual(Array(style.normalizedTextForSaving(content).utf8), Array(content.utf8))
        }
    }
}

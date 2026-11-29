import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A base64 `data:` image payload is markup, not prose: it must not inflate the
/// plain-content extraction that backs word/character statistics. The extractor
/// keeps an image's alt text and drops its destination, so the (potentially
/// multi-KB) payload never reaches the counters.
final class MarkdownStatisticsBase64Tests: XCTestCase {
    func testPlainContentExcludesBase64Payload() {
        let payload = String(repeating: "A", count: 500)
        let source = "Intro text ![diagram](data:image/png;base64,\(payload)) end."
        let plain = MarkdownTextExtractor.plainContent(of: source)

        XCTAssertFalse(plain.contains(payload), "the base64 payload must not appear in plain content")
        XCTAssertFalse(plain.contains("data:image"), "the image destination is dropped")
        XCTAssertTrue(plain.contains("diagram"), "the image alt text is kept")
        XCTAssertTrue(plain.contains("Intro text"))
        XCTAssertTrue(plain.contains("end."))
        // Plain content stays tiny regardless of the embedded image size.
        XCTAssertLessThan(plain.count, 100)
    }

    func testWordCountUnaffectedByEmbeddedImageSize() {
        let small = "a ![x](data:image/png;base64,\(String(repeating: "A", count: 20))) b"
        let large = "a ![x](data:image/png;base64,\(String(repeating: "A", count: 5000))) b"
        let smallWords = WordCount.count(in: MarkdownTextExtractor.plainContent(of: small))
        let largeWords = WordCount.count(in: MarkdownTextExtractor.plainContent(of: large))
        XCTAssertEqual(smallWords, largeWords, "embedding a bigger image must not change the word count")
    }
}

import AppKit
import XCTest
@testable import MarkdownRender

final class SegmentedAttributesTests: XCTestCase {
    /// The renderer also stores objects of classes like this one.
    private final class SwiftValue {}

    /// The same random edits on both kinds of string, compared at every step.
    func testItBehavesLikeAnOrdinaryAttributedString() {
        var random = SystemRandomNumberGenerator()
        let text = String(repeating: "ab 中文\r\n📝e\u{301} ", count: 9)
        let length = (text as NSString).length
        let keys: [NSAttributedString.Key] = [.kern, .baselineOffset, .toolTip]
        func range(in limit: NSRange) -> NSRange {
            let start = Int.random(in: limit.location..<NSMaxRange(limit), using: &random)
            return NSRange(location: start, length: Int.random(in: 1...(NSMaxRange(limit) - start), using: &random))
        }
        let values: [Any] = [0, 1, SwiftValue(), SwiftValue()]
        let everything = NSRange(location: 0, length: length)
        for segmentLength in [1, 7, 16, length, 1000] {
            let plain = NSMutableAttributedString(string: text)
            let segmented = SegmentedAttributes(text, segmentLength: segmentLength)
            XCTAssertEqual(segmented.string, text)
            XCTAssertEqual(segmented.length, length)
            for _ in 0..<150 {
                let key = keys.randomElement(using: &random)!, value = values.randomElement(using: &random)!,
                    target = range(in: everything)
                switch Int.random(in: 0...4, using: &random) {
                case 0: [plain, segmented].forEach { $0.removeAttribute(key, range: target) }
                case 1: [plain, segmented].forEach { $0.setAttributes([key: value], range: target) }
                case 2: [plain, segmented].forEach { $0.addAttributes([key: value, .link: "x"], range: target) }
                default: [plain, segmented].forEach { $0.addAttribute(key, value: value, range: target) }
                }
                let limit = range(in: everything)
                let position = Int.random(in: limit.location..<NSMaxRange(limit), using: &random)
                var expected = NSRange(), actual = NSRange()
                let expectedValue = plain.attribute(
                    key,
                    at: position,
                    longestEffectiveRange: &expected,
                    in: limit
                ) as AnyObject
                let actualValue = segmented.attribute(
                    key,
                    at: position,
                    longestEffectiveRange: &actual,
                    in: limit
                ) as AnyObject
                XCTAssertTrue(CFEqual(actualValue, expectedValue))
                XCTAssertEqual(actual, expected)
                _ = plain.attributes(at: position, longestEffectiveRange: &expected, in: limit)
                _ = segmented.attributes(at: position, longestEffectiveRange: &actual, in: limit)
                XCTAssertEqual(actual, expected)
                XCTAssertEqual(segmented.joined(), plain)
            }
            [plain, segmented].forEach { $0.replaceCharacters(in: NSRange(location: 3, length: 4), with: "new text") }
            XCTAssertEqual(segmented.joined(), plain)
        }
    }

    @MainActor
    func testALongDocumentRendersLikeItsParts() {
        let part = "# Title\n\nSome *text* with `code` and [a link](https://example.com).\n\n- one\n- **two**\n\n```swift\nlet a = 1\n```\n\n"
        let source = String(repeating: part, count: 200)
        XCTAssertGreaterThan(source.utf16.count, SegmentedAttributes.segmentLength * 2)
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        // A text storage unifies paragraph styles, so both sides go through one.
        func installed(_ rendered: NSAttributedString, _ window: NSRange) -> NSAttributedString {
            NSTextStorage(attributedString: rendered.attributedSubstring(from: window))
        }
        let whole = renderer.render(document: document, width: 600)
        let length = part.utf16.count
        for index in [0, 70, 71, 72, 143, 199] {
            let window = NSRange(location: index * length, length: length)
            let windowed = renderer.render(document: document, width: 600, restrictedTo: window)
            let divergence = RenderFingerprint.firstDivergence(installed(whole, window), installed(windowed, window))
            XCTAssertNil(divergence.map { "\($0)" }, "part \(index)")
        }
    }

    /// Doubling a document should about double the time to style it.
    func testAddingRunsToALongTextStaysFast() {
        let text = String(repeating: "word ", count: 400_000)
        let segmented = SegmentedAttributes(text)
        let start = ContinuousClock.now
        for index in 0..<100_000 { segmented.addAttribute(
            .kern,
            value: index % 7,
            range: NSRange(location: index * 20, length: 4)
        ) }
        for index in 0..<100_000 { segmented.addAttribute(
            .baselineOffset,
            value: index % 5,
            range: NSRange(location: index * 20 + 6, length: 4)
        ) }
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(1))
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Property sweep for line-ending normalization — the save-path half of source
/// fidelity. For each concrete target style and a range of inputs (LF, CRLF, CR,
/// mixed, none, lone trailing CR, consecutive breaks):
/// 1. Round-trip: detecting the style of normalized text returns the target
///    style (or `.none` when the input has no line breaks at all).
/// 2. Idempotency: normalizing already-normalized text is a no-op.
/// 3. Content preservation: normalization only rewrites line-break scalars — the
///    text with all CR/LF removed is unchanged.
final class MarkdownLineEndingPropertyTests: XCTestCase {
    private let inputs: [String] = [
        "a\nb\nc",
        "a\r\nb\r\nc",
        "a\rb\rc",
        "a\r\nb\rc\nd",        // mixed
        "no breaks here",
        "trailing\n",
        "trailing\r\n",
        "lone cr\r",
        "blank\n\nlines\n",
        "crlf blanks\r\n\r\n",
        "",
        "\n",
        "\r\n",
        "\r",
    ]

    private let concreteStyles: [LineEnding] = [.lf, .crlf, .cr]

    func testDetectAfterNormalizeReturnsTargetStyle() {
        for style in concreteStyles {
            for input in inputs {
                let normalized = style.normalizedTextForSaving(input)
                let hasBreaks = LineEnding.detect(in: input) != .none
                let expected: LineEnding = hasBreaks ? style : .none
                XCTAssertEqual(
                    LineEnding.detect(in: normalized), expected,
                    "detect∘normalize(\(style)) wrong for \(input.debugDescription)"
                )
            }
        }
    }

    func testNormalizationIsIdempotent() {
        for style in concreteStyles {
            for input in inputs {
                let once = style.normalizedTextForSaving(input)
                let twice = style.normalizedTextForSaving(once)
                XCTAssertEqual(twice, once, "normalize(\(style)) not idempotent for \(input.debugDescription)")
            }
        }
    }

    func testNormalizationOnlyRewritesLineBreaks() {
        for style in concreteStyles + [.mixed, .none] {
            for input in inputs {
                let normalized = style.normalizedTextForSaving(input)
                XCTAssertEqual(
                    stripBreaks(normalized), stripBreaks(input),
                    "normalize(\(style)) altered non-break content for \(input.debugDescription)"
                )
            }
        }
    }

    func testMixedAndNoneStylesPreserveTextUnchanged() {
        for style in [LineEnding.mixed, .none] {
            for input in inputs {
                XCTAssertEqual(
                    style.normalizedTextForSaving(input),
                    input,
                    "\(style) should not rewrite \(input.debugDescription)"
                )
            }
        }
    }

    private func stripBreaks(_ text: String) -> String {
        String(text.unicodeScalars.filter { $0 != "\r" && $0 != "\n" })
    }
}

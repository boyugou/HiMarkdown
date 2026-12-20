import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Property sweep for line duplication (⌘D). Invariants at every line-start
/// caret across documents (incl. terminator-less last line and CRLF):
/// 1. Exactly one line is added.
/// 2. The result is the original line multiset plus one extra copy of a line
///    that already existed — duplication never alters or drops content.
/// 3. The two copies of the duplicated line are adjacent.
final class MarkdownLineDuplicationPropertyTests: XCTestCase {
    private func applyDup(_ text: String, caret: Int) -> String? {
        guard let edit = MarkdownLineDuplicationEdit.edit(
            text: text, selectedRange: NSRange(location: caret, length: 0)
        ) else { return nil }
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return mutable as String
    }

    private let documents: [String] = [
        "a\nb\nc\n",
        "a\nb\nc",                       // terminator-less last line
        "only\n",
        "only",                          // single terminator-less line
        "- one\n- two\n",
        "x\r\ny\r\nz\r\n",                // CRLF
        "x\r\ny\r\nz",                    // CRLF, terminator-less last
        "p\n\nq\n",                       // blank line
    ]

    func testDuplicationAddsExactlyOneCopyOfAnExistingLine() {
        for doc in documents {
            for caret in lineStartCarets(in: doc) {
                guard let result = applyDup(doc, caret: caret) else {
                    XCTFail("duplication failed for \(doc.debugDescription) caret \(caret)")
                    continue
                }
                let before = lines(doc)
                let after = lines(result)
                XCTAssertEqual(
                    after.count,
                    before.count + 1,
                    "expected one extra line: \(doc.debugDescription) caret \(caret)"
                )

                var remaining = countByLine(after)
                for line in before {
                    remaining[line, default: 0] -= 1
                }
                let extras = remaining.filter { $0.value != 0 }
                XCTAssertEqual(
                    extras.count,
                    1,
                    "expected exactly one duplicated line: \(doc.debugDescription) caret \(caret)"
                )
                if let extra = extras.first {
                    XCTAssertEqual(extra.value, 1, "the extra line should appear once more")
                    XCTAssertTrue(before.contains(extra.key), "the duplicate must be a line that already existed")
                    // The two copies are adjacent.
                    let idx = after.firstIndex(of: extra.key)
                    XCTAssertNotNil(idx)
                    if let idx, idx + 1 < after.count {
                        XCTAssertEqual(after[idx + 1], extra.key, "duplicate copies must be adjacent")
                    }
                }
            }
        }
    }

    private func lineStartCarets(in text: String) -> [Int] {
        let ns = text as NSString
        var carets: [Int] = []
        var location = 0
        while location < ns.length {
            carets.append(location)
            location = ns.lineRange(for: NSRange(location: location, length: 0)).upperBound
        }
        return carets.isEmpty ? [0] : carets
    }

    private func lines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    }

    private func countByLine(_ lines: [String]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for line in lines { counts[line, default: 0] += 1 }
        return counts
    }
}

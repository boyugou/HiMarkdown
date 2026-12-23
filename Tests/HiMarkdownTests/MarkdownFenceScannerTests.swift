import XCTest
@testable import EditorKit
@testable import MarkdownCore

/// The scanner answers "is this line code?" for a key press, without a parse. Its answer has to be
/// the one of the parser, or the editor would treat a line in another way than it shows it.
final class MarkdownFenceScannerTests: XCTestCase {
    func testAFenceNeedsARunOfThreeAndAtMostThreeSpacesBeforeIt() {
        for line in ["```", "~~~~", "   ```swift", "~~~ any`info`ok", "\t```", "- ```", "12) ~~~js"] {
            XCTAssertNotNil(fence(on: line), line)
        }
        for line in ["    ```", "``", "```a`b", "", "prose", "- [ ] ```", "- a ```", "> ```"] {
            XCTAssertNil(fence(on: line), line)
        }
    }

    /// Blank lines are left out: the block of the parser ends before those at its end.
    func testEveryLineIsClassifiedLikeInTheParser() {
        let lines = [
            "```", "~~~swift", "  ```", "    ```", "     ~~~", "\t```", "`````", "```a`b", "- ```", "1. ~~~js",
            "  - ```",
            "- [ ] ```", "- item", "10. item", "  text", "    text", "      text", "text", "\ttext", "", "", "  ",
            "> ```", "> quote", "# heading", "   - ```", "-    ```", "-     ```"
        ]
        var state: UInt64 = 0xFE9CE
        func pick(_ count: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 11) % UInt64(count))
        }
        for _ in 0..<4000 {
            let source = (0...(2 + pick(10))).map { _ in lines[pick(lines.count)] }.joined(separator: "\n")
            XCTAssertEqual(codeLines(ofScanning: source), codeLines(ofParsing: source), source.debugDescription)
        }
    }

    private func fence(on line: String) -> MarkdownCodeFence? {
        let source = line as NSString
        return MarkdownFenceScanner.openFence(in: source, before: source.length)
    }

    private func codeLines(ofScanning text: String) -> [Bool] {
        let source = text as NSString
        var scanner = MarkdownFenceScanner()
        return SourceLineIndex(text).lines.map { line in
            let kind = scanner.enter(line.contentRange, in: source)
            return kind != .other && !isBlank(line.contentRange, in: source)
        }
    }

    private func codeLines(ofParsing text: String) -> [Bool] {
        let source = text as NSString
        let code = MarkdownParser().parse(text).blocks.filter {
            if case .fencedCodeBlock = $0.kind { true } else { false }
        }
        return SourceLineIndex(text).lines.map { line in
            !isBlank(line.contentRange, in: source)
                && code.contains { NSIntersectionRange($0.sourceRange, line.contentRange).length > 0 }
        }
    }

    private func isBlank(_ range: NSRange, in source: NSString) -> Bool {
        source.substring(with: range).allSatisfy(\.isWhitespace)
    }
}

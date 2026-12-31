import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Drives the real `textView(_:didCheckTextIn:…)` delegate so spelling results
/// that land inside code or math constructs are dropped while prose results
/// survive. This exercises the actual container/document lookup and the
/// `MarkdownCodeRangeIndex` containment used in production, rather than the
/// flaky live system spell checker.
@MainActor
final class MarkdownSpellCheckFilterTests: XCTestCase {
    func testSpellResultsInsideCodeAndMathAreSuppressed() throws {
        let source = """
        Prose with a misspeled word. See [roaads](./tripp.md).

        Inline `inlinecodeword` and inline math $\\alpha_{xyzzy}$ here.

        ```swift
        let fooBarBaz = 1
        ```

        $$
        \\int_{-\\infty}^{\\infty}
        $$
        """

        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let textView = container.textView
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        container.layoutSubtreeIfNeeded()

        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        let ns = source as NSString
        func spell(_ substring: String) -> NSTextCheckingResult {
            NSTextCheckingResult.spellCheckingResult(range: ns.range(of: substring))
        }
        let prose = spell("misspeled")
        let label = spell("roaads")
        let path = spell("tripp")
        let rename = NSTextCheckingResult.correctionCheckingResult(range: path.range, replacementString: "trip")
        let inlineCode = spell("inlinecodeword")
        let inlineMath = spell("xyzzy")
        let fencedCode = spell("fooBarBaz")
        let mathBody = spell("infty")

        let filtered = coordinator.textView(
            textView,
            didCheckTextIn: NSRange(location: 0, length: ns.length),
            types: NSTextCheckingResult.CheckingType([.spelling, .correction]).rawValue,
            options: [:],
            results: [prose, label, path, rename, inlineCode, inlineMath, fencedCode, mathBody],
            orthography: NSOrthography(dominantScript: "Latn", languageMap: ["Latn": ["en"]]),
            wordCount: 7
        )

        let kept = Set(filtered.map { NSStringFromRange($0.range) })
        XCTAssertTrue(kept.contains(NSStringFromRange(label.range)))
        XCTAssertFalse(kept.contains(NSStringFromRange(path.range)))
        XCTAssertTrue(kept.contains(NSStringFromRange(prose.range)), "prose misspelling must be kept")
        XCTAssertFalse(kept.contains(NSStringFromRange(inlineCode.range)), "inline code span must be excluded")
        XCTAssertFalse(kept.contains(NSStringFromRange(inlineMath.range)), "inline math span must be excluded")
        XCTAssertFalse(kept.contains(NSStringFromRange(fencedCode.range)), "fenced code block must be excluded")
        XCTAssertFalse(kept.contains(NSStringFromRange(mathBody.range)), "display math body must be excluded")
    }

    func testDrawingAndCorrectionsRespectBothEndsOfAnExclusion() {
        let source = "试 [a](map.md) and `a`, **plain** and `b` in $x$."
        let document = MarkdownParser().parse(source)
        let index = MarkdownCodeRangeIndex(document: document)
        let cover = MarkdownSpellCheckExclusion.ranges(in: document)
        for point in 0...source.utf16.count {
            XCTAssertEqual(index.contains(location: point), cover.contains { NSLocationInRange(point, $0) })
            for length in 0...9 {
                let range = NSRange(location: point, length: length)
                XCTAssertEqual(
                    index.containsEntirely(range),
                    length > 0 && cover.contains { NSIntersectionRange(range, $0) == range }
                )
            }
        }
        XCTAssertFalse(index.containsEntirely(NSRange(location: NSNotFound, length: 1)))
    }
}

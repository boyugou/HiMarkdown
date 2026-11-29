import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `canSpliceIncrementally` is the single predicate both the block parse
/// (`parseIncremental`) and the render path's nested-span splice consult, so
/// they never disagree about whether prior spans can be reused. These pin its
/// boundary behavior.
final class MarkdownIncrementalSpliceEligibilityTests: XCTestCase {
    private let parser = MarkdownParser()

    func testSmallEditInLargeDocumentCanSplice() {
        // One char inserted in a 1000-unit doc, safe slice well inside bounds.
        XCTAssertTrue(parser.canSpliceIncrementally(
            priorLength: 1000, newLength: 1001, safeRange: NSRange(location: 100, length: 50)
        ))
    }

    func testSliceCoveringWholeDocumentCannotSplice() {
        // safeRange.length + 32 >= newLength: incremental work isn't worthwhile.
        XCTAssertFalse(parser.canSpliceIncrementally(
            priorLength: 100, newLength: 100, safeRange: NSRange(location: 0, length: 100)
        ))
    }

    func testSafeRangePastDocumentEndCannotSplice() {
        XCTAssertFalse(parser.canSpliceIncrementally(
            priorLength: 100, newLength: 100, safeRange: NSRange(location: 0, length: 200)
        ))
    }

    func testInconsistentLengthDeltaCannotSplice() {
        // A length delta so large the slice's pre-edit upper bound lands before
        // its start (out-of-bounds position math) — parseIncremental falls back
        // to a full parse here, so the nested-span splice must too.
        XCTAssertFalse(parser.canSpliceIncrementally(
            priorLength: 100, newLength: 1000, safeRange: NSRange(location: 500, length: 100)
        ))
    }
}

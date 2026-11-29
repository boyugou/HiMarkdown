import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownPerformanceBenchmarkPlanTests: XCTestCase {
    func testLongDocumentBenchmarkPlanCoversProductTargetSizes() {
        XCTAssertEqual(
            MarkdownPerformanceBenchmarkPlan.documentSizes.map(\.byteCount),
            [1_048_576, 5_242_880, 10_485_760]
        )
    }

    func testLongDocumentBenchmarkPlanNamesSizesClearly() {
        XCTAssertEqual(
            MarkdownPerformanceBenchmarkPlan.documentSizes.map(\.name),
            ["1 MB", "5 MB", "10 MB"]
        )
    }

    func testLongDocumentBenchmarkPlanCoversCoreOperations() {
        XCTAssertEqual(
            MarkdownPerformanceBenchmarkPlan.operations.map(\.name),
            [
                "Parse",
                "Render",
                "Redundant Render",
                "Load",
                "Save",
                "Search",
                "Scroll",
                "Input",
                "Input Render",
                "Live Input Render",
                "Edit Invalidation",
                "Render Application",
                "Delete",
                "Statistics",
                "Selection Render",
                "Return Key",
                "Open",
                "Live Input Render End",
                "Typing Sweep"
            ]
        )
    }

    func testBenchmarkRunnerMapsEveryPlannedOperation() throws {
        let script = try String(
            contentsOf: URL(fileURLWithPath: "script/run_benchmarks.sh"),
            encoding: .utf8
        )

        for operation in MarkdownPerformanceBenchmarkPlan.operations.map(\.name) {
            XCTAssertTrue(
                script.contains(#""\#(operation)") echo "#),
                "run_benchmarks.sh must map planned operation '\(operation)' to a test fragment"
            )
        }
    }

    func testCodeLineNumberDrawingClipsLongAttributeRunsToVisibleScanRange() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: "Sources/HiMarkdown/Editor/MarkdownTextView+CodeLineNumbers.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(
            source.contains("let visibleRun = NSIntersectionRange(range, scanRange)"),
            "line-number drawing must clip TextKit's effective attribute run to the visible scan range; otherwise one visible row in a large code block walks every off-screen code line during scroll/resize repaint"
        )
        XCTAssertTrue(source.contains("style.lineNumber"))
        XCTAssertFalse(source.contains("var lineNumber = 1"))
    }

    func testCodeBlockPanelDrawingClipsLongAttributeRunsToVisibleScanRange() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: "Sources/HiMarkdown/Editor/MarkdownTextView+CodeBlockDrawing.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(
            source.contains("let visibleRun = NSIntersectionRange(range, scanRange)"),
            "code-block panel drawing must clip TextKit's effective attribute run before boundingRect; otherwise one visible row in a huge code block lays out the whole off-screen block during scroll/resize repaint"
        )
        XCTAssertTrue(source.contains("renderableGlyphRange(forCharacterRange: visibleRun)"))
        XCTAssertFalse(source.contains("renderableGlyphRange(forCharacterRange: range) else { return }"))
    }

    func testInlineCodeBadgeDrawingClipsLongAttributeRunsToVisibleRange() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: "Sources/HiMarkdown/Editor/MarkdownTextView+InlineCodeBadges.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(
            source.contains("let visibleCodeRange = NSIntersectionRange(codeRange, range)"),
            "inline-code badges must clip TextKit's effective attribute run before computing per-line badge rects; a long wrapped code span should not walk all off-screen fragments on every repaint"
        )
        XCTAssertTrue(source.contains("renderableGlyphRange(forCharacterRange: visibleCodeRange)"))
        XCTAssertFalse(source.contains("renderableGlyphRange(forCharacterRange: codeRange) else { return }"))
    }

    func testBlockImageGlyphPositioningUsesCarrierStartNotWholeCarrierRange() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: "Sources/HiMarkdown/Editor/MarkdownTextView+BlockImageGlyphs.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(
            source.contains("NSRange(location: carrierRange.location, length: 1)"),
            "block image glyphs only need the carrier's first line fragment for positioning; using the whole carrier range forces layout across large tables, mermaid blocks, or display math during draw/hit-test"
        )
        XCTAssertFalse(source.contains("renderableGlyphRange(forCharacterRange: carrierRange) else { return nil }"))
    }

    func testOverlayInvalidationDoesNotPromoteLocalRectsToFullViewRepaint() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: "Sources/HiMarkdown/Editor/MarkdownTextView+GlyphOverlays.swift"),
            encoding: .utf8
        )
        let invalidationStart = try XCTUnwrap(source.range(of: "func invalidateRenderedGlyphOverlays"))
        let invalidationBody = source[invalidationStart.lowerBound...]

        XCTAssertTrue(
            invalidationBody.contains("if overlayInvalidation.needsFullViewFallback"),
            "partial overlay invalidation should keep repaint bounded to measured overlay rects; full-view fallback is only for rare unmeasurable TextKit ranges"
        )
        XCTAssertFalse(
            invalidationBody.contains("if didInvalidateOverlay {\n            needsDisplay = true"),
            "finding an overlay must not immediately promote a local partial render into a full text-view repaint"
        )
    }
}

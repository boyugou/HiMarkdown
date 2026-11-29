struct MarkdownPerformanceBenchmarkDocumentSize: Equatable {
    let name: String
    let byteCount: Int
}

struct MarkdownPerformanceBenchmarkOperation: Equatable {
    let name: String
}

enum MarkdownPerformanceBenchmarkPlan {
    static let documentSizes = [
        MarkdownPerformanceBenchmarkDocumentSize(name: "1 MB", byteCount: 1_048_576),
        MarkdownPerformanceBenchmarkDocumentSize(name: "5 MB", byteCount: 5_242_880),
        MarkdownPerformanceBenchmarkDocumentSize(name: "10 MB", byteCount: 10_485_760)
    ]

    static let operations = [
        MarkdownPerformanceBenchmarkOperation(name: "Parse"),
        MarkdownPerformanceBenchmarkOperation(name: "Render"),
        MarkdownPerformanceBenchmarkOperation(name: "Redundant Render"),
        MarkdownPerformanceBenchmarkOperation(name: "Load"),
        MarkdownPerformanceBenchmarkOperation(name: "Save"),
        MarkdownPerformanceBenchmarkOperation(name: "Search"),
        MarkdownPerformanceBenchmarkOperation(name: "Scroll"),
        MarkdownPerformanceBenchmarkOperation(name: "Input"),
        MarkdownPerformanceBenchmarkOperation(name: "Input Render"),
        MarkdownPerformanceBenchmarkOperation(name: "Live Input Render"),
        MarkdownPerformanceBenchmarkOperation(name: "Edit Invalidation"),
        MarkdownPerformanceBenchmarkOperation(name: "Render Application"),
        MarkdownPerformanceBenchmarkOperation(name: "Delete"),
        // Keystroke-adjacent costs the container-driven workloads above miss:
        // the statistics computation, the selection-only render (arrow keys),
        // the Return-key edit derivation, the open-to-first-styled-paint
        // path, and a live input render at the END of the document (linear
        // scans are worst there; the plain variant edits the middle).
        MarkdownPerformanceBenchmarkOperation(name: "Statistics"),
        MarkdownPerformanceBenchmarkOperation(name: "Selection Render"),
        MarkdownPerformanceBenchmarkOperation(name: "Return Key"),
        MarkdownPerformanceBenchmarkOperation(name: "Open"),
        MarkdownPerformanceBenchmarkOperation(name: "Live Input Render End"),
        // One insertion and one deletion at ~40 positions across the document:
        // the per-keystroke cost distribution, which a single edit cannot show.
        MarkdownPerformanceBenchmarkOperation(name: "Typing Sweep")
    ]
}

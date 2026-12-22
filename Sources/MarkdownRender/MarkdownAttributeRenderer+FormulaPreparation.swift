import Foundation
import MarkdownCore

extension MarkdownAttributeRenderer {
    /// Lays out every formula of a document before it is rendered as a whole,
    /// so a long paper opens without laying them out one after another.
    func prepareFormulas(in document: ParsedMarkdown) {
        guard Thread.isMainThread else { return }
        let source = document.source as NSString
        var formulas: [MathJaxSVGRenderer.Formula] = []
        func add(_ range: NSRange, display: Bool) {
            guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= source.length else { return }
            formulas.append(.init(latex: source.substring(with: range), display: display))
        }
        for block in document.blocks {
            switch block.kind {
            case .mathBlock: add(block.contentRange, display: true)
            case let .fencedCodeBlock(language) where language?.lowercased() == "math": add(
                    block.contentRange,
                    display: true
                )
            default: break
            }
        }
        for span in document.spans where span.kind == .inlineMath { add(span.contentRange, display: false) }
        guard !formulas.isEmpty else { return }
        MainActor.assumeIsolated { MathJaxSVGRenderer.shared.prepare(formulas) }
    }
}

import Foundation
import MarkdownCore

extension MarkdownAttributeRenderer {
    /// For an editor, before it renders `document` or a part of it. Returns
    /// whether the definitions have changed since the last call. Then the
    /// whole document has to be rendered, because any formula can use them.
    public mutating func updateMathDefinitions(for document: ParsedMarkdown) -> Bool {
        let previous = mathDefinitions ?? .none
        let current = MathDefinitions(in: document)
        mathDefinitions = current
        return !current.matches(previous)
    }

    /// The renderer with the definitions of `document`, unless the host has set them.
    func resolvingMathDefinitions(in document: ParsedMarkdown) -> MarkdownAttributeRenderer {
        guard mathDefinitions == nil else { return self }
        var renderer = self
        renderer.mathDefinitions = MathDefinitions(in: document)
        return renderer
    }

    /// The renderer for the cells of a table at `location`.
    func forCells(ofTableAt location: Int) -> MarkdownAttributeRenderer {
        var renderer = self
        renderer.mathDefinitions = mathDefinitions?.seen(from: location)
        return renderer
    }

    /// Lays out every formula of a document before it is rendered as a whole,
    /// so a long paper opens without laying them out one after another.
    func prepareFormulas(in document: ParsedMarkdown) {
        guard Thread.isMainThread else { return }
        let source = document.source as NSString
        let formulas = document.formulaRanges.sorted { $0.range.location < $1.range.location }.map { formula in
            let latex = source.substring(with: formula.range)
            return MathJaxSVGRenderer.Formula(
                latex: latex,
                display: formula.display,
                definitions: mathDefinitions?.formulas(for: latex, at: formula.range.location) ?? []
            )
        }
        guard !formulas.isEmpty else { return }
        MainActor.assumeIsolated { MathJaxSVGRenderer.shared.prepare(formulas) }
    }
}

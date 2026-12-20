import Foundation
import MarkdownCore
import MarkdownRender

/// Substitutes each math span / block in the exported HTML with an inline `<svg>`
/// pre-rendered offline through `MathJaxSVGRenderer` (the same JavaScriptCore
/// path the editor uses). Used by PNG / PDF exporters so a math document doesn't
/// depend on the CDN MathJax script loading and async-typesetting before the
/// snapshot — the math is already rendered SVG by the time WebKit sees the HTML.
/// Failing renders are left as the original `\(…\)` markup so the CDN MathJax
/// in <head> can still serve as a fallback when online.
@MainActor
public enum MarkdownExportMathPreRenderer {
    public static func substitutingMath(
        in html: String,
        source: String,
        syntaxOptions: MarkdownSyntaxOptions
    ) -> String {
        substitutingMath(in: html, source: source, parsed: MarkdownParser(syntaxOptions: syntaxOptions).parse(source))
    }

    /// Pre-renders math using an already-parsed document, so the self-contained
    /// export path reuses one parse across `htmlDocument` and both pre-renderers
    /// rather than re-parsing the source per stage.
    public static func substitutingMath(
        in html: String,
        source: String,
        parsed: ParsedMarkdown
    ) -> String {
        let ns = source as NSString
        var result = html
        let equationNumbering = MarkdownEquationLabels.numbering(in: parsed.blocks, source: source)
        let equationNumbers = equationNumbering.byBlockLocation

        // Block math: `<div class="math math-block">\[…\]</div>`. A `$$` block
        // absorbed into a list item is emitted with its list indent stripped, so
        // render from the stripped LaTeX and match both the raw (top-level) and
        // stripped (list-nested) emitted forms. The body is `\tag`-numbered the
        // same way the HTML emitter numbered it (see MarkdownEquationLabels), so
        // the needle matches and the rendered SVG shows the equation number.
        for block in parsed.blocks where block.kind == .mathBlock {
            let number = equationNumbers[block.sourceRange.location]
            let raw = MarkdownEquationLabels.exportBody(ns.substring(with: block.contentRange), number: number)
            let latex = MarkdownEquationLabels.exportBody(
                stripCommonLeadingIndent(ns.substring(with: block.contentRange)),
                number: number
            )
            guard let svg = MathJaxSVGRenderer.shared.svg(forLatex: latex, display: true).map(sanitizeInlineSVG)
            else { continue }
            let replacement = #"<div class="math math-block">\#(svg)</div>"#
            for body in Set([raw, latex]) {
                let needle = #"<div class="math math-block">\[\#(escapeHTML(body))\]</div>"#
                result = result.replacingOccurrences(of: needle, with: replacement)
            }
        }

        // A ```math fenced block is emitted as the same `<div class="math
        // math-block">\[…\]</div>` (without equation numbering), but is a
        // `.fencedCodeBlock`, not a `.mathBlock` — so the loop above skips it and
        // it would fall back to the CDN loader offline. Pre-render it identically
        // (raw and list-stripped forms) so both math spellings inline as SVG.
        for block in parsed.blocks {
            guard case .fencedCodeBlock(let language) = block.kind,
                  language?.lowercased() == "math" else { continue }
            let raw = ns.substring(with: block.contentRange)
            let stripped = stripCommonLeadingIndent(raw)
            guard let svg = MathJaxSVGRenderer.shared.svg(forLatex: stripped, display: true).map(sanitizeInlineSVG)
            else { continue }
            let replacement = #"<div class="math math-block">\#(svg)</div>"#
            for body in Set([raw, stripped]) {
                let needle = #"<div class="math math-block">\[\#(escapeHTML(body))\]</div>"#
                result = result.replacingOccurrences(of: needle, with: replacement)
            }
        }

        // Inline math (`$…$`, `\(…\)`, or `\[…\]`). The exporter normalizes the
        // emitted opener to `\(` (inline) or `\[` (display); the span's parsed
        // opening tells us which form is in the HTML.
        let referenceNumbers = equationNumbering.byLabel
        for span in parsed.spans {
            guard case .inlineMath = span.kind else { continue }
            let latex = ns.substring(with: span.contentRange)
            // `\ref`/`\eqref` are emitted as resolved plain text by the HTML
            // exporter, so there is no `\(…\)` needle to replace — and rendering
            // the command as SVG would be wrong. Leave it to the emitted text.
            if MarkdownEquationLabels.resolvedReference(latex: latex, numbers: referenceNumbers) != nil { continue }
            let isDisplay = ns.substring(with: span.openingMarkupRange).hasPrefix(#"\["#)
            guard let svg = MathJaxSVGRenderer.shared.svg(forLatex: latex, display: isDisplay).map(sanitizeInlineSVG)
            else { continue }
            let cssClass = isDisplay ? "math-block" : "math-inline"
            let openDelim = isDisplay ? #"\["# : #"\("#
            let closeDelim = isDisplay ? #"\]"# : #"\)"#
            let needle = #"<span class="math \#(cssClass)">\#(openDelim)\#(escapeHTML(latex))\#(closeDelim)</span>"#
            let replacement = #"<span class="math \#(cssClass)">\#(svg)</span>"#
            result = result.replacingOccurrences(of: needle, with: replacement)
        }
        // The CDN MathJax loader in <head> stays for browser-facing HTML as a
        // fallback for any expression that could not be inlined. Exports rendered in
        // an offline WebView remove it (see `MarkdownExportOfflineHTML`).
        return result
    }
}

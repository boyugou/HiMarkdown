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
        var replacements = OrderedReplacements()
        let definitions = MathDefinitions(in: parsed)
        func svg(_ latex: String, display: Bool, at location: Int) -> String? {
            MathJaxSVGRenderer.shared.svg(
                forLatex: latex,
                display: display,
                definitions: definitions.formulas(for: latex, at: location)
            ).map(safeSVG)
        }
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
            guard let svg = svg(latex, display: true, at: block.contentRange.location) else { continue }
            let replacement = #"<div class="math math-block">\#(svg)</div>"#
            for body in Set([raw, latex]) {
                let needle = #"<div class="math math-block">\[\#(escapeHTML(body))\]</div>"#
                replacements.add(needle, replacement)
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
            guard let svg = svg(stripped, display: true, at: block.contentRange.location) else { continue }
            let replacement = #"<div class="math math-block">\#(svg)</div>"#
            for body in Set([raw, stripped]) {
                let needle = #"<div class="math math-block">\[\#(escapeHTML(body))\]</div>"#
                replacements.add(needle, replacement)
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
            guard let svg = svg(latex, display: isDisplay, at: span.contentRange.location) else { continue }
            let cssClass = isDisplay ? "math-block" : "math-inline"
            let openDelim = isDisplay ? #"\["# : #"\("#
            let closeDelim = isDisplay ? #"\]"# : #"\)"#
            let needle = #"<span class="math \#(cssClass)">\#(openDelim)\#(escapeHTML(latex))\#(closeDelim)</span>"#
            let replacement = #"<span class="math \#(cssClass)">\#(svg)</span>"#
            replacements.add(needle, replacement)
        }
        // The CDN MathJax loader in <head> stays for browser-facing HTML as a
        // fallback for any expression that could not be inlined. Exports rendered in
        // an offline WebView remove it (see `MarkdownExportOfflineHTML`).
        return replacements.applied(to: html)
    }

    /// Sanitizing removes every style, because a formula can bring its own. Two
    /// lengths that MathJax puts on the outermost element belong to the layout:
    /// how far the formula reaches below the line of text, and the width that a
    /// formula and its number need. Only these come back, as plain numbers.
    private static func safeSVG(_ svg: String) -> String {
        let safe = sanitizeInlineSVG(svg)
        guard let tag = svg.firstMatch(of: /<svg\b[^>]*>/), let root = safe.range(of: "<svg") else { return safe }
        let lengths = tag.output.matches(of: /[\s";](vertical-align|min-width):\s*(-?[0-9.]+)ex/)
        guard !lengths.isEmpty else { return safe }
        let style = lengths.map { "\($0.1): \($0.2)ex" }.joined(separator: "; ")
        return safe.replacingCharacters(in: root, with: #"<svg style="\#(style)""#)
    }
}

/// Replacements for formulas that can occur several times in the page.
private struct OrderedReplacements {
    private var needles: [String] = []
    private var values: [String: [String]] = [:]

    mutating func add(_ needle: String, _ replacement: String) {
        if values[needle] == nil { needles.append(needle) }
        values[needle, default: []].append(replacement)
    }

    /// The same formula looks different where a command has been defined again
    /// in between. Only then does it matter which occurrence is which.
    func applied(to html: String) -> String {
        var result = html
        for needle in needles {
            guard let replacements = values[needle], let last = replacements.last else { continue }
            if replacements.contains(where: { $0 != last }) {
                var start = result.startIndex
                for replacement in replacements {
                    guard let range = result.range(of: needle, range: start..<result.endIndex) else { break }
                    let offset = result.utf8.distance(from: result.startIndex, to: range.lowerBound)
                    result.replaceSubrange(range, with: replacement)
                    start = result.utf8.index(result.startIndex, offsetBy: offset + replacement.utf8.count)
                }
            }
            result = result.replacingOccurrences(of: needle, with: last)
        }
        return result
    }
}

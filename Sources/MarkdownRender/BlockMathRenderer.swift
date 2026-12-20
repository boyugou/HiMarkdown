import MarkdownCore
import PlatformKit

/// Result of attempting to lay out a block-math body.
public enum BlockMathLayout {
    /// A cleanly laid-out drawing the caller can place via an attachment.
    case rendered(PlatformImage)
    /// The body contains a construct this renderer does not lay out cleanly;
    /// the caller should keep the existing centered-monospace styling.
    case fallback
}

/// Lays out a block-math LaTeX body into an `PlatformImage` using AppKit drawing,
/// reusing the inline-math symbol table for glyph and super/subscript
/// substitution.
///
/// Two render paths:
/// - Scalar bodies composed of symbols, `^`/`_` scripts, and stacked
///   `\frac{a}{b}` (numerator over denominator with a horizontal bar). Nested
///   fractions stack recursively.
/// - A body that is EXACTLY one supported grid environment (optionally wrapped
///   in whitespace): `matrix`, `pmatrix`, `bmatrix`, `Bmatrix`, `vmatrix`,
///   `Vmatrix`, or `cases`. Rows split on top-level `\\`, columns on top-level
///   `&`; each cell is rendered with the inline converter and laid out as a
///   grid with scaled delimiters (see `MathGridLayout`).
///
/// Anything the native paths do not draw cleanly (`\sqrt`, alignment points,
/// `array`/`gather`, nested environments, a body mixing an environment with
/// other top-level content, or any command not in the inline symbol table) is
/// rendered by `MathJaxSVGRenderer` instead, so the editor shows full LaTeX
/// rather than monospace source. Only a body MathJax produces no image for
/// (empty or whitespace) yields `.fallback`. The native paths are kept because
/// they avoid the JavaScriptCore cost for the common cases.
public enum BlockMathRenderer {
    /// Lays out `latex` natively when possible, otherwise via MathJax. Returns
    /// `.fallback` only when neither path yields an image. A body spanning
    /// multiple lines goes straight to MathJax: the native scalar/grid parsers
    /// assume a flat single-line run, whereas MathJax handles embedded newlines.
    public static func layout(latex: String, pointSize: CGFloat, color: PlatformColor) -> BlockMathLayout {
        let isMultiLine = (latex as NSString).rangeOfCharacter(from: .newlines).location != NSNotFound
        if !isMultiLine,
           case let .rendered(image) = nativeLayout(latex: latex, pointSize: pointSize, color: color) {
            return .rendered(image)
        }
        return mathJaxLayout(latex: latex, pointSize: pointSize, color: color)
    }

    /// Renders `latex` to an SVG image via the JavaScriptCore MathJax bundle.
    /// Confined to the main actor like the rest of block-math layout (the cell
    /// that calls `layout` is constructed under `MainActor.assumeIsolated`).
    private static func mathJaxLayout(latex: String, pointSize: CGFloat, color: PlatformColor) -> BlockMathLayout {
        // MathJax renders an empty body as a tiny blank box; keep the empty case
        // as monospace so a blank `$$ $$` does not show a stray attachment.
        guard !latex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .fallback }
        guard Thread.isMainThread else { return .fallback }
        let svg = MainActor.assumeIsolated {
            MathJaxSVGRenderer.shared.svg(forLatex: latex, display: true)
        }
        guard let svg, let image = MathJaxSVGImage.image(fromSVG: svg, pointSize: pointSize, color: color) else {
            return .fallback
        }
        return .rendered(image)
    }

    /// The native AppKit drawing path: scalar fraction/symbol/script runs and
    /// supported grid environments. Yields `.fallback` for anything else.
    private static func nativeLayout(latex: String, pointSize: CGFloat, color: PlatformColor) -> BlockMathLayout {
        let body = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return .fallback }

        if let environment = parseGridEnvironment(body) {
            return layoutGrid(environment, pointSize: pointSize, color: color)
        }

        guard canRenderScalar(body) else { return .fallback }
        guard let drawing = build(body: Array(body), pointSize: pointSize, color: color) else {
            return .fallback
        }
        let size = drawing.size
        guard size.width > 0, size.height > 0 else { return .fallback }

        let image = PlatformGraphics.image(size: size) { _ in
            drawImage(drawing, at: .zero)
        }
        return .rendered(image)
    }

    /// If `body` is exactly one supported `\begin{ENV}...\end{ENV}` (and nothing
    /// else at top level), parses it into a grid environment whose cells all
    /// pass the scalar renderability gate. Returns `nil` to force fallback when
    /// the body is not a lone supported environment, when the begin/end names
    /// disagree, or when any cell contains an unsupported construct.
    private static func parseGridEnvironment(_ body: String) -> MathGridLayout.Environment? {
        let beginToken = "\\begin{"
        guard body.hasPrefix(beginToken),
              let beginNameEnd = body.range(
                  of: "}",
                  range: body.index(body.startIndex, offsetBy: beginToken.count)..<body.endIndex
              )
        else { return nil }
        let nameStart = body.index(body.startIndex, offsetBy: beginToken.count)
        let name = String(body[nameStart..<beginNameEnd.lowerBound])
        guard let descriptor = MathGridLayout.descriptor(for: name) else { return nil }

        let endToken = "\\end{\(name)}"
        guard body.hasSuffix(endToken) else { return nil }
        // Reject mixed top-level content: any other `\begin`/`\end` is nesting
        // or a second environment, which this renderer does not lay out.
        let inner = String(body[beginNameEnd.upperBound..<body.index(body.endIndex, offsetBy: -endToken.count)])
        if inner.contains("\\begin") || inner.contains("\\end") { return nil }

        let rows = MathGridLayout.splitCells(inner)
        for row in rows {
            for cell in row where !cell.isEmpty {
                guard canRenderScalar(cell) else { return nil }
            }
        }
        return MathGridLayout.Environment(
            left: descriptor.left, right: descriptor.right,
            leftAligned: descriptor.leftAligned, rows: rows
        )
    }

    private static func layoutGrid(
        _ environment: MathGridLayout.Environment, pointSize: CGFloat, color: PlatformColor
    ) -> BlockMathLayout {
        guard let result = MathGridLayout.render(environment, pointSize: pointSize, color: color) else {
            return .fallback
        }
        let size = result.image.size
        guard size.width > 0, size.height > 0 else { return .fallback }
        // Wrap in the same extra flipped pass the scalar path applies in
        // `nativeLayout`, so a grid image carries the identical orientation
        // convention through the shared attachment pipeline (tint + cell draw).
        // Without it the grid was off by one flip — rows/glyphs upside-down.
        let wrapped = PlatformGraphics.image(size: size) { _ in
            drawImage(result.image, at: .zero)
        }
        return .rendered(wrapped)
    }

    /// Conservative gate for scalar (non-grid) content: rejects multi-row
    /// structure and any `\command` not understood as a symbol or `\frac`.
    /// Operates on the raw body so a single unknown token forces fallback.
    /// Reused per-cell to validate grid environment cells.
    public static func canRenderScalar(_ body: String) -> Bool {
        if body.contains("\\\\") || body.contains("&") { return false }
        if body.contains("\\begin") || body.contains("\\end") { return false }
        // A braced script group with its own nested script (`e^{-x^2}`) can't be
        // stacked by the per-character pass; route it to MathJax like inline math.
        if InlineMathRenderer.containsNestedScriptInGroup(body) { return false }

        let chars = Array(body)
        var index = 0
        while index < chars.count {
            guard chars[index] == "\\" else { index += 1; continue }
            index += 1
            if index < chars.count, chars[index] == " " { index += 1; continue }
            var name = ""
            while index < chars.count, chars[index].isLetter {
                name.append(chars[index])
                index += 1
            }
            if name.isEmpty {
                // Escaped non-letter such as `\{`; allow it.
                index += 1
                continue
            }
            if name == "frac" { continue }
            if name == "sqrt" { return false }
            if InlineMathSymbols.commands[name] == nil { return false }
        }
        return true
    }
}

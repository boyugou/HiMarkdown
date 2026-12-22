import Foundation

extension MarkdownParser {
    /// Inline math binds tighter than emphasis: a delimiter inside a `$…$` /
    /// `$$…$$` span is not a delimiter. The paired prose passes (emphasis
    /// family, highlight `==`, subscript `~`, superscript `^`) run before math
    /// is recognized, so one of their spans can pair a delimiter that actually
    /// sits inside math — producing a span that partially overlaps the math
    /// span without containing it (e.g. `$a*b$ c*d`, `$a^b$c^d`). Drop those
    /// so math wins; a math span legitimately nested inside such a span (full
    /// containment) is kept. Mirrors `removingSpansOverlappingCode`.
    func removingEmphasisOverlappingMathSpans(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        removingSpansOverlapping(
            tighter: { if case .inlineMath = $0 { return true } else { return false } },
            keepInterior: false,
            checks: { $0.isPairedProseEmphasis || $0 == .hardLineBreak || $0 == .escape },
            in: spans
        )
    }
}

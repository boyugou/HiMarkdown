import Foundation

extension MarkdownParser {
    /// CommonMark binds code spans tighter than emphasis: a delimiter that
    /// falls inside a code span is not a delimiter at all. The paired prose
    /// passes (emphasis family, highlight `==`, subscript `~`, superscript
    /// `^`) run before code spans are recognized, so one of their spans can be
    /// formed by pairing a delimiter that actually sits inside a code span —
    /// producing a span that partially overlaps the code span without
    /// containing it. Drop those so the code span wins (matching CommonMark).
    /// A code span legitimately nested inside such a span (`**a `b` c**`,
    /// full containment) is kept.
    ///
    /// Code is literal for every inline extension, including emoji and footnote references.
    func removingSpansOverlappingCode(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        removingSpansOverlapping(
            tighter: { if case .code = $0 { return true } else { return false } },
            keepInterior: false,
            checks: { $0 != .code },
            in: spans
        )
    }
}

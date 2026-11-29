import SwiftUI

struct OutlineSidebarRowTitleView: View, Equatable {
    let title: String
    let level: Int
    let isActive: Bool
    let number: String?
    let filterQuery: String
    let baseFontSize: Double

    var body: some View {
        Text(titleAttributedString())
            .lineLimit(OutlineSidebarPresentation.rowLineLimit)
            .truncationMode(.tail)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Outline row font sized off the editor's body font, so the outline
    /// scales with the document zoom rather than staying fixed at the
    /// system caption sizes. Deeper levels step down gently and floor at
    /// ~85% of the base so H4-H6 stay readable.
    private func font(for level: Int) -> Font {
        let base = CGFloat(baseFontSize) * 0.88
        let scale: CGFloat
        switch level {
        case 1: scale = 1.0
        case 2: scale = 0.96
        case 3: scale = 0.92
        case 4: scale = 0.9
        default: scale = 0.88
        }
        return .system(size: base * scale)
    }

    /// The row title with the active/regular base styling baked in, and - when a
    /// filter is active - the matched run emphasized (bold + accent) so the user
    /// sees exactly why the heading matched.
    private func titleAttributedString() -> AttributedString {
        let baseFont = font(for: level)
        var attributed = AttributedString(title)
        attributed.font = baseFont.weight(isActive ? .semibold : .regular)
        attributed.foregroundColor = isActive ? .accentColor : .primary

        if let matched = MarkdownOutline.matchRange(in: title, query: filterQuery),
           let lower = AttributedString.Index(matched.lowerBound, within: attributed),
           let upper = AttributedString.Index(matched.upperBound, within: attributed),
           lower < upper {
            attributed[lower..<upper].font = baseFont.weight(.bold)
            attributed[lower..<upper].foregroundColor = .accentColor
        }

        if let number, !number.isEmpty {
            var prefix = AttributedString("\(number)  ")
            prefix.font = baseFont.weight(isActive ? .semibold : .regular).monospacedDigit()
            prefix.foregroundColor = .secondary
            attributed.insert(prefix, at: attributed.startIndex)
        }
        return attributed
    }
}

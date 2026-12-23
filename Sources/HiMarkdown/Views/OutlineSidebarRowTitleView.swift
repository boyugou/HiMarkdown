import SwiftUI

struct OutlineSidebarRowTitleView: View, Equatable {
    let title: String
    let isActive: Bool
    let number: String?
    let filterQuery: String

    var body: some View {
        Text(titleAttributedString())
            .lineLimit(OutlineSidebarPresentation.rowLineLimit)
            .truncationMode(.tail)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The row title with the active/regular base styling baked in, and - when a
    /// filter is active - the matched run emphasized (bold + accent) so the user
    /// sees exactly why the heading matched.
    private func titleAttributedString() -> AttributedString {
        let baseFont = Font.system(size: 13)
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

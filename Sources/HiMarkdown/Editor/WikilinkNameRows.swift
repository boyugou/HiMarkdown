import AppKit
import EditorKit
import PlatformKit
import SwiftUI

/// The rows of the list: the name with the part that was typed, and the folder it is in.
struct WikilinkNameRows: View {
    static let cornerRadius = CornerRadius.control + margin
    /// The names stand exactly below the text that is written.
    static let textInset = margin + padding
    private static let margin = Spacing.xSmall
    private static let padding = Spacing.medium
    private static let rowHeight: CGFloat = 24
    private static let headingStep = Spacing.large
    private static let visibleRows = 9.5

    var suggestions: [MarkdownWikilinkSuggestion] = []
    var selection = 0
    var query = ""
    var choose: (Int) -> Void = { _ in }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(suggestions.indices, id: \.self, content: row)
                }
                .padding(Self.margin)
            }
            .scrollIndicators(suggestions.count > Int(Self.visibleRows) ? .automatic : .never)
            .onChange(of: selection) { proxy.scrollTo(selection) }
            .onChange(of: suggestions) { proxy.scrollTo(0) }
        }
    }

    private func row(_ index: Int) -> some View {
        let suggestion = suggestions[index], isSelected = index == selection
        return Button { choose(index) } label: {
            HStack(spacing: Spacing.large) {
                Text(title(of: suggestion)).truncationMode(.middle).layoutPriority(1)
                Spacer(minLength: 0)
                if !suggestion.folders.isEmpty {
                    Text(verbatim: suggestion.folders.joined(separator: " › "))
                        .font(.system(size: NSFont.smallSystemFontSize)).truncationMode(.head)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                }
            }
            .lineLimit(1)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.leading, CGFloat((suggestion.headingLevel ?? 1) - 1) * Self.headingStep)
            .padding(.horizontal, Self.padding)
            .frame(height: Self.rowHeight)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: CornerRadius.control)
                        .fill(Color(nsColor: .selectedContentBackgroundColor))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(([suggestion.title] + suggestion.folders).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func title(of suggestion: MarkdownWikilinkSuggestion) -> AttributedString {
        var title = AttributedString(suggestion.title)
        title.font = .system(size: NSFont.systemFontSize)
        let typed = query.split(separator: "/").last.map(String.init) ?? query
        if let match = MarkdownOutline.matchRange(in: suggestion.title, query: typed),
           let range = Range(match, in: title) {
            title[range].font = .system(size: NSFont.systemFontSize, weight: .semibold)
        }
        return title
    }

    /// As wide as the longest name with its folder, within limits.
    static func size(of suggestions: [MarkdownWikilinkSuggestion]) -> CGSize {
        let widest = suggestions.map(width(of:)).max() ?? 0
        let width = widest.rounded(.up) + 2 * textInset + 4
        let rows = min(CGFloat(suggestions.count), visibleRows)
        return CGSize(width: min(max(width, 220), 460), height: rowHeight * rows + 2 * margin)
    }

    private static func width(of suggestion: MarkdownWikilinkSuggestion) -> CGFloat {
        let indent = CGFloat((suggestion.headingLevel ?? 1) - 1) * headingStep
        let name = width(of: suggestion.title, in: .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold))
        let place = suggestion.folders.joined(separator: " › ")
        guard !place.isEmpty else { return indent + name }
        return indent + name + width(of: place, in: .systemFont(ofSize: NSFont.smallSystemFontSize)) + 24
    }

    private static func width(of text: String, in font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }
}

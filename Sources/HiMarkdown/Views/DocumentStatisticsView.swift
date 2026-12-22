import PlatformKit
import SwiftUI

/// Compact popover listing document statistics: words, characters with and
/// without spaces, sentences, paragraphs, lines, and estimated reading time.
struct DocumentStatisticsView: View {
    let statistics: DocumentStatistics

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Statistics"))
                .font(.headline)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.top, Spacing.xLarge)
                .padding(.bottom, Spacing.medium)

            Grid(
                alignment: .leadingFirstTextBaseline,
                horizontalSpacing: Spacing.xxLarge,
                verticalSpacing: Spacing.small
            ) {
                row(L("Words"), "\(statistics.words)")
                row(L("Characters"), "\(statistics.charactersExcludingSpaces)")
                row(L("Characters with spaces"), "\(statistics.charactersIncludingSpaces)")
                row(L("Sentences"), "\(statistics.sentences)")
                row(L("Paragraphs"), "\(statistics.paragraphs)")
                row(L("Lines"), "\(statistics.lines)")
                row(L("Reading time"), readingTimeText)
            }
            .padding(.horizontal, Spacing.xLarge)
            .padding(.bottom, Spacing.xLarge)
        }
        .frame(minWidth: 240)
    }

    private var readingTimeText: String {
        let text = statistics.readingTime.displayText
        return text.isEmpty ? "—" : text
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.leading)
            Text(value)
                .monospacedDigit()
                .gridColumnAlignment(.trailing)
        }
    }
}

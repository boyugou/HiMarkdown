import SwiftUI

/// Compact popover listing document statistics: words, characters with and
/// without spaces, sentences, paragraphs, lines, and estimated reading time.
struct DocumentStatisticsView: View {
    let statistics: DocumentStatistics

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Statistics"))
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 6) {
                row(L("Words"), "\(statistics.words)")
                row(L("Characters"), "\(statistics.charactersExcludingSpaces)")
                row(L("Characters with spaces"), "\(statistics.charactersIncludingSpaces)")
                row(L("Sentences"), "\(statistics.sentences)")
                row(L("Paragraphs"), "\(statistics.paragraphs)")
                row(L("Lines"), "\(statistics.lines)")
                row(L("Reading time"), readingTimeText)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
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

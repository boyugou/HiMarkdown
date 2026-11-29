import SwiftUI
import EditorKit

/// A grouped read-out of the open document's statistics (words, characters,
/// structure, and an estimated reading time), presented as a sheet from the
/// editor's options menu. The counting is the shared `DocumentStatistics` the
/// macOS app uses, so the two platforms agree.
struct DocumentStatisticsView: View {
    let statistics: DocumentStatistics
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row(L("Words"), statistics.words)
                    row(L("Characters"), statistics.characters)
                    row(L("Characters (no spaces)"), statistics.charactersExcludingSpaces)
                }
                Section {
                    row(L("Sentences"), statistics.sentences)
                    row(L("Paragraphs"), statistics.paragraphs)
                    row(L("Lines"), statistics.lines)
                }
                Section {
                    HStack {
                        Label(L("Reading Time"), systemImage: "clock")
                        Spacer()
                        Text(readingTime).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            .navigationTitle(L("Statistics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { onDone() }
                }
            }
        }
    }

    private func row(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value.formatted()).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private var readingTime: String {
        let minutes = statistics.readingTime.minutes
        guard minutes > 0 else { return L("Under a minute") }
        return String(format: NSLocalizedString("%d min read", comment: "reading time"), minutes)
    }
}

import Foundation

struct EditorToolbarPresentation: Equatable {
    let title: String
    let showsUnsavedChangesIndicator: Bool
    let statusLine: String
    let statusHelp: String
    let accessibilityLabel: String

    /// - Parameter statistics: see `EditorStatusSummary.init` — per-keystroke
    ///   callers pass the debounced value; nil falls back to the synchronous
    ///   cached computation for one-shot reads.
    init(
        document: MarkdownDocument,
        statistics: DocumentStatistics? = nil
    ) {
        let statistics = statistics ?? document.statistics
        let status = EditorStatusSummary(document: document, statistics: statistics)
        title = document.displayedTitle
        showsUnsavedChangesIndicator = document.isDirty
        statusLine = status.line
        statusHelp = status.help ?? status.line
        accessibilityLabel = Self.accessibilityLabel(
            for: document,
            statistics: statistics
        )
    }

    private static func accessibilityLabel(
        for document: MarkdownDocument,
        statistics: DocumentStatistics
    ) -> String {
        let saveState = document.isDirty ? L("edited") : L("saved")
        let wordCount = localizedCount(statistics.words, singular: "word", plural: "words")
        let characterCount = localizedCount(statistics.characters, singular: "character", plural: "characters")
        let readingTimeText = statistics.readingTime.displayText
        let location: String

        if document.isAutosavedUntitled {
            location = L("autosaved locally")
        } else if let fileURL = document.fileURL {
            location = String(format: L("stored at %@"), fileURL.path(percentEncoded: false))
        } else {
            location = L("not saved yet")
        }

        let countSegments = [wordCount, characterCount] + (readingTimeText.isEmpty ? [] : [readingTimeText])
        return "\(document.displayedTitle), \(saveState), \(countSegments.joined(separator: ", ")), \(location)"
    }

    private static func localizedCount(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(L(count == 1 ? singular : plural))"
    }
}

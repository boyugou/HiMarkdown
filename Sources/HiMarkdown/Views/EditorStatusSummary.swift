import Foundation

struct EditorStatusSummary: Equatable {
    let line: String
    let help: String?

    /// - Parameter statistics: the counts to display. Per-keystroke callers
    ///   pass the debounced value `EditorWorkspaceView` publishes; nil falls
    ///   back to the document's synchronous (cached, but full-parse-on-miss)
    ///   computation, which is only acceptable for one-shot reads.
    init(document: MarkdownDocument, statistics: DocumentStatistics? = nil) {
        let saveState = document.isDirty ? L("Edited") : L("Saved")
        let statistics = statistics ?? document.statistics
        var countSegments = [
            Self.localizedCount(statistics.words, singular: "word", plural: "words"),
            Self.localizedCount(statistics.characters, singular: "character", plural: "characters")
        ]
        let readingTimeText = statistics.readingTime.displayText
        if !readingTimeText.isEmpty {
            countSegments.append(readingTimeText)
        }
        let counts = countSegments.joined(separator: " · ")

        if document.isAutosavedUntitled {
            line = "\(saveState) · \(counts) · \(L("Autosaved locally"))"
            help = L("This untitled document is being protected by local autosave until you choose Save.")
            return
        }

        guard let fileURL = document.fileURL else {
            line = "\(saveState) · \(counts) · \(L("Unsaved"))"
            help = L("Not saved yet")
            return
        }

        let fullPath = fileURL.path(percentEncoded: false)
        line = "\(saveState) · \(counts) · \(Self.displayPath(for: fileURL))"
        help = fullPath
    }

    private static func displayPath(for fileURL: URL, maximumLength: Int = 48) -> String {
        let abbreviatedPath = (fileURL.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
        guard abbreviatedPath.count > maximumLength else {
            return abbreviatedPath
        }

        let parent = fileURL.deletingLastPathComponent().lastPathComponent
        let fileName = fileURL.lastPathComponent

        guard !parent.isEmpty else {
            return "…/\(fileName)"
        }

        return "…/\(parent)/\(fileName)"
    }

    private static func localizedCount(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(L(count == 1 ? singular : plural))"
    }
}

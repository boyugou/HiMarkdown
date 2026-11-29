import Foundation

struct EditorToolbarPresentation: Equatable {
    let title: String
    let showsUnsavedChangesIndicator: Bool
    let showsExternalChangeWarning: Bool
    let statusLine: String
    let statusHelp: String
    let externalChangeHelp: String
    let externalChangeSaveAsTitle: String
    let externalChangeRevertTitle: String
    let externalChangeAccessibilityLabel: String
    let externalChangeRevertHelp: String
    let externalChangeRevertAccessibilityLabel: String
    let accessibilityLabel: String

    /// - Parameter statistics: see `EditorStatusSummary.init` — per-keystroke
    ///   callers pass the debounced value; nil falls back to the synchronous
    ///   cached computation for one-shot reads.
    init(
        document: MarkdownDocument,
        externalChangeWarning: ExternalChangeWarning? = nil,
        statistics: DocumentStatistics? = nil
    ) {
        let statistics = statistics ?? document.statistics
        let status = EditorStatusSummary(document: document, statistics: statistics)
        let externalChange = ExternalChangeToolbarStatus(warning: externalChangeWarning)
        title = document.displayedTitle
        showsUnsavedChangesIndicator = document.isDirty
        showsExternalChangeWarning = externalChangeWarning != nil
        externalChangeHelp = externalChange.help
        externalChangeSaveAsTitle = L("Save As…")
        externalChangeRevertTitle = externalChange.revertTitle
        externalChangeAccessibilityLabel = externalChange.iconAccessibilityLabel
        externalChangeRevertHelp = externalChange.revertHelp
        externalChangeRevertAccessibilityLabel = externalChange.revertAccessibilityLabel
        statusLine = externalChangeWarning == nil ? status.line : "\(externalChange.statusPrefix) · \(status.line)"
        statusHelp = externalChangeWarning == nil ? (status.help ?? status.line) : externalChangeHelp
        accessibilityLabel = Self.accessibilityLabel(
            for: document,
            externalChange: externalChange,
            statistics: statistics
        )
    }

    private static func accessibilityLabel(
        for document: MarkdownDocument,
        externalChange: ExternalChangeToolbarStatus,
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

        let prefix = externalChange.hasWarning
            ? "\(document.displayedTitle), \(externalChange.accessibilityPrefix), "
            : "\(document.displayedTitle), "
        let countSegments = [wordCount, characterCount] + (readingTimeText.isEmpty ? [] : [readingTimeText])
        return "\(prefix)\(saveState), \(countSegments.joined(separator: ", ")), \(location)"
    }

    private static func localizedCount(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(L(count == 1 ? singular : plural))"
    }
}

private struct ExternalChangeToolbarStatus {
    let hasWarning: Bool
    let statusPrefix: String
    let accessibilityPrefix: String
    let iconAccessibilityLabel: String
    let help: String
    let revertTitle: String
    let revertHelp: String
    let revertAccessibilityLabel: String

    init(warning: ExternalChangeWarning?) {
        guard let warning else {
            hasWarning = false
            statusPrefix = ""
            accessibilityPrefix = ""
            iconAccessibilityLabel = ""
            help = ""
            revertTitle = L("Revert")
            revertHelp = L("Reload the version currently on disk.")
            revertAccessibilityLabel = L("Revert to the disk version")
            return
        }

        hasWarning = true
        revertTitle = L("Revert")

        if warning.fingerprint.exists {
            statusPrefix = L("Changed on disk")
            accessibilityPrefix = L("changed on disk")
            iconAccessibilityLabel = L("Changed on disk")
            help = L("This file changed on disk. Use Save As to keep local edits, or Revert to Saved to reload the disk version.")
            revertHelp = L("Reload the version currently on disk.")
            revertAccessibilityLabel = L("Revert to the disk version")
        } else {
            statusPrefix = L("Deleted on disk")
            accessibilityPrefix = L("deleted on disk")
            iconAccessibilityLabel = L("Deleted on disk")
            help = L("This file was deleted on disk. Use Save As to keep this document in a new Markdown file, or Revert to Saved to discard the local document state.")
            revertHelp = L("Discard the local document state for the deleted file.")
            revertAccessibilityLabel = L("Discard local state for the deleted file")
        }
    }
}

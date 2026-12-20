import AppKit

struct DocumentRevertPromptPresentation: Equatable {
    let message: String
    let informativeText: String
    let confirmButtonTitle: String
    let cancelButtonTitle: String
    let alertStyle: NSAlert.Style

    init(document: MarkdownDocument, fileExists: Bool = true) {
        if document.fileURL != nil, !fileExists {
            message = String(format: L("Discard local state for %@?"), document.displayName)
            informativeText =
                L(
                    "The original file was deleted on disk. Hi Markdown will discard this local document state and return to a new untitled document."
                )
            confirmButtonTitle = L("Discard")
            cancelButtonTitle = L("Cancel")
            alertStyle = .warning
            return
        }

        message = String(format: L("Revert %@ to the last saved version?"), document.displayName)
        if let fileURL = document.fileURL {
            informativeText = String(
                format: L("Hi Markdown will discard your current edits and reload %@ from disk."),
                fileURL.path(percentEncoded: false)
            )
        } else {
            informativeText = L("Your current unsaved changes will be discarded.")
        }
        confirmButtonTitle = L("Revert")
        cancelButtonTitle = L("Cancel")
        alertStyle = .warning
    }
}

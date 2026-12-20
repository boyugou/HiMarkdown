import AppKit

struct UnsavedChangesPromptPresentation: Equatable {
    let message: String
    let informativeText: String
    let saveButtonTitle: String
    let discardButtonTitle: String
    let cancelButtonTitle: String
    let alertStyle: NSAlert.Style

    init(document: MarkdownDocument) {
        message = String(format: L("Save changes to %@ before closing?"), document.displayName)
        if document.isAutosavedUntitled {
            informativeText =
                L(
                    "This untitled document is only protected by local autosave. Choose Save to keep it as a Markdown file, or discard it to remove the draft."
                )
        } else if let fileURL = document.fileURL {
            informativeText = String(
                format: L("If you don't save, your changes to %@ will be permanently discarded."),
                fileURL.path(percentEncoded: false)
            )
        } else {
            informativeText = L("If you don't save, your changes will be permanently discarded.")
        }
        saveButtonTitle = L("Save")
        discardButtonTitle = L("Discard Changes")
        cancelButtonTitle = L("Cancel")
        alertStyle = .warning
    }
}

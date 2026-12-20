import AppKit
import SwiftUI

extension ContentView {
    /// Prompts for a text encoding and re-reads the current file's bytes with
    /// it, replacing the document text. Used when a file is not UTF-8 (legacy
    /// Western, Chinese, Japanese, Korean encodings) and opened as garbled or
    /// failed text. Encodings are chosen explicitly because heuristic detection
    /// of legacy encodings is unreliable.
    func reopenActiveDocumentWithChosenEncoding() {
        guard let url = document.fileURL else {
            AlertPresenter.presentMessage(
                title: L("Save the document first"),
                informativeText: L(
                    "Reopen with Encoding re-reads the file on disk, so the document must be saved to a file before it can be reopened in another encoding."
                )
            )
            return
        }
        guard let encoding = promptForEncoding() else { return }
        // Re-reading replaces the buffer with the file's bytes, so unsaved edits would
        // vanish; ask first, exactly as Revert to Saved does.
        if document.isDirty, !documentRevertPrompt.shouldRevert(document) { return }
        do {
            let data = try documentAccessService.readData(at: url)
            guard let text = encoding.decode(data) else {
                AlertPresenter.presentMessage(
                    title: L("Could not decode the file"),
                    informativeText: String(
                        format: L("The file's bytes are not valid %@. Try a different encoding."),
                        encoding.displayName
                    )
                )
                return
            }
            var reopened = document
            let modificationDate = (try? FileManager.default
                .attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
            reopened.applyManualEncodingReopen(text, fileModificationDate: modificationDate)
            document = reopened
            externalChangeWarningState.clear(for: reopened)
        } catch {
            AlertPresenter.presentError(error, messageOverride: L("Could not read the file"))
        }
    }

    /// Modal encoding picker (a popup in an alert). Returns the chosen encoding
    /// or `nil` if cancelled.
    private func promptForEncoding() -> ManualTextEncoding? {
        let alert = NSAlert()
        alert.messageText = L("Reopen with Encoding")
        alert.informativeText = L("Choose the text encoding to re-read this file's bytes.")
        alert.addButton(withTitle: L("Reopen"))
        alert.addButton(withTitle: L("Cancel"))

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 25))
        popup.addItems(withTitles: ManualTextEncoding.allCases.map(\.displayName))
        alert.accessoryView = popup

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let index = popup.indexOfSelectedItem
        guard ManualTextEncoding.allCases.indices.contains(index) else { return nil }
        return ManualTextEncoding.allCases[index]
    }
}

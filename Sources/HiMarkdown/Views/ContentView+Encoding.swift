import AppKit
import SwiftUI

extension ContentView {
    func reopenActiveDocumentWithChosenEncoding() {
        reloadActiveDocument { current in
            guard current.fileURL != nil else {
                AlertPresenter.presentMessage(
                    title: L("Save the document first"),
                    informativeText: L(
                        "Reopen with Encoding re-reads the file on disk, so the document must be saved to a file before it can be reopened in another encoding."
                    )
                )
                return nil
            }
            guard let encoding = prompts.chooseEncoding(), document == current else { return nil }
            do {
                guard let reopened = try documentAccessService.reopen(current, as: encoding) else {
                    AlertPresenter.presentMessage(
                        title: L("Could not decode the file"),
                        informativeText: String(
                            format: L("The file's bytes are not valid %@. Try a different encoding."),
                            encoding.displayName
                        )
                    )
                    return nil
                }
                guard document == current,
                      !current.isDirty || prompts.confirmReopen(current, encoding) else { return nil }
                return reopened
            } catch {
                prompts.report(error, L("Could not read the file"))
                return nil
            }
        }
    }
}

extension DocumentPrompts {
    static func confirmReopening(_ document: MarkdownDocument, as encoding: ManualTextEncoding) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Reopen with Encoding")
        alert.informativeText = "\(document.displayName) · \(encoding.displayName)\n\n"
            + L("Your current unsaved changes will be discarded.")
        alert.addButton(withTitle: L("Discard Changes")).hasDestructiveAction = true
        alert.addButton(withTitle: L("Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Modal encoding picker (a popup in an alert). Returns the chosen encoding
    /// or `nil` if cancelled.
    static func promptForEncoding() -> ManualTextEncoding? {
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

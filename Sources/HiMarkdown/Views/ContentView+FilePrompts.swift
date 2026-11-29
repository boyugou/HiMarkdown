import AppKit

extension ContentView {
    /// Prompts for a new file name with a modal text-field alert, pre-filled
    /// with `currentName` (base name selected). Returns the entered name, or
    /// `nil` if cancelled or left empty.
    func promptForFileName(currentName: String) -> String? {
        let alert = NSAlert()
        alert.messageText = L("Rename")
        alert.informativeText = String(format: L("Enter a new name for “%@”."), currentName)
        alert.addButton(withTitle: L("Rename"))
        alert.addButton(withTitle: L("Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = currentName
        // Select the base name (excluding the extension) for quick retyping.
        let baseLength = (currentName as NSString).deletingPathExtension.count
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: baseLength)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let entered = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return entered.isEmpty ? nil : entered
    }

    /// Asks the user to confirm moving `url` to the Trash. Returns `true` to
    /// proceed.
    func confirmMoveToTrash(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(format: L("Move “%@” to the Trash?"), url.lastPathComponent)
        alert.informativeText = L("You can restore it from the Trash.")
        alert.addButton(withTitle: L("Move to Trash"))
        alert.addButton(withTitle: L("Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A failed sidebar file operation, each carrying its own complete
    /// localizable sentence — composing a raw English verb phrase into a
    /// format string broke word order for translation.
    enum FileOperationFailure {
        case createFile, createFolder, rename, duplicate, moveToTrash

        func message(for url: URL) -> String {
            let name = url.lastPathComponent
            switch self {
            case .createFile: return String(format: L("Could not create a file in “%@”."), name)
            case .createFolder: return String(format: L("Could not create a folder in “%@”."), name)
            case .rename: return String(format: L("Could not rename “%@”."), name)
            case .duplicate: return String(format: L("Could not duplicate “%@”."), name)
            case .moveToTrash: return String(format: L("Could not move “%@” to the Trash."), name)
            }
        }
    }

    /// Shows a modal alert describing a failed file operation.
    func presentFileOperationFailure(_ operation: FileOperationFailure, url: URL, error: Error) {
        AlertPresenter.presentError(error, messageOverride: operation.message(for: url))
    }
}

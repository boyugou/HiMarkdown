import AppKit

/// What a document window asks a person, and what it tells them about files.
/// Tests give the answers themselves.
@MainActor
struct DocumentPrompts {
    var unsavedChanges = UnsavedChangesPrompt()
    var saveLocation = SaveDocumentPanelPresenter()
    var newName: @MainActor (_ current: String) -> String? = Self.askForName
    var movesToTrash: @MainActor (URL) -> Bool = Self.confirmMoveToTrash
    var report: @MainActor (Error, _ message: String) -> Void = {
        AlertPresenter.presentError($0, messageOverride: $1)
    }

    var reportOpenElsewhere: @MainActor (_ fileName: String) -> Void = Self.presentOpenElsewhere

    /// The current name is selected without its extension. Returns nil if the
    /// person cancels or leaves the field empty.
    private static func askForName(current: String) -> String? {
        let alert = NSAlert()
        alert.messageText = L("Rename")
        alert.informativeText = String(format: L("Enter a new name for “%@”."), current)
        alert.addButton(withTitle: L("Rename"))
        alert.addButton(withTitle: L("Cancel"))
        let field = FileNameField(name: current)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let entered = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return entered.isEmpty ? nil : entered
    }

    private static func confirmMoveToTrash(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(format: L("Move “%@” to the Trash?"), url.lastPathComponent)
        alert.informativeText = L("You can restore it from the Trash.")
        alert.addButton(withTitle: L("Move to Trash"))
        alert.addButton(withTitle: L("Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func presentOpenElsewhere(fileName: String) {
        AlertPresenter.presentMessage(
            title: String(format: L("“%@” is open in another tab or window."), fileName),
            informativeText: L("Close it there first, or choose another name or folder.")
        )
    }
}

/// Selects the name without its extension when it gets the keyboard, as the
/// Finder does.
final class FileNameField: NSTextField {
    init(name: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        stringValue = name
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        let name = (stringValue as NSString).deletingPathExtension as NSString
        currentEditor()?.selectedRange = NSRange(location: 0, length: name.length)
        return true
    }
}

extension ContentView {
    /// A failed file operation, each carrying its own complete localizable
    /// sentence — composing a raw English verb phrase into a format string
    /// broke word order for translation.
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

    func presentFileOperationFailure(_ operation: FileOperationFailure, url: URL, error: Error) {
        if case WorkspaceFileMutation.MutationError.destinationExists(let taken) = error,
           documentWindows.owner(of: taken) != nil {
            // Its file can be gone, so "already exists" would lead nowhere.
            prompts.reportOpenElsewhere(taken.lastPathComponent)
        } else {
            prompts.report(error, operation.message(for: url))
        }
    }
}

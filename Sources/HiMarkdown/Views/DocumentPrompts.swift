import AppKit
import UniformTypeIdentifiers

/// What a document window asks a person, and what it tells them about files.
/// Tests give the answers themselves.
@MainActor
struct DocumentPrompts {
    var unsavedChanges = UnsavedChangesPrompt()
    var chooseEncoding: @MainActor () -> ManualTextEncoding? = Self.promptForEncoding
    var confirmReopen: @MainActor (MarkdownDocument, ManualTextEncoding) -> Bool = Self.confirmReopening
    var saveLocation = SaveDocumentPanelPresenter()
    var newName: @MainActor (_ current: String) -> String? = Self.askForName
    var newFolder: @MainActor (_ current: URL) -> URL? = Self.askForFolder
    /// Asks where a renamed file goes, which includes the permission to put it
    /// there; see `DocumentFileMover`.
    var confirmedPlace: @MainActor (URL) -> URL? = Self.confirmPlace
    /// Only a disk without a Trash justifies this question.
    var deletesForGood: @MainActor (URL) -> Bool = Self.confirmDeletion
    var updatesLinks: @MainActor (LinksQuestion) -> LinksAnswer = Self.askAboutLinks
    var report: @MainActor (Error, _ message: String) -> Void = {
        AlertPresenter.presentError($0, messageOverride: $1)
    }

    var reportOpenElsewhere: @MainActor (_ fileName: String) -> Void = Self.presentOpenElsewhere

    /// Whether documents in the open folder get new links to what has moved.
    struct LinksQuestion {
        /// What has moved.
        let names: [String]
        /// How many documents link to it.
        let documents: Int
        let folder: String
    }

    struct LinksAnswer {
        let updates: Bool
        var isForever = false
    }

    private static func askAboutLinks(_ question: LinksQuestion) -> LinksAnswer {
        let alert = NSAlert()
        alert.messageText = question.names.count == 1
            ? String(format: L("Update the links to “%@”?"), question.names[0])
            : L("Update the links to the moved files?")
        alert.informativeText = String(
            format: question.documents == 1
                ? L("%1$d document in “%2$@” has links to update.")
                : L("%1$d documents in “%2$@” have links to update."),
            question.documents, question.folder
        )
        alert.addButton(withTitle: L("Update Links"))
        alert.addButton(withTitle: L("Don’t Update"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Don’t ask again")
        let updates = alert.runModal() == .alertFirstButtonReturn
        return LinksAnswer(updates: updates, isForever: alert.suppressionButton?.state == .on)
    }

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

    private static func askForFolder(startingAt current: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.title = L("Move To…")
        panel.message = L("Choose the folder for this file.")
        panel.prompt = L("Move")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = current
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func confirmPlace(_ place: URL) -> URL? {
        let panel = NSSavePanel()
        panel.title = L("Rename")
        panel.message = L("macOS lets Hi Markdown rename this file after you confirm its new place here.")
        panel.prompt = L("Rename")
        panel.directoryURL = place.deletingLastPathComponent()
        panel.nameFieldStringValue = place.lastPathComponent
        // Without its extension the file would no longer be a document.
        if let type = UTType(filenameExtension: place.pathExtension) { panel.allowedContentTypes = [type] }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func confirmDeletion(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(format: L("Delete “%@” permanently?"), url.lastPathComponent)
        alert.informativeText = L("This disk has no Trash, so you can’t undo this.")
        alert.addButton(withTitle: L("Delete")).hasDestructiveAction = true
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
        case createFile, createFolder, rename, move, duplicate, moveToTrash, putBack, delete

        func message(for url: URL) -> String {
            let name = url.lastPathComponent
            switch self {
            case .createFile: return String(format: L("Could not create a file in “%@”."), name)
            case .createFolder: return String(format: L("Could not create a folder in “%@”."), name)
            case .rename: return String(format: L("Could not rename “%@”."), name)
            case .move: return String(format: L("Could not move “%@”."), name)
            case .duplicate: return String(format: L("Could not duplicate “%@”."), name)
            case .moveToTrash: return String(format: L("Could not move “%@” to the Trash."), name)
            case .putBack: return String(format: L("Could not put “%@” back. It is still in the Trash."), name)
            case .delete: return String(format: L("Could not delete “%@”."), name)
            }
        }
    }

    func presentFileOperationFailure(_ operation: FileOperationFailure, url: URL, error: Error) {
        if error is MovedDocumentLinks.Missed {
            prompts.report(error, L("Some links could not be updated."))
        } else if operation != .putBack,
                  case WorkspaceFileMutation.MutationError.destinationExists(let taken) = error,
                  documentWindows.owner(of: taken) != nil {
            // Its file can be gone, so "already exists" would lead nowhere.
            prompts.reportOpenElsewhere(taken.lastPathComponent)
        } else {
            prompts.report(error, operation.message(for: url))
        }
    }
}

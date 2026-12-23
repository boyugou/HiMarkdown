import UIKit

/// Hardware-keyboard shortcuts for the file browser, so an iPad with a keyboard
/// drives My Files like the Mac: new document, new folder, open, and find.
/// The titles surface in the Command-hold shortcut HUD. Editor shortcuts live on
/// the text view, which is nearer the responder chain when editing, so these
/// only fire while the browser itself holds focus.
extension MyFilesViewController {
    override var keyCommands: [UIKeyCommand]? {
        var commands: [UIKeyCommand] = []
        func add(_ title: String, _ input: String, _ flags: UIKeyModifierFlags, _ action: Selector) {
            commands.append(UIKeyCommand(
                title: NSLocalizedString(title, comment: ""),
                action: action, input: input, modifierFlags: flags
            ))
        }
        add("New Document", "n", .command, #selector(newDocumentCommand))
        add("New Folder", "n", [.command, .shift], #selector(newFolderCommand))
        add("Open from Files…", "o", .command, #selector(openCommand))
        add("Find", "f", .command, #selector(findCommand))
        return commands
    }

    @objc private func newDocumentCommand() { createDocument() }
    @objc private func newFolderCommand() { promptNewFolder() }
    @objc private func openCommand() { openFromFiles() }
    @objc private func findCommand() { navigationItem.searchController?.searchBar.becomeFirstResponder() }
}

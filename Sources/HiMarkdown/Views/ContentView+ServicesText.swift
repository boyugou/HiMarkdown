import SwiftUI

extension ContentView {
    /// Creates a new, dirty (unsaved) tab from text handed in via the macOS
    /// Services menu ("New Markdown Document from Selection") — shared by the
    /// warm-delivery notification handler and the cold-launch drain, so both
    /// build the document identically.
    func createDocument(fromServicesText text: String) {
        workspace.addNew(MarkdownDocument(
            displayName: "Untitled.md",
            text: text,
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        ))
    }
}

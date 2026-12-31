import Foundation

/// What a person can do in the sidebar.
@MainActor
struct SidebarActions {
    var showDocument: (UUID) -> Void = { _ in }
    var closeDocument: (UUID) -> Void = { _ in }
    var openDocumentInNewWindow: (UUID) -> Void = { _ in }
    var newDocument: () -> Void = {}
    /// Return hands off the keyboard once the chosen document is ready.
    /// Other ways of opening files keep the sidebar's usual focus behavior.
    var openFiles: ([URL], _ focusIf: (@MainActor () -> Bool)?) -> Void = { _, _ in }
    var openFileInNewWindow: (URL) -> Void = { _ in }
    var newFile: (_ directory: URL) -> Void = { _ in }
    var newFolder: (_ directory: URL) -> Void = { _ in }
    var rename: (URL) -> Void = { _ in }
    var duplicate: (URL) -> Void = { _ in }
    var move: ([URL], _ directory: URL) -> Void = { _, _ in }
    var undo: () -> Void = {}
    var redo: () -> Void = {}
    var moveToTrash: (URL) -> Void = { _ in }
    var revealInFinder: (URL) -> Void = { _ in }
    var copyPath: (URL) -> Void = { _ in }
    var openFolder: () -> Void = {}
    var openRecentFolder: (URL) -> Void = { _ in }
    var closeFolder: () -> Void = {}
    var sortChanged: () -> Void = {}
    var focusEditor: () -> Void = {}
}

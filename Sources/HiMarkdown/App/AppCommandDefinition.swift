import AppKit
import SwiftUI

@MainActor
struct AppCommandDefinition: Identifiable {
    enum Kind: Equatable {
        case notification
        case heading
        case textFinder
        case responderAction
    }

    enum Availability: Equatable {
        case always
        case workspaceFolder
        case editableEditor
        case inlineFormatting
        case openDocument
        case tableContext
        case taskContext
        case codeBlockContext
        case documentFile
        case recentlyClosedDocument
        case closeableDocument
        case revertableDocument
        case saveableDocuments
        case multipleDocuments
    }

    let id: String
    let title: String
    let kind: Kind
    let availability: Availability
    let notificationName: Notification.Name?
    let payload: AnyHashable?
    let finderAction: NSTextFinder.Action?
    let responderActionSelectorName: String?
    let shortcut: AppCommandShortcut?
    let behaviorPreferenceTarget: EditorBehaviorPreferenceToggle.Target?
    let helpDescription: String?
    /// The formatting this command applies, when it depends on where the caret is.
    var format: MarkdownFormatCommand?

    func isEnabled(
        workspaceFolderAvailable: Bool,
        editableEditorAvailable: Bool = false,
        tableCellEditorAvailable: Bool = false,
        documentOpen: Bool = false,
        tableContextAvailable: Bool = false,
        taskContextAvailable: Bool = false,
        codeBlockContextAvailable: Bool = false,
        formatAvailability: MarkdownFormatAvailability? = nil,
        documentFileAvailable: Bool = false,
        recentlyClosedDocumentAvailable: Bool = false,
        closeableDocumentAvailable: Bool = false,
        revertableDocumentAvailable: Bool = false,
        saveableDocumentsAvailable: Bool = false,
        multipleDocumentsAvailable: Bool = false
    ) -> Bool {
        // A cell being edited is its own text, wherever the document's caret is.
        if let format, !tableCellEditorAvailable, formatAvailability?.allows(format) == false { return false }
        switch availability {
        case .always:
            return true
        case .workspaceFolder:
            return workspaceFolderAvailable
        case .inlineFormatting:
            return editableEditorAvailable || tableCellEditorAvailable
        case .editableEditor:
            return editableEditorAvailable
        case .openDocument:
            return documentOpen
        case .tableContext:
            return tableContextAvailable
        case .taskContext:
            return taskContextAvailable
        case .codeBlockContext:
            return codeBlockContextAvailable
        case .documentFile:
            return documentFileAvailable
        case .recentlyClosedDocument:
            return recentlyClosedDocumentAvailable
        case .closeableDocument:
            return closeableDocumentAvailable
        case .revertableDocument:
            return revertableDocumentAvailable
        case .saveableDocuments:
            return saveableDocumentsAvailable
        case .multipleDocuments:
            return multipleDocumentsAvailable
        }
    }

    static func notification(
        id: String,
        title: String,
        name: Notification.Name,
        payload: AnyHashable? = nil,
        shortcut: AppCommandShortcut? = nil,
        availability: Availability = .always,
        helpDescription: String? = nil,
        format: MarkdownFormatCommand? = nil
    ) -> AppCommandDefinition {
        AppCommandDefinition(
            id: id,
            title: title,
            kind: .notification,
            availability: availability,
            notificationName: name,
            payload: payload,
            finderAction: nil,
            responderActionSelectorName: nil,
            shortcut: shortcut,
            behaviorPreferenceTarget: nil,
            helpDescription: helpDescription,
            format: format
        )
    }

    static func behaviorMode(
        id: String,
        title: String,
        target: EditorBehaviorPreferenceToggle.Target,
        shortcut: AppCommandShortcut? = nil,
        helpDescription: String? = nil
    ) -> AppCommandDefinition {
        // Behavior-mode commands render as @AppStorage-bound toggles (see
        // HiMarkdownCommands.modeBinding), so they never post a notification —
        // notificationName stays nil.
        AppCommandDefinition(
            id: id,
            title: title,
            kind: .notification,
            availability: .always,
            notificationName: nil,
            payload: nil,
            finderAction: nil,
            responderActionSelectorName: nil,
            shortcut: shortcut,
            behaviorPreferenceTarget: target,
            helpDescription: helpDescription
        )
    }

    static func textFinder(
        id: String,
        title: String,
        action: NSTextFinder.Action,
        shortcut: AppCommandShortcut? = nil,
        availability: Availability = .editableEditor,
        helpDescription: String? = nil
    ) -> AppCommandDefinition {
        AppCommandDefinition(
            id: id,
            title: title,
            kind: .textFinder,
            availability: availability,
            notificationName: nil,
            payload: nil,
            finderAction: action,
            responderActionSelectorName: nil,
            shortcut: shortcut,
            behaviorPreferenceTarget: nil,
            helpDescription: helpDescription
        )
    }

    static func heading(
        id: String,
        title: String,
        level: Int,
        shortcut: AppCommandShortcut? = nil,
        availability: Availability = .editableEditor,
        helpDescription: String? = nil
    ) -> AppCommandDefinition {
        AppCommandDefinition(
            id: id,
            title: title,
            kind: .heading,
            availability: availability,
            notificationName: .applyHiMarkdownHeading,
            payload: level,
            finderAction: nil,
            responderActionSelectorName: nil,
            shortcut: shortcut,
            behaviorPreferenceTarget: nil,
            helpDescription: helpDescription,
            format: .heading
        )
    }

    static func responderAction(
        id: String,
        title: String,
        selectorName: String,
        shortcut: AppCommandShortcut? = nil,
        availability: Availability = .editableEditor,
        helpDescription: String? = nil
    ) -> AppCommandDefinition {
        AppCommandDefinition(
            id: id,
            title: title,
            kind: .responderAction,
            availability: availability,
            notificationName: nil,
            payload: nil,
            finderAction: nil,
            responderActionSelectorName: selectorName,
            shortcut: shortcut,
            behaviorPreferenceTarget: nil,
            helpDescription: helpDescription
        )
    }

    func perform(center: NotificationCenter = .default) {
        switch kind {
        case .notification, .heading:
            guard let notificationName else {
                return
            }
            Self.applyGlobalPreferenceMutation(for: notificationName)
            center.post(name: notificationName, object: payload)
        case .textFinder:
            guard let finderAction else {
                return
            }
            let menuItem = NSMenuItem()
            menuItem.tag = finderAction.rawValue
            // Route Find to the document when its table field owns focus.
            NotificationCenter.default.post(name: .commitHiMarkdownPendingEditorEdits, object: nil)
            NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: menuItem)
        case .responderAction:
            guard let responderActionSelectorName else {
                return
            }
            NSApp.sendAction(NSSelectorFromString(responderActionSelectorName), to: nil, from: nil)
        }
    }

    /// Applies the global, `@AppStorage`-backed mutation behind a zoom or
    /// column-width command, for the small set of commands that have one.
    ///
    /// These commands change an app-wide preference (editor font size / writing
    /// column width), so the mutation must run exactly once per invocation.
    /// `perform()` is the single app-scoped command site, so the read-modify-
    /// write lives here; every open window's editor then observes the new value
    /// through `@AppStorage`. Applying it per window instead would step the
    /// value once for each open window, so one Zoom In would jump several sizes.
    private static func applyGlobalPreferenceMutation(for name: Notification.Name) {
        switch name {
        case .zoomInHiMarkdownEditor: EditorZoomCommand.apply(.zoomIn)
        case .zoomOutHiMarkdownEditor: EditorZoomCommand.apply(.zoomOut)
        case .resetHiMarkdownEditorZoom: EditorZoomCommand.apply(.actualSize)
        case .narrowHiMarkdownEditorColumn: EditorColumnWidthCommand.apply(.narrow)
        case .widenHiMarkdownEditorColumn: EditorColumnWidthCommand.apply(.widen)
        case .resetHiMarkdownEditorColumn: EditorColumnWidthCommand.apply(.reset)
        default: break
        }
    }
}

import AppKit

extension MarkdownTextViewContainer {
    /// Whether this container should act on a window-broadcast command.
    ///
    /// `AppCommandDefinition.perform()` posts to `NotificationCenter` with
    /// `object: nil`, so every open window's container observes the same
    /// command. Only the frontmost (key) window should respond; otherwise a
    /// background window would also move its caret, scroll, or stack a second
    /// "Go to Line" modal in response to one keystroke.
    ///
    /// When no window is key the guard opens. That is chiefly the headless test
    /// environment, where `NSWindow`s are never made key — keeping command
    /// behavior unit-testable — but it also covers the brief window between a
    /// window closing and another becoming key, where dropping the command
    /// outright would feel like a dead shortcut.
    var isCommandTargetWindow: Bool {
        // The sample page in Settings has no caret for a command to act on.
        guard textView.isSelectable, let window = textView.window else { return false }
        return window.isKeyWindow || NSApp.keyWindow == nil
    }

    /// Whether this container is the active editor for a command that edits the
    /// current selection: the command-target window *and* the text view holds
    /// first responder. Formatting / insertion / clipboard commands use this so
    /// that, with several windows open, only the focused editor mutates text.
    var isActiveEditor: Bool {
        isCommandTargetWindow && textView.window?.firstResponder === textView
    }
}

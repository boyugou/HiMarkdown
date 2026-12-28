import SwiftUI

/// The menu item of a preference, with a checkmark while it is on.
struct CommandPreferenceToggle: View {
    private let command: AppCommandDefinition
    private let target: EditorBehaviorPreferenceToggle.Target
    @AppStorage private var isOn: Bool

    init(_ command: AppCommandDefinition, target: EditorBehaviorPreferenceToggle.Target) {
        self.command = command
        self.target = target
        _isOn = AppStorage(wrappedValue: target.defaultValue, target.key)
    }

    var body: some View {
        Toggle(L(command.title), isOn: Binding(
            get: { isOn },
            set: { EditorBehaviorPreferenceToggle.set(target, to: $0) }
        ))
        .keyboardShortcut(command.shortcut.map {
            KeyboardShortcut($0.keyEquivalent, modifiers: $0.modifiers)
        })
        .help(command.helpText)
        .accessibilityLabel(command.accessibilityLabel)
    }
}

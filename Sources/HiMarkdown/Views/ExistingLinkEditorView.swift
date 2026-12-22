import PlatformKit
import SwiftUI

struct ExistingLinkEditorView: View {
    let link: MarkdownExistingLink
    let onSave: (String) -> Void
    let onRemove: () -> Void
    let onCancel: () -> Void

    @State private var address: String
    @FocusState private var addressFocused: Bool

    init(
        link: MarkdownExistingLink,
        onSave: @escaping (String) -> Void,
        onRemove: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.link = link
        self.onSave = onSave
        self.onRemove = onRemove
        self.onCancel = onCancel
        _address = State(initialValue: link.destination)
    }

    private var destination: String { address.trimmingCharacters(in: .whitespaces) }
    private var canSave: Bool { MarkdownExistingLink.allowsDestination(destination) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text(L("Edit Link"))
                .font(.headline)

            TextField(L("Link address"), text: $address)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L("Link address"))
                .focused($addressFocused)
                .onSubmit(save)

            if link.isReference {
                Text(L("Changes apply to this link only."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: Spacing.medium) {
                if link.canRemove {
                    Button(L("Remove Link"), role: .destructive, action: onRemove)
                }
                Spacer(minLength: 8)
                Button(L("Cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L("Save"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(Spacing.xLarge)
        .frame(width: 360)
        .onAppear { addressFocused = true }
    }

    private func save() {
        if canSave { onSave(destination) }
    }
}

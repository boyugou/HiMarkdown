import EditorKit
import PlatformKit
import SwiftUI

/// Edits the address of a link that is already in the document. The address is
/// hidden while reading, so this sheet is where it can be seen and changed.
struct LinkEditorView: View {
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
        NavigationStack {
            Form {
                Section {
                    TextField(L("Link address"), text: $address, axis: .vertical)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($addressFocused)
                        .accessibilityLabel(L("Link address"))
                        .accessibilityIdentifier("link.address")
                        .onChange(of: address) { _, value in
                            // A field that wraps long addresses takes Return as
                            // a character. Here it means the address is done.
                            guard value.contains(where: \.isNewline) else { return }
                            address = value.filter { !$0.isNewline }
                            save()
                        }
                } footer: {
                    if link.isReference { Text(L("Changes apply to this link only.")) }
                }
                if link.canRemove {
                    Section {
                        Button(L("Remove Link"), role: .destructive, action: onRemove)
                            .accessibilityIdentifier("link.remove")
                    }
                }
            }
            .navigationTitle(L("Edit Link"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save"), action: save).disabled(!canSave)
                }
            }
        }
        .onAppear { addressFocused = true }
    }

    private func save() {
        if canSave { onSave(destination) }
    }
}

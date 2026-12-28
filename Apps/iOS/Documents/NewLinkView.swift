import EditorKit
import SwiftUI
import UIKit

/// Asks for the text and the address of a link before anything is written.
struct NewLinkView: View {
    let onAdd: (MarkdownNewLink) -> Void
    let onCancel: () -> Void

    @State private var link: MarkdownNewLink
    @State private var clipboardHasAddress = false
    @FocusState private var focus: Field?

    private enum Field { case text, address }

    init(link: MarkdownNewLink, onAdd: @escaping (MarkdownNewLink) -> Void, onCancel: @escaping () -> Void) {
        self.onAdd = onAdd
        self.onCancel = onCancel
        _link = State(initialValue: link)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Link text"), text: $link.text)
                    .submitLabel(.next)
                    .focused($focus, equals: .text)
                    .onSubmit { focus = .address }
                    .accessibilityLabel(L("Link text"))
                    .accessibilityIdentifier("link.text")
                HStack {
                    LinkAddressField(address: $link.address, onSubmit: add)
                        .focused($focus, equals: .address)
                    if clipboardHasAddress, link.address.isEmpty {
                        // The system's own button hands the text over without asking.
                        PasteButton(payloadType: String.self) { texts in
                            guard let text = texts.first else { return }
                            link.address = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            focus = link.text.isEmpty ? .text : .address
                        }
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier("link.paste")
                    }
                }
            }
            .navigationTitle(L("Add Link"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Add"), action: add).disabled(!link.canInsert)
                }
            }
        }
        .onAppear { focus = link.text.isEmpty && link.address.isEmpty ? .text : link.address.isEmpty ? .address : .text
        }
        .task { clipboardHasAddress = await Self.clipboardHoldsAddress() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { clipboardHasAddress = await Self.clipboardHoldsAddress() }
        }
    }

    private func add() {
        if link.canInsert { onAdd(link) }
    }

    /// Finds out what kind of text is on the clipboard without reading it, which
    /// would make the system ask for permission.
    private static func clipboardHoldsAddress() async -> Bool {
        let board = UIPasteboard.general
        guard board.hasStrings || board.hasURLs else { return false }
        return await (try? board.detectedPatterns(for: [\.probableWebURL]))?.isEmpty == false
    }
}

/// Takes an address of any length. A field that wraps takes Return as a
/// character; here it means the address is done.
struct LinkAddressField: View {
    @Binding var address: String
    let onSubmit: () -> Void

    var body: some View {
        TextField(L("Link address"), text: $address, axis: .vertical)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .accessibilityLabel(L("Link address"))
            .accessibilityIdentifier("link.address")
            .onChange(of: address) { _, value in
                guard value.contains(where: \.isNewline) else { return }
                address = value.filter { !$0.isNewline }
                onSubmit()
            }
    }
}

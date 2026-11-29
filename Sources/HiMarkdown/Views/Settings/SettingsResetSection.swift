import SwiftUI

/// Shared reset affordance for Settings tabs. Keeping the confirmation flow in
/// one place prevents each tab from drifting visually as preferences grow.
struct SettingsResetSection: View {
    let confirmationTitle: String
    var footer: String?
    let reset: () -> Void

    @State private var isConfirmingReset = false

    var body: some View {
        Section {
            HStack {
                Spacer()
                Button(L("Reset to Defaults")) { isConfirmingReset = true }
            }
        } footer: {
            if let footer {
                Text(L(footer))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .confirmationDialog(
            L(confirmationTitle),
            isPresented: $isConfirmingReset,
            titleVisibility: .visible
        ) {
            Button(L("Reset"), role: .destructive, action: reset)
            Button(L("Cancel"), role: .cancel) {}
        }
    }
}

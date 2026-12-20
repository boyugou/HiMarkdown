import SwiftUI

struct ExternalChangeNotice: View {
    let fileExists: Bool
    let saveCopy: () -> Void
    let revert: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    summary.fixedSize()
                    Spacer(minLength: 0)
                    actionRow.fixedSize()
                }

                VStack(alignment: .leading, spacing: 8) {
                    summary
                    ViewThatFits(in: .horizontal) {
                        actionRow.fixedSize()
                        VStack(alignment: .leading, spacing: 6) { actions }
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            Divider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.externalChange")
    }

    private var summary: some View {
        Label(L(fileExists ? "Changed on disk" : "Deleted on disk"), systemImage: "exclamationmark.triangle")
            .font(.callout.weight(.medium))
            .labelStyle(.titleAndIcon)
            .accessibilityAddTraits(.isHeader)
    }

    private var actionRow: some View {
        HStack(spacing: 6) { actions }
    }

    @ViewBuilder
    private var actions: some View {
        Button(L("Save As…"), action: saveCopy)
            .help(L("Keep your local edits by saving this document to a new file."))
            .accessibilityLabel(L("Save local edits as a new file"))
        Button(L(fileExists ? "Revert to Saved" : "Discard"), action: revert)
            .help(L(
                fileExists
                    ? "Reload the version currently on disk."
                    : "Discard the local document state for the deleted file."
            ))
    }
}

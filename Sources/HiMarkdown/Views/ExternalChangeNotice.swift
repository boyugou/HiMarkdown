import PlatformKit
import SwiftUI

struct ExternalChangeNotice: View {
    let fileExists: Bool
    let saveCopy: () -> Void
    let revert: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.large) {
                    summary.fixedSize()
                    Spacer(minLength: 0)
                    actionRow.fixedSize()
                }

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    summary
                    ViewThatFits(in: .horizontal) {
                        actionRow.fixedSize()
                        VStack(alignment: .leading, spacing: Spacing.small) { actions }
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.medium)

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
        HStack(spacing: Spacing.small) { actions }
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

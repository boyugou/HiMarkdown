import PlatformKit
import SwiftUI

/// Says that the file is no longer what this window shows, what that means for
/// the text here, and what can be done about it.
struct ExternalChangeNotice: View {
    let fileExists: Bool
    let hasUnsavedEdits: Bool
    let saveCopy: () -> Void
    let revert: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.xLarge) {
                    // The narrowest message that still reads well beside the buttons.
                    message.frame(idealWidth: 340, maxWidth: .infinity, alignment: .leading)
                    actionRow.fixedSize()
                }
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    message
                    ViewThatFits(in: .horizontal) {
                        actionRow.fixedSize()
                        VStack(alignment: .leading, spacing: Spacing.small) { actions }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.medium)
            .background(.bar)

            Divider()
        }
        // SwiftUI also asks how high the notice is without any width. A window must not grow for
        // text with one letter in each line.
        .frame(minWidth: 240)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.externalChange")
    }

    private var message: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(consequence)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    var title: String {
        L(fileExists ? "This file was changed outside Hi Markdown" : "This file was deleted or moved")
    }

    var consequence: String {
        guard fileExists else {
            return L("Its text is still in this window. Save it as a new file to keep it.")
        }
        guard hasUnsavedEdits else { return L("Revert to load the changed file.") }
        return L("Your edits are not saved. Save them as a new file, or revert to load the changed file and lose them.")
    }

    private var actionRow: some View {
        HStack(spacing: Spacing.medium) { actions }
    }

    @ViewBuilder
    private var actions: some View {
        Button(L("Save As…"), action: saveCopy)
        Button(L(fileExists ? "Revert to Saved" : "Discard"), action: revert)
    }
}

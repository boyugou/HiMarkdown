import SwiftUI

struct OutlineSidebarRowView: View, Equatable {
    let item: MarkdownOutlineItem
    let isActive: Bool
    let number: String?
    let moveAvailability: MarkdownOutlineMoveAvailability?
    let filterQuery: String
    let baseFontSize: Double
    @Binding var showSectionNumbers: Bool
    let onSelect: () -> Void
    let onMove: (Bool) -> Void

    @State private var isHovered = false

    nonisolated static func == (lhs: OutlineSidebarRowView, rhs: OutlineSidebarRowView) -> Bool {
        lhs.item == rhs.item
            && lhs.isActive == rhs.isActive
            && lhs.number == rhs.number
            && lhs.moveAvailability == rhs.moveAvailability
            && lhs.filterQuery == rhs.filterQuery
            && lhs.baseFontSize == rhs.baseFontSize
    }

    var body: some View {
        Button(action: onSelect) {
            // Padding lives on the label so the full visible row is hittable.
            // The outline uses a custom scroll stack instead of `List`, so the
            // hover / active plate covers the entire inspector width and wrapped
            // headings keep their natural height.
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                OutlineSidebarRowTitleView(
                    title: displayTitle,
                    level: item.level,
                    isActive: isActive,
                    number: number,
                    filterQuery: filterQuery,
                    baseFontSize: baseFontSize
                )
                .equatable()
                Spacer(minLength: 0)
            }
            .padding(
                .leading,
                OutlineSidebarPresentation
                    .rowHorizontalPadding + CGFloat(max(0, item.level - 1)) * OutlineSidebarPresentation.levelIndent
            )
            .padding(.trailing, OutlineSidebarPresentation.rowHorizontalPadding)
            .padding(.vertical, OutlineSidebarPresentation.rowVerticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                rowPlate(isActive: isActive, isHovered: isHovered)
                    .padding(.horizontal, OutlineSidebarPresentation.rowPlateHorizontalInset)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onHover { isHovered = $0 }
        .help(displayTitle)
        .accessibilityLabel(String(format: L("Heading level %d: %@"), item.level, displayTitle))
        // Keyboard- and VoiceOver-only users cannot reach the right-click reorder
        // menu, so expose the same moves as accessibility actions (gated on
        // availability), mirroring the sidebar's hidden-close-button action.
        .accessibilityAction(named: L("Move Section Up")) {
            if moveAvailability?.canMoveUp == true { onMove(true) }
        }
        .accessibilityAction(named: L("Move Section Down")) {
            if moveAvailability?.canMoveDown == true { onMove(false) }
        }
        .contextMenu {
            Button(L("Move Section Up")) { onMove(true) }
                .disabled(moveAvailability?.canMoveUp != true)
            Button(L("Move Section Down")) { onMove(false) }
                .disabled(moveAvailability?.canMoveDown != true)
            Divider()
            Toggle(L("Show Section Numbers"), isOn: $showSectionNumbers)
        }
    }

    @ViewBuilder
    private func rowPlate(isActive: Bool, isHovered: Bool) -> some View {
        if isActive {
            Color.accentColor.opacity(0.14)
                .clipShape(RoundedRectangle(cornerRadius: OutlineSidebarPresentation.rowCornerRadius))
        } else if isHovered {
            Color.primary.opacity(0.07)
                .clipShape(RoundedRectangle(cornerRadius: OutlineSidebarPresentation.rowCornerRadius))
        } else {
            Color.clear
        }
    }

    private var displayTitle: String {
        item.title.isEmpty ? L("(untitled heading)") : item.title
    }
}

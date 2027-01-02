import SwiftUI

@MainActor
extension AppCommandDefinition {
    func menuShortcut(editingTable: Bool) -> AppCommandShortcut? {
        guard editingTable else { return shortcut }
        switch id {
        case "open-link": return nil
        case "table-insert-row-below": return AppCommandShortcut(key: "return", modifiers: .command)
        default: return shortcut
        }
    }

    static let tableCommands: [AppCommandDefinition] = [
        .notification(
            id: "table-insert-row-above",
            title: "Insert Row Above",
            name: .insertHiMarkdownTableRowAbove,
            availability: .tableContext
        ),
        .notification(
            id: "table-insert-row-below",
            title: "Insert Row Below",
            name: .insertHiMarkdownTableRowBelow,
            availability: .tableContext
        ),
        .notification(
            id: "table-move-row-up",
            title: "Move Row Up",
            name: .moveHiMarkdownTableRowUp,
            availability: .tableContext
        ),
        .notification(
            id: "table-move-row-down",
            title: "Move Row Down",
            name: .moveHiMarkdownTableRowDown,
            availability: .tableContext
        ),
        .notification(
            id: "table-insert-column-left",
            title: "Insert Column Left",
            name: .insertHiMarkdownTableColumnLeft,
            availability: .tableContext
        ),
        .notification(
            id: "table-insert-column-right",
            title: "Insert Column Right",
            name: .insertHiMarkdownTableColumnRight,
            availability: .tableContext
        ),
        .notification(
            id: "table-move-column-left",
            title: "Move Column Left",
            name: .moveHiMarkdownTableColumnLeft,
            availability: .tableContext
        ),
        .notification(
            id: "table-move-column-right",
            title: "Move Column Right",
            name: .moveHiMarkdownTableColumnRight,
            availability: .tableContext
        ),
        .notification(
            id: "table-align-column-left",
            title: "Align Column Left",
            name: .alignHiMarkdownTableColumnLeft,
            availability: .tableContext
        ),
        .notification(
            id: "table-align-column-center",
            title: "Align Column Center",
            name: .alignHiMarkdownTableColumnCenter,
            availability: .tableContext
        ),
        .notification(
            id: "table-align-column-right",
            title: "Align Column Right",
            name: .alignHiMarkdownTableColumnRight,
            availability: .tableContext
        ),
        .notification(
            id: "table-clear-column-alignment",
            title: "Clear Column Alignment",
            name: .clearHiMarkdownTableColumnAlignment,
            availability: .tableContext
        ),
        .notification(
            id: "table-delete-row",
            title: "Delete Row",
            name: .deleteHiMarkdownTableRow,
            availability: .tableContext
        ),
        .notification(
            id: "table-delete-column",
            title: "Delete Column",
            name: .deleteHiMarkdownTableColumn,
            availability: .tableContext
        ),
        .notification(
            id: "table-reflow",
            title: "Format Table",
            name: .reflowHiMarkdownTable,
            availability: .tableContext
        ),
        .notification(
            id: "table-sort-ascending",
            title: "Sort Column Ascending",
            name: .sortHiMarkdownTableColumnAscending,
            availability: .tableContext
        ),
        .notification(
            id: "table-sort-descending",
            title: "Sort Column Descending",
            name: .sortHiMarkdownTableColumnDescending,
            availability: .tableContext
        ),
    ]
}

import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit

/// The commands that change the table around the cell being edited. Left and
/// right are where a person sees them, also in a table that runs right to left.
enum MarkdownTableCommand: CaseIterable {
    case insertRowAbove, insertRowBelow, insertColumnLeft, insertColumnRight
    case alignLeft, alignCenter, alignRight
    case moveRowUp, moveRowDown, moveColumnLeft, moveColumnRight
    case deleteRow, deleteColumn, deleteTable

    var title: String {
        switch self {
        case .insertRowAbove: NSLocalizedString("Insert Row Above", comment: "")
        case .insertRowBelow: NSLocalizedString("Insert Row Below", comment: "")
        case .insertColumnLeft: NSLocalizedString("Insert Column Left", comment: "")
        case .insertColumnRight: NSLocalizedString("Insert Column Right", comment: "")
        case .alignLeft: NSLocalizedString("Align Column Left", comment: "")
        case .alignCenter: NSLocalizedString("Align Column Center", comment: "")
        case .alignRight: NSLocalizedString("Align Column Right", comment: "")
        case .moveRowUp: NSLocalizedString("Move Row Up", comment: "")
        case .moveRowDown: NSLocalizedString("Move Row Down", comment: "")
        case .moveColumnLeft: NSLocalizedString("Move Column Left", comment: "")
        case .moveColumnRight: NSLocalizedString("Move Column Right", comment: "")
        case .deleteRow: NSLocalizedString("Delete Row", comment: "")
        case .deleteColumn: NSLocalizedString("Delete Column", comment: "")
        case .deleteTable: NSLocalizedString("Delete Table", comment: "")
        }
    }

    var symbol: String {
        switch self {
        case .insertRowAbove: "arrow.up.to.line"
        case .insertRowBelow: "arrow.down.to.line"
        case .insertColumnLeft: "arrow.left.to.line"
        case .insertColumnRight: "arrow.right.to.line"
        case .alignLeft: "text.alignleft"
        case .alignCenter: "text.aligncenter"
        case .alignRight: "text.alignright"
        case .moveRowUp: "arrow.up"
        case .moveRowDown: "arrow.down"
        case .moveColumnLeft: "arrow.left"
        case .moveColumnRight: "arrow.right"
        case .deleteRow, .deleteColumn, .deleteTable: "trash"
        }
    }

    fileprivate var alignment: MarkdownColumnAlignment? {
        switch self {
        case .alignLeft: .left
        case .alignCenter: .center
        case .alignRight: .right
        default: nil
        }
    }

    /// The change to the source, and the cell to go on in.
    struct Change {
        let edit: MarkdownBlockEdit
        /// Nil when the table is gone. As the grid shows it, without the delimiter row.
        let cell: (row: Int, column: Int)?
        /// The cell is a new one.
        var isNewCell = false
    }

    /// Nil when the table does not allow it: nothing goes above the header, and
    /// the last column stays.
    func change(in table: Table, text: String, carrier: NSRange) -> Change? {
        let position = MarkdownTableEditor.StructuralCell(row: table.sourceRow, column: table.column)
        let mirrored = MarkdownTableEditor.startsAtRight(text: text, selectedRange: carrier, cell: position)
        let row = table.row, column = table.column

        func insertColumn(after: Bool) -> Change? {
            MarkdownTableEditor.insertColumnEdit(text: text, selectedRange: carrier, after: after, cell: position)
                .map { Change(edit: $0, cell: (row, after ? column + 1 : column), isNewCell: true) }
        }
        func insertRow(below: Bool) -> Change? {
            MarkdownTableEditor.insertRowEdit(text: text, selectedRange: carrier, below: below, cell: position)
                .map { Change(edit: $0, cell: (below ? row + 1 : row, 0), isNewCell: true) }
        }
        func moveRow(up: Bool) -> Change? {
            MarkdownTableEditor.moveRowEdit(text: text, selectedRange: carrier, up: up, cell: position)
                .map { Change(edit: $0, cell: (up ? row - 1 : row + 1, column)) }
        }
        func moveColumn(towardFirst: Bool) -> Change? {
            MarkdownTableEditor.moveColumnEdit(
                text: text, selectedRange: carrier, towardFirst: towardFirst, cell: position
            ).map { Change(edit: $0, cell: (row, towardFirst ? column - 1 : column + 1)) }
        }

        switch self {
        case .insertRowAbove: return insertRow(below: false)
        case .insertRowBelow: return insertRow(below: true)
        case .insertColumnLeft: return insertColumn(after: mirrored)
        case .insertColumnRight: return insertColumn(after: !mirrored)
        case .moveRowUp: return moveRow(up: true)
        case .moveRowDown: return moveRow(up: false)
        case .moveColumnLeft: return moveColumn(towardFirst: !mirrored)
        case .moveColumnRight: return moveColumn(towardFirst: mirrored)
        case .alignLeft, .alignCenter, .alignRight:
            // The alignment in use goes away when it is chosen again.
            let wanted = alignment == table.alignment ? .none : alignment ?? .none
            return MarkdownTableEditor.setColumnAlignmentEdit(
                text: text, selectedRange: carrier, alignment: wanted, cell: position
            ).map { Change(edit: $0, cell: (row, column)) }
        case .deleteRow:
            return MarkdownTableEditor.deleteRowEdit(text: text, selectedRange: carrier, cell: position)
                .map { Change(edit: $0, cell: (min(row, table.rowCount - 2), column)) }
        case .deleteColumn:
            return MarkdownTableEditor.deleteColumnEdit(text: text, selectedRange: carrier, cell: position)
                .map { Change(edit: $0, cell: (row, min(column, table.columnCount - 2))) }
        case .deleteTable:
            return nil
        }
    }

    /// The table around a cell, as the grid shows it.
    struct Table {
        let row: Int
        let column: Int
        let sourceRow: Int
        let rowCount: Int
        let columnCount: Int
        let alignment: MarkdownColumnAlignment
    }

    /// The commands of the table around a cell. Alignment is a choice of three
    /// and shows the current one; the rest reads like the Mac's Table menu.
    @MainActor
    static func menu(
        alignment: MarkdownColumnAlignment, allows: @escaping (Self) -> Bool, perform: @escaping (Self) -> Void
    ) -> UIMenu {
        func actions(_ commands: [Self]) -> [UIAction] {
            commands.map { command in
                let isDeletion = [.deleteRow, .deleteColumn, .deleteTable].contains(command)
                var attributes: UIMenuElement.Attributes = isDeletion ? .destructive : []
                if !allows(command) { attributes.insert(.disabled) }
                return UIAction(
                    title: command.title, image: UIImage(systemName: command.symbol),
                    attributes: attributes, state: command.alignment == alignment ? .on : .off
                ) { _ in perform(command) }
            }
        }
        // Left stays on the left, also where a menu runs from right to left.
        let isMirrored = UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft
        let align = UIMenu(options: .displayInline, children: actions(
            isMirrored ? [.alignRight, .alignCenter, .alignLeft] : [.alignLeft, .alignCenter, .alignRight]
        ))
        align.preferredElementSize = .small
        let move = UIMenu(
            title: NSLocalizedString("Move", comment: ""),
            image: UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right"),
            children: actions([.moveRowUp, .moveRowDown, .moveColumnLeft, .moveColumnRight])
        )
        return UIMenu(children: [
            align,
            UIMenu(options: .displayInline, children: actions(
                [.insertRowAbove, .insertRowBelow, .insertColumnLeft, .insertColumnRight]
            ) + [move]),
            UIMenu(options: .displayInline, children: actions([.deleteRow, .deleteColumn, .deleteTable]))
        ])
    }
}

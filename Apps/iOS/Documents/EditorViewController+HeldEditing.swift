import UIKit

/// Where a person writes in the document: in its text, or in a cell of a table.
struct EditingPlace {
    struct Cell { let carrierLocation: Int, row: Int, column: Int, offset: Int }

    let cell: Cell?
}

extension MarkdownEditorController {
    /// Nil while nobody writes.
    var editingPlace: EditingPlace? {
        if let field = activeCellField, field.isFirstResponder, let context = field.context {
            return EditingPlace(cell: .init(
                carrierLocation: context.carrierLocation, row: context.displayRow, column: context.displayColumn,
                offset: field.selectedRange.location
            ))
        }
        return textView.isFirstResponder ? EditingPlace(cell: nil) : nil
    }

    func resumeEditing(at place: EditingPlace) {
        guard editingPlace == nil else { return }
        if let cell = place.cell {
            reopenCellEditor(
                carrierLocation: cell.carrierLocation, displayRow: cell.row, displayColumn: cell.column,
                editingOffset: cell.offset
            )
        } else {
            textView.becomeFirstResponder()
        }
    }
}

/// The system ends editing when it takes the editor off the screen to put it into
/// another column, for example when a large iPhone is turned on its side. The person
/// goes on writing where they were.
extension EditorViewController {
    func holdEditing() { heldEditing = heldEditing ?? controller.editingPlace }

    /// Called when the columns have changed and when the editor is on the screen again,
    /// whichever comes last.
    func resumeHeldEditing() {
        guard let place = heldEditing, !isMovingWithinWindow(), hasAppeared, viewIfLoaded?.window != nil else { return }
        heldEditing = nil
        if isDocumentReady { controller.resumeEditing(at: place) }
    }
}

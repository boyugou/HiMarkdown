import PlatformKit
import MarkdownCore

/// Applies the cell's preview styling to its editable source. Character edits
/// and selection stay with the native field's input and undo systems.
public final class MarkdownTableDraftStyler {
    private struct Snapshot: Equatable {
        let source: String
        let selection: NSRange
        let settings: EditorRenderSettings
        let syntaxOptions: MarkdownSyntaxOptions
        let isHeader: Bool
        let scale: CGFloat
        let alignment: NSTextAlignment

        static func == (lhs: Snapshot, rhs: Snapshot) -> Bool {
            lhs.selection == rhs.selection && lhs.settings == rhs.settings && lhs.syntaxOptions == rhs.syntaxOptions
                && lhs.isHeader == rhs.isHeader && lhs.scale == rhs.scale && lhs.alignment == rhs.alignment
                && lhs.source.isLiterallyEqual(to: rhs.source)
        }
    }

    private var previous: Snapshot?

    public init() {}

    public func invalidate() { previous = nil }

    @discardableResult
    public func update(
        _ storage: NSTextStorage, renderer: MarkdownAttributeRenderer, selection: NSRange,
        isHeader: Bool, scale: CGFloat, alignment: NSTextAlignment, undoManager: UndoManager?
    ) -> Bool {
        guard !storage.editedMask.contains(.editedCharacters) else { return false }
        let snapshot = Snapshot(source: storage.string, selection: selection, settings: renderer.settings,
                                syntaxOptions: renderer.syntaxOptions, isHeader: isHeader, scale: scale, alignment: alignment)
        guard snapshot != previous else { return false }
        previous = snapshot
        let draft = renderer.styledTableCellDraft(snapshot.source, isHeader: isHeader, selection: selection, scale: scale)
        let styled = MarkdownTableGridLayout.wrappedCell(draft, alignment: alignment)
        guard styled.length == storage.length, !styled.isEqual(to: storage) else { return false }

        let managesUndo = undoManager?.isUndoRegistrationEnabled == true
        if managesUndo { undoManager?.disableUndoRegistration() }
        storage.beginEditing()
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
            storage.setAttributes(attributes, range: range)
        }
        storage.endEditing()
        if managesUndo { undoManager?.enableUndoRegistration() }
        return true
    }
}

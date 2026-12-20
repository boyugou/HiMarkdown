import MarkdownCore
import PlatformKit

extension NSAttributedString.Key {
    static let hiMarkdownTableDraftDelimiter = Self("HiMarkdownTableDraftDelimiter")
}

/// Applies the cell's preview styling to its editable source. Character edits
/// and selection stay with the native field's input and undo systems.
@MainActor
public final class MarkdownTableDraftStyler {
    private struct Snapshot: Equatable {
        let source: String
        let settings: EditorRenderSettings
        let syntaxOptions: MarkdownSyntaxOptions
        let isHeader: Bool
        let scale: CGFloat
        let alignment: NSTextAlignment

        static func == (lhs: Snapshot, rhs: Snapshot) -> Bool {
            lhs.settings == rhs.settings && lhs.syntaxOptions == rhs.syntaxOptions
                && lhs.isHeader == rhs.isHeader && lhs.scale == rhs.scale && lhs.alignment == rhs.alignment
                && lhs.source.isLiterallyEqual(to: rhs.source)
        }
    }

    private var previous: Snapshot?
    private var syntax: MarkdownTableDraftSyntax?
    private var previousReveal: Set<Int> = []

    public init() {}

    public func invalidate() { previous = nil }

    @discardableResult
    public func update(
        _ storage: NSTextStorage, renderer: MarkdownAttributeRenderer, selection: NSRange,
        isHeader: Bool, scale: CGFloat, alignment: NSTextAlignment, undoManager: UndoManager?
    ) -> Bool {
        guard !storage.editedMask.contains(.editedCharacters) else { return false }
        let snapshot = Snapshot(
            source: storage.string,
            settings: renderer.settings,
            syntaxOptions: renderer.syntaxOptions,
            isHeader: isHeader,
            scale: scale,
            alignment: alignment
        )
        if syntax == nil || previous?.source.isLiterallyEqual(to: snapshot.source) != true
            || previous?.syntaxOptions != snapshot.syntaxOptions {
            syntax = MarkdownTableDraftSyntax(source: snapshot.source, parser: renderer.parser)
        }
        guard let syntax else { return false }
        let revealed = syntax.revealedSpans(at: selection)
        guard snapshot != previous || revealed != previousReveal else { return false }
        previous = snapshot
        previousReveal = revealed
        let draft = renderer.styledTableCellDraft(
            snapshot.source,
            isHeader: isHeader,
            syntax: syntax,
            revealedSpans: revealed,
            scale: scale
        )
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

    /// Native deletion can span a grapheme, word, or line. Preserve any
    /// concealed syntax in that proposed range until the user can see it.
    public static func deletionTouchesConcealedMarkup(
        _ range: NSRange,
        in storage: NSTextStorage,
        at selection: NSRange
    ) -> Bool {
        guard selection.length == 0, range.location != NSNotFound, range.length > 0,
              range.location <= selection.location, NSMaxRange(range) >= selection.location,
              NSMaxRange(range) <= storage.length else { return false }
        var found = false
        storage.enumerateAttribute(.hiMarkdownTableDraftDelimiter, in: range) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    /// Use the style on both sides of an insertion point while composing text
    /// inside a run. Start from the body style at boundaries and in markup.
    public static func typingAttributes(
        _ current: [NSAttributedString.Key: Any], in storage: NSTextStorage, at selection: NSRange,
        font: PlatformFont?, color: PlatformColor?
    ) -> [NSAttributedString.Key: Any] {
        var typing = current
        let keys: [NSAttributedString.Key] = [
            .font, .foregroundColor, .backgroundColor, .baselineOffset, .underlineStyle, .strikethroughStyle
        ]
        for key in keys { typing.removeValue(forKey: key) }
        typing.removeValue(forKey: .hiMarkdownTableDraftDelimiter)
        typing[.font] = font
        typing[.foregroundColor] = color
        let index = selection.location
        guard selection.length == 0, index > 0, index < storage.length,
              storage.attribute(.hiMarkdownTableDraftDelimiter, at: index - 1, effectiveRange: nil) == nil,
              storage.attribute(.hiMarkdownTableDraftDelimiter, at: index, effectiveRange: nil) == nil
        else { return typing }
        let left = storage.attributes(at: index - 1, effectiveRange: nil)
        let right = storage.attributes(at: index, effectiveRange: nil)
        for key in keys {
            if let value = left[key] as? NSObject, value.isEqual(right[key]) { typing[key] = value }
        }
        return typing
    }
}

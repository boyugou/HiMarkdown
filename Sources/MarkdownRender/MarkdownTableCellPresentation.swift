import PlatformKit

/// Tracks positions in a cell across the styled grid and its Markdown draft.
/// For example, a single rendered math attachment can expand to many source
/// characters while an authored HTML line break becomes one editable newline.
struct MarkdownTableCellPresentation {
    struct Replacement {
        let range: NSRange
        let length: Int
    }

    let text: NSAttributedString
    var renderedEdits: [Replacement] = []
    var draftEdits: [Replacement] = []

    func editingOffset(forRenderedOffset offset: Int) -> Int {
        var delta = 0
        var sourceOffset = offset
        for edit in renderedEdits {
            let renderedStart = edit.range.location + delta
            guard offset >= renderedStart else { break }
            if offset < renderedStart + edit.length {
                sourceOffset = edit.range.location + offset - renderedStart
                break
            }
            delta += edit.length - edit.range.length
            sourceOffset = offset - delta
        }

        var draftOffset = sourceOffset
        for edit in draftEdits {
            guard sourceOffset >= edit.range.location else { break }
            if sourceOffset < NSMaxRange(edit.range) {
                return draftOffset - max(0, sourceOffset - edit.range.location - edit.length)
            }
            draftOffset += edit.length - edit.range.length
        }
        return draftOffset
    }
}

/// The drawing and hit test use the same TextKit text container, alignment
/// and vertical centering. Drawing with TextKit also paints math attachments.
struct MarkdownTableLaidOutCell {
    private let storage: NSTextStorage
    private let manager: NSLayoutManager
    private let container: NSTextContainer
    private let glyphs: NSRange
    private let origin: CGPoint
    private let used: CGRect

    init?(text: NSAttributedString, cellRect: CGRect) {
        guard text.length > 0 else { return nil }
        storage = NSTextStorage(attributedString: text)
        manager = NSLayoutManager()
        container = NSTextContainer(size: CGSize(width: max(1, cellRect.width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        glyphs = manager.glyphRange(for: container)
        used = manager.usedRect(for: container)
        origin = CGPoint(x: cellRect.minX, y: cellRect.minY + max(0, (cellRect.height - used.height) / 2))
    }

    func draw() {
        manager.drawBackground(forGlyphRange: glyphs, at: origin)
        manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
    }

    func insertionOffset(at point: CGPoint) -> Int {
        let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        if local.y < used.minY { return 0 }
        if local.y >= used.maxY { return storage.length }
        var fraction: CGFloat = 0
        let index = manager.characterIndex(
            for: local,
            in: container,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        guard index < storage.length else { return storage.length }
        let cluster = (storage.string as NSString).rangeOfComposedCharacterSequence(at: index)
        return fraction > 0.5 ? NSMaxRange(cluster) : cluster.location
    }
}

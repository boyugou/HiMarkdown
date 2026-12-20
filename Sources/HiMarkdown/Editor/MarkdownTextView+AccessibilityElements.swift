import AppKit
import MarkdownCore
import MarkdownRender

/// A press target for `accessibilityChildren()` — plain `NSAccessibilityElement`
/// has no press action of its own, so this overrides the one hook a checkbox,
/// table cell, or math/diagram element needs.
private final class MarkdownPressableAccessibilityElement: NSAccessibilityElement {
    var performPress: (() -> Bool)?

    override func accessibilityPerformPress() -> Bool {
        performPress?() ?? false
    }
}

extension MarkdownTextView {
    /// Discrete Voice Control / Switch Control tap targets for the drawn glyphs
    /// that are otherwise invisible to assistive tech — task-list checkboxes,
    /// frozen table cells, and math/diagram previews. Each is appended to (never
    /// replaces) whatever `NSTextView` already reports, and all are pure new
    /// accessibility metadata over existing laid-out geometry, never touching
    /// `textStorage.string`. AppKit calls this only on an actual accessibility
    /// query, not on every render, so recomputing fresh each call doesn't tax the
    /// render path.
    override func accessibilityChildren() -> [Any]? {
        guard let textStorage else { return super.accessibilityChildren() }
        var children = super.accessibilityChildren() ?? []
        appendCheckboxElements(to: &children, textStorage: textStorage)
        appendBlockGlyphElements(to: &children, textStorage: textStorage)
        return children
    }

    private func appendCheckboxElements(to children: inout [Any], textStorage: NSTextStorage) {
        guard let container = markdownContainer else { return }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        textStorage.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: fullRange) { value, markerRange, _ in
            guard let glyph = value as? MarkdownCheckboxGlyph,
                  let rect = checkboxTarget(glyph, markerRange: markerRange) else { return }
            let element = MarkdownPressableAccessibilityElement()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.checkBox)
            element.setAccessibilityLabel(L("Task checkbox"))
            element.setAccessibilityValue(NSNumber(value: glyph.isChecked))
            element.setAccessibilityFrameInParentSpace(rect)
            element.performPress = { [weak container] in
                container?.toggleTaskListCompletion(at: markerRange.location) ?? false
            }
            children.append(element)
        }
    }

    /// Frozen block glyphs (table grids and math/diagram previews) are single
    /// rasterized images drawn over concealed source; a screen-reader user
    /// otherwise gets nothing there. A table decomposes into one `.textField`
    /// element per rendered cell — press opens the same in-place cell editor a
    /// click does. A math or diagram block becomes one `.image` element carrying
    /// its raw source as the spoken value — press reveals the editable source at
    /// the carrier, the same as a single click. The two are told apart by the
    /// glyph's own `caretSkipsBlock` flag (true only for the click-to-edit table
    /// grid), so no re-parse is needed to classify a carrier.
    private func appendBlockGlyphElements(to children: inout [Any], textStorage: NSTextStorage) {
        let fullRange = NSRange(location: 0, length: textStorage.length)
        textStorage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: fullRange) { value, carrierRange, _ in
            guard let glyph = value as? MarkdownBlockImageGlyph else { return }
            if glyph.caretSkipsBlock {
                appendTableCellElements(to: &children, carrierLocation: carrierRange.location)
            } else {
                appendMathDiagramElement(to: &children, glyph: glyph, carrierRange: carrierRange)
            }
        }
    }

    private func appendTableCellElements(to children: inout [Any], carrierLocation: Int) {
        // Reconstruct the grid geometry the same way click hit-testing does. Cells
        // are addressed by display row/column; the header band is display row 0 and
        // the separator source row is dropped, matching the drawn grid.
        guard hasCurrentTableGridSource, let container = markdownContainer,
              let entry = blockImageGlyphDrawRect(forCarrierAt: carrierLocation),
              let grid = tableGrid(forCarrierAt: carrierLocation, gridRect: entry.rect) else { return }
        let field = activeTableCellField
        let version = container.textVersion
        let session = container.installedDocumentSessionID
        for row in 0..<grid.layout.rowCount {
            for column in 0..<grid.layout.columnCount {
                if let field, let editing = field.editContext, editing.carrierLocation == carrierLocation,
                   editing.displayRow == row, editing.column == column {
                    if !children.contains(where: { ($0 as AnyObject) === field }) { children.append(field) }
                    continue
                }
                guard let context = tableCellContext(
                    entry: entry,
                    resolved: grid,
                    displayRow: row,
                    displayColumn: column
                ) else { continue }
                let element = MarkdownPressableAccessibilityElement()
                element.setAccessibilityParent(self)
                element.setAccessibilityRole(.textField)
                element.setAccessibilityLabel(L("Edit table cell"))
                element.setAccessibilityValue(context.initialText)
                element.setAccessibilityFrameInParentSpace(context.cellFrame)
                element.performPress = { [weak self] in
                    guard let self, let current = self.markdownContainer,
                          current.textVersion == version,
                          current.installedDocumentSessionID == session else { return false }
                    return self.openTableCellEditor(
                        carrierLocation: carrierLocation,
                        displayRow: row,
                        displayColumn: column
                    )
                }
                children.append(element)
            }
        }
    }

    private func appendMathDiagramElement(
        to children: inout [Any],
        glyph: MarkdownBlockImageGlyph,
        carrierRange: NSRange
    ) {
        guard let entry = blockImageGlyphDrawRect(forCarrierAt: carrierRange.location) else { return }
        let element = MarkdownPressableAccessibilityElement()
        element.setAccessibilityParent(self)
        element.setAccessibilityRole(.image)
        let (label, value) = mathDiagramLabelAndValue(carrierLocation: carrierRange.location)
        element.setAccessibilityLabel(label)
        if let value { element.setAccessibilityValue(value) }
        element.setAccessibilityFrameInParentSpace(entry.rect)
        element.performPress = { [weak self] in
            guard let self else { return false }
            // Mirror the single-click affordance: seed a caret inside the block so
            // it un-freezes to editable source.
            self.setSelectedRange(NSRange(location: carrierRange.location, length: 0))
            return true
        }
        children.append(element)
    }

    /// The spoken label and value for a math/diagram block, resolved from the
    /// last-rendered parse: a math block reads its LaTeX, a Mermaid block reads a
    /// diagram placeholder (its source has no useful linear reading, matching the
    /// VoiceOver substitution policy). Falls back to a generic image label when
    /// the block can't be classified from the current parse.
    private func mathDiagramLabelAndValue(carrierLocation: Int) -> (label: String, value: String?) {
        guard let document = markdownContainer?.lastRenderedDocument else { return (L("Image"), nil) }
        let source = document.source as NSString
        for block in document.blocks where block.contentRange.location == carrierLocation {
            guard block.contentRange.location != NSNotFound,
                  NSMaxRange(block.contentRange) <= source.length else { continue }
            switch block.kind {
            case .mathBlock:
                return (L("Math formula"), source.substring(with: block.contentRange))
            case let .fencedCodeBlock(language)
                where language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "mermaid":
                return (L("Mermaid diagram"), nil)
            default:
                continue
            }
        }
        return (L("Image"), nil)
    }
}

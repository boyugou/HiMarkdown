import AppKit

extension MarkdownTextView {
    /// Match the grid's header, alternating row tint, or plain canvas. Source
    /// row indices include the separator and the synthetic header of a
    /// headerless table, so data rows always start at 2.
    func tableCellFieldBackground(for context: TableCellEditContext) -> NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else { return backgroundColor }
        if context.isHeader { return palette.color(.codeBackground) }
        let base = palette.color(.background)
        if context.sourceRow >= 2, (context.sourceRow - 2) % 2 == 1 {
            return base.blended(withFraction: 0.45, of: palette.color(.codeBackground)) ?? base
        }
        return base
    }
}

extension MarkdownTableCellField {
    func applyGridAppearance(host: MarkdownTextView, context: TableCellEditContext, cell padded: MarkdownTableCellFieldCell) {
        let scale = max(0.1, context.cellScale)
        // The frame is outset by one scaled border on each side (see
        // `makeTableCellContext`) so the opaque background covers the cell's grid
        // lines; add that border to the text inset so the editable text still
        // sits exactly where the grid drew the cell content.
        let border = MarkdownTableGridLayout.defaultBorder * scale
        padded.textInset = NSSize(
            width: MarkdownTableGridLayout.defaultCellPadX * scale + border,
            height: MarkdownTableGridLayout.defaultCellPadY * scale + border
        )
        padded.isEditable = true
        padded.isSelectable = true
        padded.alignment = Self.textAlignment(for: context.alignment)
        isBordered = false
        isBezeled = false
        // Keep a focus ring as the "this cell is being edited" affordance — it
        // outlines the cell rect without insetting the text (so no jump).
        focusRingType = .default
        drawsBackground = true
        // Opaque background matching the grid cell's own fill (themed header
        // shade, zebra-striped data row, or plain canvas) so the editor blends
        // into the grid instead of painting a system-colored block over a themed
        // table; the rendered cell underneath can't bleed through as doubled text.
        backgroundColor = host.tableCellFieldBackground(for: context)
        // Match the grid's text size and weight (body font scaled by the image's
        // on-screen scale; headers are semibold), so the glyphs are the same size
        // and shape as the rendered cell — no size jump on open.
        let bodyFontSize = CGFloat(host.markdownContainer?.renderSettings.bodyFontSize ?? 15)
        font = host.markdownContainer?.renderer.bodyFont(
            ofSize: bodyFontSize * scale,
            weight: context.isHeader ? .semibold : .regular
        ) ?? NSFont.systemFont(ofSize: bodyFontSize * scale)
        textColor = host.markdownContainer?.renderSettings.palette.color(.text)
        // A cell whose grid content wraps to multiple lines (its row is clearly
        // taller than one text line) is edited as wrapping multi-line text — with
        // the grid's word wrapping — so long content isn't truncated
        // to a single line. A single-line cell stays single-line, vertically
        // centered exactly as the grid drew it (no jump on open).
        let resolvedFont = font ?? NSFont.systemFont(ofSize: bodyFontSize * scale)
        let lineHeight = NSLayoutManager().defaultLineHeight(for: resolvedFont)
        let contentHeight = context.cellFrame.height - 2 * (MarkdownTableGridLayout.defaultCellPadY * scale + border)
        let wraps = contentHeight > lineHeight * 1.5
        padded.wraps = wraps
        padded.isScrollable = !wraps
        // Explicit lines may be pasted or inserted even into a previously short cell.
        usesSingleLineMode = false
        lineBreakMode = wraps ? MarkdownTableGridLayout.cellLineBreakMode : .byTruncatingTail
        setAccessibilityLabel(L("Edit table cell"))
    }

    /// Mirrors `MarkdownTableImageRenderer`'s own mapping so the field's text
    /// alignment matches how the grid image it overlays was drawn.
    private static func textAlignment(for alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .right: return .right
        case .center: return .center
        case .left, .none: return .left
        }
    }

    /// A row can be tall because of another column. Keep this cell's text
    /// vertically centered as the grid draws it, including while typing grows
    /// or shrinks its wrapped content. Only this small field is laid out.
    func alignEditorContent(_ editor: NSTextView) {
        guard let cell = cell as? MarkdownTableCellFieldCell,
              let manager = editor.layoutManager,
              let container = editor.textContainer else { return }
        if cell.wraps {
            // AppKit snaps the field editor's frame to screen pixels. The grid
            // lays out at its full column width, so a rounded-down editor can
            // push a whole word to the next line on a 1x display.
            let contentWidth = max(1, bounds.width - 2 * cell.textInset.width)
            let scale = window?.backingScaleFactor ?? 1
            let width = ceil(contentWidth * scale) / scale
            container.widthTracksTextView = false
            if container.size.width != width { container.size.width = width }
        }
        manager.ensureLayout(for: container)
        let usedHeight = manager.usedRect(for: container).height
        let textHeight = usedHeight > 0 ? usedHeight : manager.defaultLineHeight(for: editor.font ?? .systemFont(ofSize: 15))
        let availableHeight = bounds.height - cell.textInset.height * 2
        // NSTextView floors the origin to whole points. Round explicitly so a
        // fractional grid scale does not bias every edited cell upward.
        let inset = NSSize(width: 0, height: max(0, (availableHeight - textHeight) / 2).rounded())
        if editor.textContainerInset != inset { editor.textContainerInset = inset }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let editor = currentEditor() as? NSTextView, let editContext else { return }
        alignEditorContent(editor)
        reportPendingChanges(!editor.string.isLiterallyEqual(to: editContext.initialText))
    }

    func updateActiveFieldEditor(_ editor: NSTextView, for cell: MarkdownTableCellFieldCell) {
        _ = cell.setUpFieldEditorAttributes(editor)
        editor.isHorizontallyResizable = !cell.wraps
        if !cell.wraps {
            editor.textContainer?.size.width = editor.maxSize.width
        }
        // NSTextFieldCell applies its wrapping mode when editing begins. The
        // existing paragraph still clips if a save makes a short cell taller.
        let original = editor.typingAttributes[.paragraphStyle] as? NSParagraphStyle ?? .default
        let style = NSMutableParagraphStyle()
        style.setParagraphStyle(original)
        style.lineBreakMode = cell.wraps ? MarkdownTableGridLayout.cellLineBreakMode : .byClipping
        editor.typingAttributes[.paragraphStyle] = style
        if let storage = editor.textStorage {
            storage.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: storage.length))
        }
        alignEditorContent(editor)
    }
}

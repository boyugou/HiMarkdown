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
    func updateGridTextInset(for context: TableCellEditContext, cell padded: MarkdownTableCellFieldCell) {
        let scale = max(0.1, context.cellScale)
        // The frame is outset by one scaled border on each side (see
        // `makeTableCellContext`) so the opaque background covers the cell's grid
        // lines; add that border to the text inset so the editable text still
        // sits exactly where the grid drew the cell content.
        let border = MarkdownTableGridLayout.defaultBorder * scale
        padded.textInset = NSSize(
            width: context.horizontalPadding * scale + border,
            height: MarkdownTableGridLayout.defaultCellPadY * scale + border
        )
    }

    func applyGridAppearance(
        host: MarkdownTextView,
        context: TableCellEditContext,
        cell padded: MarkdownTableCellFieldCell
    ) {
        let scale = max(0.1, context.cellScale)
        padded.isEditable = true
        padded.isSelectable = true
        padded.alignment = Self.textAlignment(for: context.alignment)
        isBordered = false
        isBezeled = false
        // The field draws its own outline in the grid's border area.
        focusRingType = .none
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
        // Match the grid even when the saved cell fits on one line. The native
        // editor scrolls a longer draft within the fixed row until it is saved.
        padded.wraps = true
        usesSingleLineMode = false
        lineBreakMode = MarkdownTableGridLayout.cellLineBreakMode
        setAccessibilityLabel(L("Edit table cell"))
    }

    /// Refresh appearance without reinitializing the live NSTextFieldCell
    /// editor, which reapplies plain attributes to a formatted draft.
    func refreshGridEditorAppearance(
        _ editor: NSTextView, host: MarkdownTextView, context: TableCellEditContext,
        cell padded: MarkdownTableCellFieldCell
    ) {
        applyGridAppearance(host: host, context: context, cell: padded)
        editor.insertionPointColor = host.insertionPointColor
        editor.selectedTextAttributes = host.selectedTextAttributes
        if let fieldEditor = editor as? MarkdownTableNativeFieldEditor {
            fieldEditor.draftStyler.invalidate()
            fieldEditor.refreshDraftAppearance()
            fieldEditor.scheduleDraftUpdate()
        }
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
        // AppKit snaps the field editor's frame to screen pixels. The grid
        // lays out at its full column width, so a rounded-down editor can
        // push a whole word to the next line on a 1x display.
        let horizontalInset = min(cell.textInset.width, max(0, (bounds.width - 1) / 2))
        let content = bounds.insetBy(dx: horizontalInset, dy: 0)
        let contentWidth = max(1, content.width)
        let scale = window?.backingScaleFactor ?? 1
        let width = ceil(contentWidth * scale) / scale
        container.widthTracksTextView = false
        if container.size.width != width { container.size.width = width }
        manager.ensureLayout(for: container)
        let usedHeight = manager.usedRect(for: container).height
        let lineHeight = manager.defaultLineHeight(for: editor.font ?? .systemFont(ofSize: 15))
        let textHeight = usedHeight > 0 ? usedHeight : lineHeight
        // A compact rendered row can have less than one native line of space
        // after padding and AppKit's pixel snapping. Give that line room
        // inside the existing row, with one physical pixel at each edge.
        if let clip = editor.superview as? NSClipView, clip.superview === self {
            let height = min(bounds.height, lineHeight + 2 / scale)
            var frame = clip.frame
            // During a resize AppKit can keep the old clip inset even after
            // the field's measured padding has changed.
            frame.origin.x = content.minX
            frame.size.width = contentWidth
            if frame.height < height {
                frame.origin.y = max(bounds.minY, min(frame.midY - height / 2, bounds.maxY - height))
                frame.size.height = height
            }
            if frame != clip.frame { clip.frame = frame }
        }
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
}

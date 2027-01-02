import AppKit
import UniformTypeIdentifiers

extension MarkdownTextView {
    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)), isEditable, markdownContainer != nil,
           activeTableCellField == nil,
           Self.pasteboardCanPasteImage(.general) {
            return selectedRanges.count == 1
        }
        return super.validateMenuItem(menuItem)
    }

    override func paste(_ sender: Any?) {
        guard !pasteMarkdown(from: .general) else { return }
        isPerformingPaste = true
        defer { isPerformingPaste = false }
        super.paste(sender)
    }

    @discardableResult
    func pasteMarkdown(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable else { return false }
        guard markdownContainer?.resolveWorkspaceRevealBeforeInput() != false else { return true }
        isPerformingPaste = true
        defer { isPerformingPaste = false }
        if let field = activeTableCellField,
           markdownContainer?.pasteSanitizedIntoCell(field, from: pasteboard) == true {
            return true
        }

        if let container = markdownContainer,
           selectedRanges.contains(where: { !container.allowsImageInsertion(at: $0.rangeValue) }) {
            _ = container.pastePlainText(from: pasteboard)
            return true
        }

        if let container = markdownContainer {
            let imageURLs = Self.imageURLs(from: pasteboard)
            if !imageURLs.isEmpty, selectedRanges.count != 1 {
                return true
            }
            if selectedRanges.count == 1 {
                let selected = selectedRanges[0].rangeValue
                if imageURLs.count == 1, let url = imageURLs.first,
                   container.pasteImageFileInUntitledDocument(url, replacing: selected) {
                    return true
                }
                if container.handleDroppedImageFiles(imageURLs, replacing: selected) {
                    return true
                }
            }
        }

        if markdownContainer?.importImageData(from: pasteboard) == true {
            return true
        }

        if markdownContainer?.insertImageReferenceFromPasteboard(pasteboard) == true {
            return true
        }

        if let container = markdownContainer, container.pasteNeedsLiteralTextAtAnySelection() {
            return container.pastePlainText(from: pasteboard)
        }

        let selectedReplacementRanges = selectedRanges
            .map(\.rangeValue)
            .filter { $0.length > 0 }
        let sourceLength = (string as NSString).length
        if let selectionPlan = MarkdownSelectionReplacementPlan(
               ranges: selectedReplacementRanges,
               replacementLength: 0,
               sourceLength: sourceLength
           ),
           markdownContainer?.insertLinkFromPasteboard(replacing: selectionPlan, pasteboard: pasteboard) == true {
            return true
        }

        if markdownContainer?.pasteFormattedText(from: pasteboard) == true { return true }

        if markdownContainer?.pastePlainText(from: pasteboard) == true {
            return true
        }

        return false
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if !Self.imageURLs(from: sender.draggingPasteboard).isEmpty ||
            Self.pasteboardCarriesImageData(sender.draggingPasteboard) ||
            MarkdownImageDropResolver.imageURL(from: sender.draggingPasteboard) != nil ||
            MarkdownFileDropResolver.fileURL(from: sender.draggingPasteboard) != nil {
            return .copy
        }

        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if !Self.imageURLs(from: sender.draggingPasteboard).isEmpty ||
            Self.pasteboardCarriesImageData(sender.draggingPasteboard) ||
            MarkdownImageDropResolver.imageURL(from: sender.draggingPasteboard) != nil ||
            MarkdownFileDropResolver.fileURL(from: sender.draggingPasteboard) != nil {
            return .copy
        }

        return super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        let point = convert(sender.draggingLocation, from: nil)
        // The raw insertion index can resolve inside a frozen marker run
        // (`- [ ] `, `# `, `> ` render near-zero-width) — the same indices
        // the click/caret snap exists for. Inserting there corrupts the
        // marker; redirect to the content start, like clicks do.
        let rawLocation = characterIndexForInsertion(at: point)
        let markerRedirected = frozenBlockMarkupCaretRedirect(forCharacterIndex: rawLocation) ?? rawLocation
        // A drop onto a rendered table grid or a concealed block construct
        // resolves inside its hidden source (the same indices the caret
        // normalizers guard); splicing markup there corrupts the construct.
        // Relocate the insertion past the block.
        let characterLocation = dropIndexRedirectedPastConcealedBlock(markerRedirected)
        if Self.pasteboardCanPasteImage(pasteboard),
           markdownContainer?.allowsImageInsertion(at: NSRange(location: characterLocation, length: 0)) == false {
            return false
        }

        if let container = markdownContainer,
           container.handleDroppedImageFiles(Self.imageURLs(from: pasteboard), at: characterLocation) {
            return true
        }

        if let imageURL = MarkdownImageDropResolver.imageURL(from: pasteboard) {
            return markdownContainer?.insertImageReference(for: imageURL, at: characterLocation) == true
        }

        if Self.pasteboardCarriesImageData(pasteboard),
           markdownContainer?.importImageData(
               from: pasteboard,
               replacing: NSRange(location: characterLocation, length: 0)
           ) == true {
            return true
        }

        guard let url = MarkdownFileDropResolver.fileURL(from: pasteboard) else {
            isPerformingDrop = true
            defer { isPerformingDrop = false }
            return super.performDragOperation(sender)
        }

        NotificationCenter.default.post(name: .openHiMarkdownFileURL, object: url)
        return true
    }

    static func imageURLs(from pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        return urls.filter { $0.isFileURL && MarkdownImageImporter.isImageURL($0) }
    }

    static func pasteboardCarriesImageData(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadItem(withDataConformingToTypes: [UTType.image.identifier])
    }

    static func pasteboardCanPasteImage(_ pasteboard: NSPasteboard) -> Bool {
        pasteboardCarriesImageData(pasteboard) || pasteboard.canReadObject(
            forClasses: [NSURL.self],
            options: [
                .urlReadingFileURLsOnly: true,
                .urlReadingContentsConformToTypes: [UTType.image.identifier]
            ]
        )
    }
}

extension MarkdownTextView {
    /// Moves a drop insertion index that falls inside a frozen table's
    /// source (carrier or concealed rows) or inside a concealed-construct
    /// carrier line to just past that block, so dropped markup lands
    /// between blocks instead of splicing into hidden source.
    func dropIndexRedirectedPastConcealedBlock(_ location: Int) -> Int {
        guard let textStorage, location >= 0, location <= textStorage.length else { return location }
        // Frozen table: the parser knows the whole block.
        if let table = MarkdownTableEditor.parseTableBlock(
               text: string, cursorLocation: min(location, max(0, textStorage.length - 1))
           ), NSLocationInRange(location, table.blockRange),
           table.blockRange.location < textStorage.length,
           let glyph = textStorage.attribute(
               .hiMarkdownBlockImageGlyph,
               at: table.blockRange.location,
               effectiveRange: nil
           ) as? MarkdownBlockImageGlyph,
           glyph.caretSkipsBlock {
            return NSMaxRange(table.blockRange)
        }
        // Concealed carrier line (math/mermaid/image preview): the carrier's
        // line reserves the image height; its source is hidden. Probe the
        // line start for a block-image glyph and skip to the line's end.
        let ns = string as NSString
        guard location < ns.length else { return location }
        let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
        if lineRange.location < textStorage.length,
           textStorage.attribute(.hiMarkdownBlockImageGlyph, at: lineRange.location, effectiveRange: nil) != nil {
            return NSMaxRange(lineRange)
        }
        return location
    }
}

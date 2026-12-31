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
        markdownContainer?.revealLinkedHeadingBeforeInput()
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
        prepareForBlockNavigation()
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
    /// Return the last content boundary, before the existing line ending.
    /// Image insertion uses that position to add a paragraph between blocks.
    func dropIndexRedirectedPastConcealedBlock(_ location: Int) -> Int {
        guard let textStorage, (0..<textStorage.length).contains(location),
              let container = markdownContainer, !container.sourceCodeMode else { return location }
        if let block = renderedBlockRange(at: location), NSLocationInRange(location, block) {
            return NSMaxRange(block)
        }

        let source = string as NSString
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let preview = textStorage.attribute(.hiMarkdownBlockImageGlyph, at: line.location, effectiveRange: nil) != nil
        if preview || codeFenceEdge(at: location) != nil,
           let block = container.currentFencedBlock(at: location, source: source) {
            return NSMaxRange(block)
        }
        return preview ? NSMaxRange(line) : location
    }
}

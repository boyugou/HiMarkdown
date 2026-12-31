import AppKit

extension MarkdownTextViewContainer {
    /// Pasting pixels, importing files and inserting references must all
    /// respect the writing line outside a rendered block.
    func insertImageMarkup(_ markup: String, replacing range: NSRange, actionName: String = "Insert Image") {
        if let paragraph = writingParagraph(in: range, forImage: true),
           case .edit(let edit) = MarkdownWritingTarget.paragraph(paragraph).replacing(with: markup) {
            applyStructuredReplacements(
                [(range: edit.replacementRange, replacement: edit.replacementString)],
                selectedRangeAfterEdit: edit.selectedRangeAfterEdit, actionName: actionName,
                revealsSelectionAfterEdit: true
            )
            return
        }
        apply(
            replacementString: markup,
            replacementRange: range,
            selectedRangeAfterEdit: NSRange(location: range.location + markup.utf16.count, length: 0),
            actionName: actionName
        )
    }

    func allowsImageInsertion(at range: NSRange) -> Bool {
        inlineCodeSpans(touching: clampedRange(range, in: textView.string)).isEmpty
    }

    func insertImageReference(for imageURL: URL, at characterLocation: Int) -> Bool {
        insertImageReference(
            for: imageURL,
            replacementRange: NSRange(location: characterLocation, length: 0),
            altText: nil
        )
    }

    /// Imports image files into the document's sibling `assets/` folder and
    /// inserts `![](relativePath)` references at `characterLocation`. Returns
    /// `true` if at least one image was imported and inserted. Unsaved
    /// documents prompt the user to save first because there is no stable
    /// anchor for the sibling assets folder.
    @discardableResult
    func importImageFiles(_ imageURLs: [URL], at characterLocation: Int) -> Bool {
        importImageFiles(imageURLs, replacing: NSRange(location: characterLocation, length: 0))
    }

    @discardableResult
    func importImageFiles(_ imageURLs: [URL], replacing replacementRange: NSRange) -> Bool {
        let filtered = imageURLs.filter { $0.isFileURL && MarkdownImageImporter.isImageURL($0) }
        guard !filtered.isEmpty, allowsImageInsertion(at: replacementRange) else {
            return false
        }

        let behavior = EditorPreferences.imageInsertBehavior()
        // Base64 embedding and in-place references need no on-disk anchor; only
        // the copy behaviors require a saved document.
        if documentURL == nil, behavior.requiresDocumentAnchor {
            presentImageImportUnsavedDocumentAlert()
            return false
        }

        let range = clampedRange(replacementRange, in: textView.string)
        let selectedAltText = importedImageSelectedText(in: range, imageCount: filtered.count)

        var pieces: [String] = []
        var copyFailed = false
        for url in filtered {
            pieces.append(importedImageMarkup(
                for: url,
                behavior: behavior,
                selectedAltText: selectedAltText,
                copyFailed: &copyFailed
            ))
        }

        if copyFailed {
            presentImageImportCopyFailedAlert()
        }

        guard !pieces.isEmpty else {
            return false
        }

        let markup = pieces.joined(separator: preferredInsertionLineEnding)
        insertImageMarkup(markup, replacing: range, actionName: pieces.count > 1 ? "Insert Images" : "Insert Image")
        return true
    }

    /// Markup for one imported image under the chosen `behavior`: copy into the
    /// assets folder / next to the document, reference the file in place, or
    /// embed it inline as base64. A failed copy (or a non-embeddable type under
    /// the base64 behavior) falls back to copy-to-assets / an in-place reference
    /// and flags `copyFailed` so the caller can warn.
    private func importedImageMarkup(
        for url: URL,
        behavior: ImageInsertBehavior,
        selectedAltText: String?,
        copyFailed: inout Bool
    ) -> String {
        let stem = url.deletingPathExtension().lastPathComponent

        switch behavior {
        case .referenceInPlace:
            return MarkdownImageDropResolver.markdownImageMarkup(
                for: url,
                documentURL: documentURL,
                altText: selectedAltText
            )

        case .embedAsBase64:
            if let dataURL = MarkdownImageImporter.base64DataURL(for: url) {
                let alt = MarkdownImageAltText.normalizedOptional(selectedAltText) ?? MarkdownImageAltText
                    .normalized(stem)
                // No percent-encoding: a data: URL's base64 payload must be emitted verbatim.
                return "![\(alt)](\(dataURL))"
            }
            // Non-raster (e.g. SVG) or unreadable — fall back to copying.
            return copiedImageMarkup(
                for: url,
                folderName: EditorPreferences.imageAssetsFolderName(),
                stem: stem,
                selectedAltText: selectedAltText,
                copyFailed: &copyFailed
            )

        case .copyToAssetsFolder:
            return copiedImageMarkup(
                for: url,
                folderName: EditorPreferences.imageAssetsFolderName(),
                stem: stem,
                selectedAltText: selectedAltText,
                copyFailed: &copyFailed
            )

        case .copyToDocumentFolder:
            return copiedImageMarkup(
                for: url,
                folderName: "",
                stem: stem,
                selectedAltText: selectedAltText,
                copyFailed: &copyFailed
            )
        }
    }

    private func copiedImageMarkup(
        for url: URL,
        folderName: String,
        stem: String,
        selectedAltText: String?,
        copyFailed: inout Bool
    ) -> String {
        if let relative = MarkdownImageImporter.importImage(at: url, alongside: documentURL, folderName: folderName) {
            return MarkdownImportedImageReference.markup(
                relativePath: relative,
                fallbackAltStem: stem,
                selectedAltText: selectedAltText
            )
        }
        copyFailed = true
        return MarkdownImageDropResolver.markdownImageMarkup(
            for: url,
            documentURL: documentURL,
            altText: selectedAltText
        )
    }

    // Shared with the pasteboard-bytes path in +PastedImageData.swift.
    func importedImageSelectedText(in replacementRange: NSRange, imageCount: Int) -> String? {
        guard imageCount == 1, replacementRange.length > 0 else {
            return nil
        }

        return (textView.string as NSString).substring(with: replacementRange)
    }

    func clampedRange(_ range: NSRange, in string: String) -> NSRange {
        let length = (string as NSString).length
        let location = max(0, min(range.location, length))
        let replacementLength = max(0, min(range.length, length - location))
        return NSRange(location: location, length: replacementLength)
    }

    private var preferredInsertionLineEnding: String {
        if let lineEnding = preferredLineEnding.stringValue {
            return lineEnding
        }

        return LineEnding.detect(in: textView.string).stringValue ?? "\n"
    }

    @discardableResult
    func handleDroppedImageFiles(_ imageURLs: [URL], at characterLocation: Int) -> Bool {
        handleDroppedImageFiles(imageURLs, replacing: NSRange(location: characterLocation, length: 0))
    }

    @discardableResult
    func handleDroppedImageFiles(_ imageURLs: [URL], replacing replacementRange: NSRange) -> Bool {
        guard !imageURLs.isEmpty, allowsImageInsertion(at: replacementRange) else { return false }
        switch DroppedImageFileHandling.decision(
            for: imageURLs,
            documentURL: documentURL,
            behavior: EditorPreferences.imageInsertBehavior()
        ) {
        case .ignore:
            return false
        case .promptForSave:
            presentImageImportUnsavedDocumentAlert()
            return true
        case .importFiles(let filtered):
            _ = importImageFiles(filtered, replacing: replacementRange)
            return true
        }
    }

    func insertImageReferenceReplacingSelection(for imageURL: URL) -> Bool {
        guard let selectedRange = singleSelectedRange() else {
            return false
        }

        let selectedText = (textView.string as NSString).substring(with: selectedRange)
        return insertImageReference(for: imageURL, replacementRange: selectedRange, altText: selectedText)
    }

    func insertImageReferenceFromPasteboard(_ pasteboard: NSPasteboard = .general) -> Bool {
        guard let imageURL = MarkdownImageDropResolver.imageURL(from: pasteboard) else { return false }
        return insertImageReferenceReplacingSelection(for: imageURL)
    }

    func insertSelectedImageFileReference() -> Bool {
        guard let selectedRange = singleSelectedRange(), allowsImageInsertion(at: selectedRange),
              let imageURL = selectImageURL() else {
            return false
        }

        let selectedText = (textView.string as NSString).substring(with: selectedRange)
        return insertImageReference(for: imageURL, replacementRange: selectedRange, altText: selectedText)
    }

    func presentImageImportUnsavedDocumentAlert() {
        let error = NSError(
            domain: "HiMarkdown.ImageImport",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "The document has not been saved yet."]
        )
        AlertPresenter.presentError(
            error,
            messageOverride: "Save your document first",
            informativeOverride: "Hi Markdown saves dropped images next to the document file. Save this document and try again.",
            on: textView.window
        )
    }

    func presentImageImportCopyFailedAlert() {
        let error = NSError(
            domain: "HiMarkdown.ImageImport",
            code: 2,
            userInfo: [
                NSLocalizedDescriptionKey: "Hi Markdown could not copy the image into the document's assets folder."
            ]
        )
        AlertPresenter.presentError(
            error,
            messageOverride: "Couldn’t import image",
            on: textView.window
        )
    }

    func insertImageReference(for imageURL: URL, replacementRange: NSRange, altText: String?) -> Bool {
        guard allowsImageInsertion(at: replacementRange) else { return false }
        let markup = MarkdownImageDropResolver.markdownImageMarkup(
            for: imageURL,
            documentURL: documentURL,
            altText: altText
        )
        insertImageMarkup(markup, replacing: clampedRange(replacementRange, in: textView.string))
        return true
    }
}

import AppKit

extension MarkdownTextViewContainer {
    /// Inserts pasteboard image bytes at the current selection under the chosen
    /// `ImageInsertBehavior`. Returns `true` when image data was handled,
    /// including recoverable failures that should not fall through to native
    /// paste insertion. Returns `false` only when the pasteboard carries no
    /// recognizable image bytes.
    @discardableResult
    func importImageData(from pasteboard: NSPasteboard) -> Bool {
        // With multiple insertion points the destination is ambiguous, so consume
        // the paste (report it handled) without inserting — crucially without
        // falling through to native paste, which would drop an NSTextAttachment
        // and break source fidelity. A single selection inserts normally.
        guard let selected = singleSelectedRange() else {
            return pasteboardImagePayload(pasteboard) != nil
        }
        return importImageData(from: pasteboard, replacing: selected)
    }

    @discardableResult
    func importImageData(from pasteboard: NSPasteboard, replacing replacementRange: NSRange) -> Bool {
        guard let payload = pasteboardImagePayload(pasteboard) else {
            return false
        }

        let range = clampedRange(replacementRange, in: textView.string)
        let selectedAltText = importedImageSelectedText(in: range, imageCount: 1)

        guard let markup = pastedImageMarkup(for: payload, selectedAltText: selectedAltText) else {
            // pastedImageMarkup presented the relevant alert (unsaved document
            // or write failure); the paste is still considered handled.
            return true
        }

        let insertedLength = (markup as NSString).length
        apply(
            replacementString: markup,
            replacementRange: range,
            selectedRangeAfterEdit: NSRange(location: range.location + insertedLength, length: 0),
            actionName: "Insert Image"
        )
        return true
    }

    /// Markup for pasted image bytes under the chosen `behavior`. Base64 embeds
    /// the bytes inline (self-contained, no document anchor needed). Every other
    /// behavior persists the bytes next to the document — pasted bytes have no
    /// source file to reference in place — so it needs a saved document and
    /// copies into the assets folder (or the document's own folder). Presents an
    /// alert and returns nil on an unsaved document or a write failure.
    private func pastedImageMarkup(
        for payload: (data: Data, extension: String),
        selectedAltText: String?
    ) -> String? {
        let behavior = EditorPreferences.imageInsertBehavior()

        if behavior == .embedAsBase64,
           let dataURL = MarkdownImageImporter.base64DataURL(forData: payload.data, suggestedExtension: payload.extension) {
            let alt = MarkdownImageAltText.normalizedOptional(selectedAltText) ?? MarkdownImageAltText.normalized("image")
            // No percent-encoding: a data: URL's base64 payload is emitted verbatim.
            return "![\(alt)](\(dataURL))"
        }

        guard documentURL != nil else {
            presentImageImportUnsavedDocumentAlert()
            return nil
        }

        let folderName = behavior == .copyToDocumentFolder ? "" : EditorPreferences.imageAssetsFolderName()
        guard let relative = MarkdownImageImporter.saveImageData(
            payload.data,
            suggestedExtension: payload.extension,
            alongside: documentURL,
            folderName: folderName
        ) else {
            presentImageImportCopyFailedAlert()
            return nil
        }

        let altStem = ((relative as NSString).lastPathComponent as NSString).deletingPathExtension
        return MarkdownImportedImageReference.markup(
            relativePath: relative,
            fallbackAltStem: altStem,
            selectedAltText: selectedAltText
        )
    }

    private func pasteboardImagePayload(_ pasteboard: NSPasteboard) -> (data: Data, extension: String)? {
        let types = pasteboard.types ?? []

        if types.contains(.png), let data = pasteboard.data(forType: .png) {
            return (data, "png")
        }

        if types.contains(.tiff), let tiff = pasteboard.data(forType: .tiff) {
            if let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                return (png, "png")
            }
            return (tiff, "tiff")
        }

        if let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return (png, "png")
        }

        return nil
    }
}

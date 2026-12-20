import AppKit
import MarkdownExport
import UniformTypeIdentifiers

extension MarkdownTextViewContainer {
    /// Keep image data in the Markdown document model. A multi-caret paste has
    /// no single attachment destination and is consumed without editing.
    @discardableResult
    func importImageData(from pasteboard: NSPasteboard) -> Bool {
        guard let payload = pasteboardImagePayload(pasteboard) else { return false }
        if let selected = singleSelectedRange() {
            guard allowsImageInsertion(at: selected) else { return false }
            insertPastedImage(payload, replacing: selected)
        }
        return true
    }

    @discardableResult
    func importImageData(from pasteboard: NSPasteboard, replacing replacementRange: NSRange) -> Bool {
        guard allowsImageInsertion(at: replacementRange),
              let payload = pasteboardImagePayload(pasteboard) else { return false }
        insertPastedImage(payload, replacing: replacementRange)
        return true
    }

    /// Finder's file-only pasteboard can carry a readable raster even when
    /// there is no saved document folder to receive the copy.
    func pasteImageFileInUntitledDocument(_ url: URL, replacing range: NSRange) -> Bool {
        guard documentURL == nil, EditorPreferences.imageInsertBehavior().requiresDocumentAnchor,
              allowsImageInsertion(at: range),
              let data = SecurityScopedFileAccess().withAccess(to: url, { try? Data(contentsOf: url) }),
              let payload = MarkdownPastedImage(data: data) else { return false }
        insertPastedImage(payload, replacing: range)
        return true
    }

    private func insertPastedImage(_ payload: MarkdownPastedImage, replacing replacementRange: NSRange) {
        let range = clampedRange(replacementRange, in: textView.string)
        let selectedAltText = importedImageSelectedText(in: range, imageCount: 1)
        let markup = pastedImageMarkup(for: payload, selectedAltText: selectedAltText)

        apply(
            replacementString: markup,
            replacementRange: range,
            selectedRangeAfterEdit: NSRange(location: range.location + (markup as NSString).length, length: 0),
            actionName: "Insert Image"
        )
    }

    private func pastedImageMarkup(for payload: MarkdownPastedImage, selectedAltText: String?) -> String {
        let behavior = EditorPreferences.imageInsertBehavior()
        let folderName = behavior == .copyToDocumentFolder ? "" : EditorPreferences.imageAssetsFolderName()
        if behavior != .embedAsBase64,
           let relative = MarkdownImageImporter.saveImageData(
               payload.data, suggestedExtension: payload.fileExtension, alongside: documentURL, folderName: folderName
           ) {
            let altStem = ((relative as NSString).lastPathComponent as NSString).deletingPathExtension
            return MarkdownImportedImageReference.markup(
                relativePath: relative, fallbackAltStem: altStem, selectedAltText: selectedAltText
            )
        }

        // An untitled document or a sandboxed file whose folder is unavailable
        // can still save a complete image by embedding it in the Markdown.
        let alt = MarkdownImageAltText.normalizedOptional(selectedAltText) ?? "image"
        return "![\(alt)](\(payload.embeddedDestination))"
    }

    private func pasteboardImagePayload(_ pasteboard: NSPasteboard) -> MarkdownPastedImage? {
        let types = (pasteboard.types ?? []).filter {
            UTType($0.rawValue)?.conforms(to: .image) == true
        }
        for type in [.png] + types.filter({ $0 != .png && $0 != .tiff }) + [.tiff] {
            if let data = pasteboard.data(forType: type), let image = MarkdownPastedImage(data: data) {
                return image
            }
        }

        guard !types.isEmpty, let image = NSImage(pasteboard: pasteboard),
              let data = image.tiffRepresentation else { return nil }
        return MarkdownPastedImage(data: data)
    }
}

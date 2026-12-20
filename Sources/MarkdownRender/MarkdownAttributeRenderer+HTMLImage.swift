import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Renders a lone `<img>` raw-HTML block as an inline image preview when the
    /// block is concealed (caret outside) and the image resolves, honoring the
    /// tag's `width`/`height`. Returns `true` when handled; `false` leaves the
    /// caller to apply the raw-HTML metadata styling (caret inside the block,
    /// the block isn't a lone `<img>`, or the image can't be loaded — in which
    /// case the raw tag stays visible/editable).
    func applyHTMLImageBlockIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        width: CGFloat,
        imageBaseURL: URL?,
        visibilityPolicy: MarkupVisibilityPolicy
    ) -> Bool {
        let ns = source as NSString
        guard width > 0,
              block.sourceRange.location != NSNotFound,
              block.sourceRange.length > 0,
              NSMaxRange(block.sourceRange) <= ns.length,
              let parsed = MarkdownHTMLImageTag.parse(ns.substring(with: block.sourceRange)),
              let preview = imagePreview(
                  destination: parsed.src,
                  width: width,
                  imageBaseURL: imageBaseURL,
                  requestedSize: (parsed.width, parsed.height),
                  loadsPreview: visibilityPolicy.visibility(for: block) == .concealed,
                  onPermissionDenied: { folder in
                      attributed.addAttribute(
                          .hiMarkdownImageNeedsFolderAccess,
                          value: folder,
                          range: NSRange(location: block.sourceRange.location, length: 1)
                      )
                  }
              ) else {
            return false
        }

        let range = block.sourceRange
        attributed.addAttributes([
            .hiMarkdownImagePreview: preview,
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: max(1, preview.bounds.height))
        ], range: NSRange(location: range.location, length: 1))

        if range.length > 1 {
            // Collapse the rest of the raw `<img …>` source under the preview
            // (same treatment as a concealed Markdown image's trailing source).
            let collapsed = NSMutableParagraphStyle()
            collapsed.lineBreakMode = .byCharWrapping
            collapsed.maximumLineHeight = 0.01
            collapsed.minimumLineHeight = 0.01
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .paragraphStyle: collapsed
            ], range: NSRange(location: range.location + 1, length: range.length - 1))
        }
        return true
    }
}

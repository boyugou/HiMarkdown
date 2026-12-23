import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Renders a lone `<img>` raw-HTML block as a picture, or as the panel that
    /// says why it is missing, honoring the tag's `width`/`height`. Returns
    /// `true` when handled; `false` leaves the caller to apply the raw-HTML
    /// styling (the caret is inside the block, or it isn't a lone `<img>`).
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
              NSMaxRange(block.sourceRange) <= ns.length else { return false }
        guard let parsed = MarkdownHTMLImageTag.parse(ns.substring(with: block.sourceRange)),
              let lookup = lookUpPicture(
                  at: parsed.src,
                  imageBaseURL: imageBaseURL,
                  loadsPreview: visibilityPolicy.visibility(for: block) == .concealed,
                  onPermissionDenied: { folder in
                      attributed.addAttribute(
                          .hiMarkdownImageNeedsFolderAccess,
                          value: folder,
                          range: NSRange(location: block.sourceRange.location, length: 1)
                      )
                  }
              ) else { return false }
        let preview = switch lookup {
        case .picture(let image):
            MarkdownImagePreview(
                image: image,
                bounds: fittedImageBounds(
                    for: image.size, availableWidth: width, requestedSize: (parsed.width, parsed.height)
                ),
                altText: parsed.alt
            )
        case .missing(let reason):
            MarkdownImagePreview(
                missing: missingPicture(reason, altText: parsed.alt, destination: parsed.src, isLabel: false),
                width: width,
                distanceToAddress: parsed.srcEnd
            )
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

import Foundation
import CoreGraphics

/// Pure geometry for the Finder / Quick Look thumbnail the `.md` thumbnail
/// extension draws. The thumbnail is a synthetic "document page" — a bordered
/// card with a title line and a few dimmed body lines — rather than a rendered
/// WebView snapshot, because thumbnails are requested in bulk while scrolling a
/// folder and must be cheap to produce.
///
/// This type only computes rectangles and font sizes for a given canvas; the
/// extension performs the actual Core Graphics drawing. Keeping the arithmetic
/// separate makes it unit-testable without a graphics context.
public struct QuickLookThumbnailLayout: Equatable {
    /// The white "page" card, inset from the canvas edge so a thin border and
    /// drop of background show around it.
    public let pageRect: CGRect
    /// A short accent rule under the title, evoking a heading underline.
    public let accentRuleRect: CGRect
    /// Where the document title is drawn (single line, clipped).
    public let titleRect: CGRect
    /// One rect per body line, top-to-bottom, already clamped to the number
    /// that fit above the page's bottom padding.
    public let bodyLineRects: [CGRect]
    /// Point size for the title text.
    public let titleFontSize: CGFloat
    /// Point size for the dimmed body text.
    public let bodyFontSize: CGFloat
    /// Corner radius for the page card.
    public let cornerRadius: CGFloat

    /// Computes the layout for a canvas of `canvasSize`, laying out up to
    /// `requestedBodyLines` body lines (fewer if they do not fit).
    ///
    /// All returned rectangles are contained within `canvasSize`, ordered
    /// top-to-bottom (title above every body line, body lines strictly
    /// descending), and non-overlapping. `bodyLineRects.count` is
    /// `min(requestedBodyLines, linesThatFit)` and never negative.
    public static func compute(canvasSize: CGSize, requestedBodyLines: Int) -> QuickLookThumbnailLayout {
        let w = max(canvasSize.width, 1)
        let h = max(canvasSize.height, 1)

        // The page card fills the canvas minus a small uniform margin.
        let margin = (min(w, h) * 0.06).rounded()
        let pageRect = CGRect(x: margin, y: margin, width: w - margin * 2, height: h - margin * 2)
        let cornerRadius = min(pageRect.width, pageRect.height) * 0.06

        // Content is inset inside the page card.
        let padX = pageRect.width * 0.12
        let padY = pageRect.height * 0.11
        let contentRect = pageRect.insetBy(dx: padX, dy: padY)

        let titleFontSize = max(contentRect.height * 0.11, 6)
        let bodyFontSize = max(contentRect.height * 0.06, 4)

        // Title occupies the top of the content area. Rects use a top-left
        // origin convention (y grows downward); the drawer flips as needed.
        let titleHeight = titleFontSize * 1.25
        let titleRect = CGRect(
            x: contentRect.minX,
            y: contentRect.minY,
            width: contentRect.width,
            height: titleHeight
        )

        let accentRuleHeight = max(titleFontSize * 0.14, 1)
        let accentRuleRect = CGRect(
            x: contentRect.minX,
            y: titleRect.maxY + titleFontSize * 0.35,
            width: contentRect.width * 0.42,
            height: accentRuleHeight
        )

        // Body lines start below the accent rule and step down by a fixed
        // line pitch until they would cross the content's bottom edge.
        let lineHeight = bodyFontSize * 1.15
        let linePitch = lineHeight + bodyFontSize * 0.7
        let firstLineTop = accentRuleRect.maxY + bodyFontSize * 1.1

        var bodyLineRects: [CGRect] = []
        let cap = max(requestedBodyLines, 0)
        var index = 0
        while index < cap {
            let top = firstLineTop + CGFloat(index) * linePitch
            if top + lineHeight > contentRect.maxY { break }
            // The last drawn line is shortened, the way a paragraph's final
            // line rarely fills the measure.
            let isLast = (index == cap - 1)
            let width = isLast ? contentRect.width * 0.66 : contentRect.width
            bodyLineRects.append(CGRect(x: contentRect.minX, y: top, width: width, height: lineHeight))
            index += 1
        }

        return QuickLookThumbnailLayout(
            pageRect: pageRect,
            accentRuleRect: accentRuleRect,
            titleRect: titleRect,
            bodyLineRects: bodyLineRects,
            titleFontSize: titleFontSize,
            bodyFontSize: bodyFontSize,
            cornerRadius: cornerRadius
        )
    }

    /// A page-shaped canvas size (portrait, roughly US-Letter proportioned)
    /// that fits within `maximumSize` while preserving that aspect. Quick Look
    /// hands the thumbnail provider a maximum bounding size; drawing into a
    /// page-proportioned sub-rect reads as "a document" rather than a stretched
    /// tile.
    public static func pageCanvasSize(fitting maximumSize: CGSize) -> CGSize {
        let aspect: CGFloat = 8.5 / 11.0  // width / height, portrait page
        let maxW = max(maximumSize.width, 1)
        let maxH = max(maximumSize.height, 1)
        // Fit a portrait page inside the bounding box.
        var height = maxH
        var width = height * aspect
        if width > maxW {
            width = maxW
            height = width / aspect
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}

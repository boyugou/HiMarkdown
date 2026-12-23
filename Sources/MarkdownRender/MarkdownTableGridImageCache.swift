import MarkdownCore
import PlatformKit

/// Caches compact grid images by cells, alignment, column width and scale.
/// Also retains the most recent tall layout for repeated rendering passes.
///
/// Cross-display limitation: the backing scale is a snapshot of the main
/// screen taken when a key is built. Moving the window to a display with a
/// different DPI does not re-key on its own; a re-render at the new width (the
/// common trigger, since columns resize) rebuilds at the new scale, but a
/// pure same-width move to a different-DPI display reuses the prior-scale
/// image until the next width change. Keying on width is what bounds the cache;
/// adding live display tracking would require the cache to observe screen
/// changes, which it deliberately does not.
public final class MarkdownTableGridImageCache {
    public struct Key: Hashable {
        let cells: [[String]]
        let alignments: [MarkdownColumnAlignment]
        /// A headerless grid draws no header band and its `cells[0]` (a
        /// synthesized empty header) is dropped. Part of the identity so a
        /// headerless table never reuses the image of a headed table whose
        /// literal header row happens to be empty (identical `cells`).
        let isHeaderless: Bool
        /// The definitions its formulas use; see `MathDefinitions`.
        let mathDefinitions: [String]
        /// The numbers of the notes, if a cell refers to one.
        let footnoteNumbers: MarkdownFootnoteNumbers?
        /// Bucketed column width in device pixels. The bucket lets nearby
        /// resize widths reuse one image; the image itself is rasterized at the
        /// caller's exact requested width (`rasterWidth`), so the common draw is
        /// 1:1 rather than a resample of a bucket-rounded image.
        let contentWidthBucketPixels: Int
        /// Backing scale snapshot the image is rasterized at, so a key built on
        /// a 2x display never collides with the 1x image of the same table.
        let scalePercent: Int

        /// The exact width (points) the image should be rasterized at, before
        /// bucketing. Not part of the cache identity.
        let rasterWidth: CGFloat
        /// Backing scale the image should be rasterized at. Not part of the
        /// cache identity (folded into `scalePercent`).
        let scale: CGFloat

        init(
            cells: [[String]],
            alignments: [MarkdownColumnAlignment],
            contentWidth: CGFloat,
            scaleMultiplier: CGFloat = 1,
            isHeaderless: Bool = false,
            mathDefinitions: [String] = [],
            footnoteNumbers: MarkdownFootnoteNumbers? = nil
        ) {
            self.cells = cells
            self.alignments = alignments
            self.isHeaderless = isHeaderless
            self.mathDefinitions = mathDefinitions
            self.footnoteNumbers = footnoteNumbers
            // Rasterize at the display scale times the canvas magnification, so a
            // pinch-zoomed grid re-bakes with enough pixels to stay crisp instead
            // of the magnification transform stretching a display-scale bitmap.
            let scale = PlatformScreen.mainScale * max(1, scaleMultiplier)
            self.scale = scale
            self.scalePercent = max(1, Int((scale * 100).rounded()))
            self.rasterWidth = max(0, contentWidth)
            self.contentWidthBucketPixels = Self.quantizedPixels(for: contentWidth, scale: scale)
        }

        public static func == (lhs: Key, rhs: Key) -> Bool {
            lhs.contentWidthBucketPixels == rhs.contentWidthBucketPixels
                && lhs.scalePercent == rhs.scalePercent
                && lhs.isHeaderless == rhs.isHeaderless
                && lhs.mathDefinitions == rhs.mathDefinitions
                && lhs.footnoteNumbers == rhs.footnoteNumbers
                && lhs.alignments == rhs.alignments
                && lhs.cells == rhs.cells
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(contentWidthBucketPixels)
            hasher.combine(scalePercent)
            hasher.combine(isHeaderless)
            hasher.combine(mathDefinitions)
            hasher.combine(footnoteNumbers)
            hasher.combine(alignments)
            hasher.combine(cells)
        }

        private static func quantizedPixels(for contentWidth: CGFloat, scale: CGFloat) -> Int {
            let pixels = max(1, Int((contentWidth * scale).rounded()))
            let bucketSize = 32
            return max(bucketSize, ((pixels + bucketSize - 1) / bucketSize) * bucketSize)
        }
    }

    struct Raster {
        let image: PlatformImage
        let width: CGFloat
        let layout: MarkdownTableGridLayout?
        let drawing: MarkdownTableDrawing?
    }

    private let storage: LRUCache<Key, Raster>
    // Keep the most recent tall layout for repeated paint passes at the same width.
    private var tallGrid: (key: Key, drawing: MarkdownTableDrawing)?

    func tallDrawing(for key: Key) -> MarkdownTableDrawing? {
        guard let tallGrid, tallGrid.key == key, tallGrid.key.rasterWidth == key.rasterWidth else { return nil }
        return tallGrid.drawing
    }

    func insertTallDrawing(_ drawing: MarkdownTableDrawing, for key: Key) {
        tallGrid = (key, drawing)
    }

    public init(capacity: Int = 96) {
        self.storage = LRUCache(capacity: capacity)
    }

    public func image(for key: Key) -> PlatformImage? {
        raster(for: key)?.image
    }

    func raster(for key: Key) -> Raster? {
        storage.value(forKey: key)
    }

    public func insert(_ image: PlatformImage, for key: Key, layout: MarkdownTableGridLayout? = nil) {
        storage.insert(Raster(image: image, width: key.rasterWidth, layout: layout, drawing: nil), forKey: key)
    }

    func insert(_ image: PlatformImage, for key: Key, drawing: MarkdownTableDrawing) {
        storage.insert(
            Raster(image: image, width: key.rasterWidth, layout: drawing.layout, drawing: drawing),
            forKey: key
        )
    }

    /// Drops every cached grid. The cache key intentionally omits appearance
    /// (colors are baked into the raster), so a light/dark toggle that keeps the
    /// same cells/width/scale would otherwise return the prior appearance's
    /// image. `refreshRenderingForAppearanceChange` clears the cache to force a
    /// re-raster in the new appearance's colors.
    public func removeAll() {
        storage.removeAll()
        tallGrid = nil
    }
}

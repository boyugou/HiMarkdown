import PlatformKit

/// Cache key shared by the block- and inline-math image caches: the inputs that
/// fully determine a MathJax rasterization — the LaTeX body, the point size
/// (stored in milli-points so equal sizes hash equal across float jitter), and
/// the resolved text color packed as RGBA. The key is a pure function of the
/// render inputs, so a cache hit is always the image the renderer would have
/// produced for those inputs.
public struct MathImageCacheKey: Hashable {
    let latex: String
    let pointSizeMilliPoints: Int
    let colorRGBA: UInt32

    public init(latex: String, pointSize: CGFloat, color: PlatformColor) {
        self.latex = latex
        self.pointSizeMilliPoints = Int((pointSize * 1000).rounded())
        self.colorRGBA = color.packedRGBA
    }
}

import Foundation
import MarkdownCore
import PlatformKit

public struct EditorRenderSettings: Equatable, Sendable {
    public static let `default` = EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.25)

    /// Canonical clamp ranges for the render-affecting numeric settings. Defined
    /// here (not on the app's preferences model) so the renderer package owns
    /// them and stays free of app dependencies; `EditorPreferences` references
    /// these so the UI and the renderer agree on a single source of truth.
    public static let fontSizeRange: ClosedRange<Double> = 13...28
    /// Ceiling for the actually-rendered body size, wider than `fontSizeRange`
    /// (which bounds the reader's own size-slider/zoom UI and must stay
    /// unchanged there). iOS composes the slider's base value with
    /// `UIFontMetrics` Dynamic Type scaling before constructing
    /// `EditorRenderSettings`, and a large accessibility text-size setting can
    /// scale the result past 28 — this only widens the floor under that
    /// already-computed value, it never lets any UI control itself go past
    /// `fontSizeRange`.
    public static let scaledFontSizeRange: ClosedRange<Double> = 13...60
    public static let lineHeightRange: ClosedRange<Double> = 1.0...1.6
    public static let codeBlockTabWidthRange: ClosedRange<Int> = 1...8

    public private(set) var bodyFontSize: Double
    public let lineHeightMultiple: Double
    public let codeBlockTheme: CodeBlockTheme
    public let showsCodeBlockLineNumbers: Bool
    public let wrapsCodeBlockLines: Bool
    /// Spaces a literal tab renders as inside a code block (visual tab stop).
    public let codeBlockTabWidth: Int
    /// Font-family name for body text (headings, prose, emphasis). `nil` or an
    /// unresolvable name falls back to the system font.
    public let bodyFontName: String?
    /// Font-family name for code (fenced/indented blocks, inline code, source
    /// mode). `nil` or an unresolvable name falls back to the monospaced system
    /// font.
    public let codeFontName: String?
    /// Resolves themeable colors (text, background, accent, code, …). The
    /// default `.system` palette returns the system semantic colors, preserving
    /// the unthemed appearance.
    public let palette: ThemePalette
    /// When true, the markup of otherwise-frozen simple blocks (heading `#`,
    /// list markers) reveals while the caret is on the line, so the raw source
    /// can be edited in place. Off by default — the rendered glyph is the
    /// identity and focusing a heading/bullet stays clean.
    public let revealsSimpleBlockMarkupOnFocus: Bool
    /// When true, `http`/`https` image references are fetched and rendered
    /// inline. When false the renderer leaves them as source text and never
    /// contacts the network. On by default; gated so the privacy-conscious can
    /// opt out. Mutating this reconstructs the renderer (the struct is
    /// `Equatable`, so the render snapshot invalidates and a fresh pass runs).
    public let loadsRemoteImages: Bool

    /// Extra rasterization scale applied to bitmap-backed blocks (table grids) on
    /// top of the display scale. 1.0 at the natural canvas magnification; the
    /// editor raises it toward the live pinch magnification so a zoomed-in block
    /// re-rasterizes crisp instead of the display transform stretching a
    /// display-scale bitmap. Clamped to `1...3`. A change re-keys the image caches
    /// (they fold scale into their key) and, being `Equatable`, invalidates the
    /// render snapshot for a fresh pass.
    public let imageRasterScaleMultiplier: CGFloat

    /// Whether the text system starts lines without a direction of their own at the right edge,
    /// as it does when the app runs in Arabic or Hebrew.
    public let isRightToLeftInterface: Bool

    public init(
        bodyFontSize: Double,
        lineHeightMultiple: Double,
        codeBlockTheme: CodeBlockTheme = .auto,
        showsCodeBlockLineNumbers: Bool = false,
        wrapsCodeBlockLines: Bool = true,
        codeBlockTabWidth: Int = 4,
        bodyFontName: String? = nil,
        codeFontName: String? = nil,
        palette: ThemePalette = ThemePalette(theme: .system),
        revealsSimpleBlockMarkupOnFocus: Bool = false,
        loadsRemoteImages: Bool = true,
        imageRasterScaleMultiplier: CGFloat = 1.0,
        isRightToLeftInterface: Bool = NSParagraphStyle.defaultWritingDirection(forLanguage: nil) == .rightToLeft
    ) {
        self.bodyFontSize = Self.clampedBodyFontSize(bodyFontSize)
        self.lineHeightMultiple = min(
            max(lineHeightMultiple, Self.lineHeightRange.lowerBound),
            Self.lineHeightRange.upperBound
        )
        self.codeBlockTheme = codeBlockTheme
        self.showsCodeBlockLineNumbers = showsCodeBlockLineNumbers
        self.wrapsCodeBlockLines = wrapsCodeBlockLines
        self.codeBlockTabWidth = min(
            max(codeBlockTabWidth, Self.codeBlockTabWidthRange.lowerBound),
            Self.codeBlockTabWidthRange.upperBound
        )
        self.bodyFontName = bodyFontName.flatMap { $0.isEmpty ? nil : $0 }
        self.codeFontName = codeFontName.flatMap { $0.isEmpty ? nil : $0 }
        self.palette = palette
        self.revealsSimpleBlockMarkupOnFocus = revealsSimpleBlockMarkupOnFocus
        self.loadsRemoteImages = loadsRemoteImages
        self.imageRasterScaleMultiplier = min(max(imageRasterScaleMultiplier, 1), 3)
        self.isRightToLeftInterface = isRightToLeftInterface
    }

    private static func clampedBodyFontSize(_ size: Double) -> Double {
        min(max(size, scaledFontSizeRange.lowerBound), scaledFontSizeRange.upperBound)
    }

    public func withBodyFontSize(_ size: Double) -> Self {
        var result = self
        result.bodyFontSize = Self.clampedBodyFontSize(size)
        return result
    }

    /// A copy with a different `imageRasterScaleMultiplier`, for the editor to
    /// raise/lower image rasterization scale as the canvas pinch magnification
    /// changes without restating every other field.
    public func withImageRasterScaleMultiplier(_ multiplier: CGFloat) -> EditorRenderSettings {
        EditorRenderSettings(
            bodyFontSize: bodyFontSize,
            lineHeightMultiple: lineHeightMultiple,
            codeBlockTheme: codeBlockTheme,
            showsCodeBlockLineNumbers: showsCodeBlockLineNumbers,
            wrapsCodeBlockLines: wrapsCodeBlockLines,
            codeBlockTabWidth: codeBlockTabWidth,
            bodyFontName: bodyFontName,
            codeFontName: codeFontName,
            palette: palette,
            revealsSimpleBlockMarkupOnFocus: revealsSimpleBlockMarkupOnFocus,
            loadsRemoteImages: loadsRemoteImages,
            imageRasterScaleMultiplier: multiplier,
            isRightToLeftInterface: isRightToLeftInterface
        )
    }
}

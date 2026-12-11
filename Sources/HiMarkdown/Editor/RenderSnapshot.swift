import AppKit

struct RenderSnapshot: Equatable {
    let text: String
    let width: CGFloat
    let activeRanges: [NSRange]
    let tableFocusRange: NSRange?
    let imageBaseURL: URL?
    let renderSettings: EditorRenderSettings
    let syntaxOptions: MarkdownSyntaxOptions
    let sourceCodeMode: Bool
    let focusMode: Bool
    let activeLineHighlight: Bool

    var focusRanges: [NSRange] {
        tableFocusRange.map { [$0] } ?? activeRanges
    }

    /// Carries the previous render's positions through an edit to the current source.
    func remappingRanges(_ transform: (NSRange) -> NSRange) -> RenderSnapshot {
        RenderSnapshot(
            text: text, width: width, activeRanges: activeRanges.map(transform),
            tableFocusRange: tableFocusRange.map(transform), imageBaseURL: imageBaseURL,
            renderSettings: renderSettings, syntaxOptions: syntaxOptions, sourceCodeMode: sourceCodeMode,
            focusMode: focusMode, activeLineHighlight: activeLineHighlight
        )
    }

    init(
        text: String,
        width: CGFloat,
        activeRanges: [NSRange],
        tableFocusRange: NSRange? = nil,
        imageBaseURL: URL?,
        renderSettings: EditorRenderSettings,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        sourceCodeMode: Bool,
        focusMode: Bool,
        activeLineHighlight: Bool
    ) {
        self.text = text
        self.width = width
        self.activeRanges = activeRanges
        self.tableFocusRange = tableFocusRange
        self.imageBaseURL = imageBaseURL
        self.renderSettings = renderSettings
        self.syntaxOptions = syntaxOptions
        self.sourceCodeMode = sourceCodeMode
        self.focusMode = focusMode
        self.activeLineHighlight = activeLineHighlight
    }

    static func == (lhs: RenderSnapshot, rhs: RenderSnapshot) -> Bool {
        lhs.width == rhs.width
            && lhs.activeRanges == rhs.activeRanges
            && lhs.tableFocusRange == rhs.tableFocusRange
            && lhs.imageBaseURL == rhs.imageBaseURL
            && lhs.renderSettings == rhs.renderSettings
            && lhs.syntaxOptions == rhs.syntaxOptions
            && lhs.sourceCodeMode == rhs.sourceCodeMode
            && lhs.focusMode == rhs.focusMode
            && lhs.activeLineHighlight == rhs.activeLineHighlight
            && lhs.text.isLiterallyEqual(to: rhs.text)
    }
}

struct EditorBehaviorOptions: Equatable {
    var sourceCodeMode: Bool
    var typewriterMode: Bool
    var focusMode: Bool
    var activeLineHighlight: Bool

    static let `default` = EditorBehaviorOptions(
        sourceCodeMode: EditorPreferences.defaultSourceCodeMode,
        typewriterMode: EditorPreferences.defaultTypewriterMode,
        focusMode: EditorPreferences.defaultFocusMode,
        activeLineHighlight: EditorPreferences.defaultActiveLineHighlight
    )
}

struct EditorLayoutOptions: Equatable {
    var preferredLineWidth: Double
    var centersTextColumn: Bool
    var usesFullWidth: Bool

    static let `default` = EditorLayoutOptions(
        preferredLineWidth: EditorPreferences.defaultEditorWidth,
        centersTextColumn: EditorPreferences.defaultCenterEditor,
        usesFullWidth: EditorPreferences.defaultFullWidthEditor
    )
}

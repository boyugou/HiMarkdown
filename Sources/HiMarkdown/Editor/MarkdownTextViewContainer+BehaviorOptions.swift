extension MarkdownTextViewContainer {
    func applyBehaviorOptions(_ options: EditorBehaviorOptions) {
        sourceCodeMode = options.sourceCodeMode
        typewriterMode = options.typewriterMode
        focusMode = options.focusMode
        activeLineHighlightEnabled = options.activeLineHighlight
    }
}

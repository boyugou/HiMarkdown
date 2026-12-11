/// One block renderer's note definitions. Nested blocks can also resolve
/// citations in their enclosing scopes. Inline renderers share a scope.
final class MarkdownHTMLFootnoteScope {
    final class Note {
        let number: Int
        var references: [String] = []

        init(number: Int) {
            self.number = number
        }

        // Heading slugs discard colons, so generated footnote anchors cannot
        // take a heading's existing fragment, even in recursively parsed blocks.
        var anchor: String { "fn:\(number)" }
    }

    private let parent: MarkdownHTMLFootnoteScope?
    private var lastNoteNumber = 0
    private var notes: [String: Note] = [:]
    private(set) var citedLabels: [String] = []

    init(parent: MarkdownHTMLFootnoteScope? = nil) {
        self.parent = parent
    }

    func define(_ label: String) {
        guard notes[label] == nil else { return }
        notes[label] = Note(number: nextNoteNumber())
    }

    func contains(_ label: String) -> Bool {
        notes[label] != nil || parent?.contains(label) == true
    }

    func noteDefinedHere(_ label: String) -> Note? { notes[label] }

    func cite(_ label: String) -> (note: String, reference: String)? {
        guard let note = notes[label] else { return parent?.cite(label) }
        let occurrence = note.references.count + 1
        if occurrence == 1 { citedLabels.append(label) }
        let reference = "fnref:\(note.number):\(occurrence)"
        note.references.append(reference)
        return (note.anchor, reference)
    }

    private func nextNoteNumber() -> Int {
        if let parent { return parent.nextNoteNumber() }
        lastNoteNumber += 1
        return lastNoteNumber
    }
}

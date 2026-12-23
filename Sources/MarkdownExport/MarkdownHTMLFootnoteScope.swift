import Foundation
import MarkdownCore

/// One block renderer's note definitions. Nested blocks can also resolve
/// citations in their enclosing scopes. Inline renderers share a scope.
final class MarkdownHTMLFootnoteScope {
    final class Note {
        let number: Int
        /// What the page shows for the note. Its anchor can have another number.
        fileprivate(set) var shown: Int?
        fileprivate(set) var references: [String] = []

        init(number: Int) {
            self.number = number
        }

        // Heading slugs discard colons, so generated footnote anchors cannot
        // take a heading's existing fragment, even in recursively parsed blocks.
        var anchor: String { "fn:\(number)" }
    }

    private let parent: MarkdownHTMLFootnoteScope?
    private let reservedNoteNumbers: Set<Int>
    private var lastNoteNumber = 0
    private var notes: [String: Note] = [:]
    /// The numbers of the notes that are defined here.
    var numbers = MarkdownFootnoteNumbers()
    private(set) var citedLabels: [String] = []

    init(source: String = "", parent: MarkdownHTMLFootnoteScope? = nil) {
        self.parent = parent
        reservedNoteNumbers = Self.reservedNumbers(in: source)
    }

    /// Raw HTML can set its own IDs. Reserve any matching number in the full
    /// source so forward, nested, and entity-encoded anchors stay distinct.
    private static func reservedNumbers(in source: String) -> Set<Int> {
        guard source.contains("<"), source.contains("fn") || source.contains("&"),
              let regex = MarkdownRegexCache.regex(#"fn(?:ref)?:([0-9]+)"#) else { return [] }
        let decoded = decodeHTMLASCIIReferences(XMLTextSanitizer.removingXMLIllegalControls(source))
        let nsDecoded = decoded as NSString
        return Set(regex.matches(in: decoded, range: NSRange(location: 0, length: nsDecoded.length)).compactMap {
            Int(nsDecoded.substring(with: $0.range(at: 1)))
        })
    }

    func define(_ label: String) {
        guard notes[label] == nil else { return }
        notes[label] = Note(number: nextNoteNumber())
    }

    func noteDefinedHere(_ label: String) -> Note? { notes[label] }

    func cite(_ label: String) -> (note: String, reference: String, shown: Int)? {
        guard let note = notes[label] else { return parent?.cite(label) }
        let shown = show(label, note)
        let reference = "fnref:\(note.number):\(note.references.count + 1)"
        note.references.append(reference)
        return (note.anchor, reference, shown)
    }

    /// The number of a note where no link can be: in a link and in the table of contents.
    func mention(_ label: String) -> Int? {
        guard let note = notes[label] else { return parent?.mention(label) }
        return show(label, note)
    }

    private func show(_ label: String, _ note: Note) -> Int {
        if let shown = note.shown { return shown }
        citedLabels.append(label)
        let shown = numbers.assign(label)
        note.shown = shown
        return shown
    }

    private func nextNoteNumber() -> Int {
        if let parent { return parent.nextNoteNumber() }
        repeat { lastNoteNumber += 1 } while reservedNoteNumbers.contains(lastNoteNumber)
        return lastNoteNumber
    }
}

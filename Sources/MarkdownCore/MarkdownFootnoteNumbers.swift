import Foundation

/// The number of each footnote of a document. The editors show it for the reference and the note,
/// and every export uses the same one.
///
/// Notes count in the order in which the text first refers to them. A note that only other notes
/// refer to comes after those of the text. A label without a definition has no number, and neither
/// has a definition that nothing refers to: the page shows both as they are written.
public struct MarkdownFootnoteNumbers: Sendable {
    private var numbers: [String: Int] = [:]
    /// Where the first definition of each label begins.
    private var definitions: [String: Int] = [:]

    public init() {}

    public init(_ document: ParsedMarkdown) {
        self.init(blocks: document.blocks, spans: document.spans, source: document.source as NSString)
    }

    public init(blocks: [MarkdownBlock], spans: [MarkdownSpan], source: NSString) {
        var notes: [(label: String, range: NSRange)] = []
        for block in blocks {
            guard let label = block.footnoteLabel(in: source) else { continue }
            notes.append((label, block.sourceRange))
        }
        guard !notes.isEmpty else { return }
        notes.sort { $0.range.location < $1.range.location }
        for index in notes.indices {
            if definitions[notes[index].label] == nil {
                definitions[notes[index].label] = notes[index].range.location
            } else {
                // Nobody sees a second note of the same name, nor what it refers to.
                notes[index].label = ""
            }
        }

        var references: [(label: String, location: Int)] = []
        for span in spans {
            guard case .footnoteReference(let label) = span.kind, definitions[label] != nil else { continue }
            references.append((label, span.sourceRange.location))
        }
        references.sort { $0.location < $1.location }

        var order: [String] = []
        var referencesInNotes: [String: [String]] = [:]
        var next = 0
        for reference in references {
            while next < notes.count, NSMaxRange(notes[next].range) <= reference.location { next += 1 }
            if next < notes.count, notes[next].range.location <= reference.location {
                referencesInNotes[notes[next].label, default: []].append(reference.label)
            } else {
                number(reference.label, &order)
            }
        }
        // A note can refer to another one, which can refer to a third.
        var noted = 0
        while noted < order.count {
            for label in referencesInNotes[order[noted]] ?? [] { number(label, &order) }
            noted += 1
        }
    }

    private mutating func number(_ label: String, _ order: inout [String]) {
        guard numbers[label] == nil else { return }
        order.append(label)
        numbers[label] = order.count
    }

    public subscript(label: String) -> Int? { numbers[label] }

    /// The number of the note that `block` defines.
    public func number(of block: MarkdownBlock, in source: NSString) -> Int? {
        guard let label = block.footnoteLabel(in: source),
              definitions[label] == block.sourceRange.location else { return nil }
        return numbers[label]
    }

    /// The number of a note that an export meets first in a place that has no spans of its own, such
    /// as the second paragraph of another note.
    public mutating func assign(_ label: String) -> Int {
        let number = numbers[label] ?? numbers.count + 1
        numbers[label] = number
        return number
    }

    public var isEmpty: Bool { numbers.isEmpty }
}

/// Two are the same if they show the same, wherever the notes are.
extension MarkdownFootnoteNumbers: Hashable {
    public static func == (one: Self, other: Self) -> Bool { one.numbers == other.numbers }
    public func hash(into hasher: inout Hasher) { hasher.combine(numbers) }
}

public extension [MarkdownBlock] {
    /// The lines below the footnote definition at `index` that go on with its note, without their
    /// indent, and the index of the block after them. An empty line between two of them is empty.
    func footnoteContinuation(after index: Int, in source: NSString) -> (lines: [String], end: Int) {
        var lines: [String] = []
        var end = index + 1
        while end < count {
            if self[end].kind == .blank {
                lines.append("")
            } else {
                let line = source.substring(with: self[end].sourceRange)
                guard let body = MarkdownParser.footnoteContinuationBody(in: line) else { break }
                lines.append(String(body))
            }
            end += 1
        }
        while lines.last == "" { lines.removeLast() }
        return (lines, end)
    }
}

public extension MarkdownBlock {
    /// The label of a footnote definition: `note` for `[^note]: Text`.
    func footnoteLabel(in source: NSString) -> String? {
        guard case .footnoteDefinition = kind, let marker = markupRange,
              marker.location != NSNotFound, NSMaxRange(marker) <= source.length else { return nil }
        let text = source.substring(with: marker).drop { $0 == " " || $0 == "\t" }
        guard text.hasPrefix("[^"), let end = text.firstIndex(of: "]") else { return nil }
        let label = text[text.index(text.startIndex, offsetBy: 2)..<end]
        return label.isEmpty ? nil : String(label)
    }
}

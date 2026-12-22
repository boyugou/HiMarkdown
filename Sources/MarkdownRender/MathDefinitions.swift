import Foundation
import MarkdownCore

/// The commands that the formulas of a document define, such as with
/// `\newcommand`, for its other formulas.
///
/// A formula uses the definitions before it, as in LaTeX. A command that is
/// only defined later works as well, like the definition of a reference link.
public struct MathDefinitions: Sendable {
    private struct Definition: Sendable {
        let location: Int
        /// The formula that holds the definition, which may hold several.
        let latex: String
        let names: Set<String>
    }

    static let none = MathDefinitions(definitions: [])

    private let definitions: [Definition]

    public init(in document: ParsedMarkdown) {
        guard Self.mayDefine(document.source) else {
            definitions = []
            return
        }
        let source = document.source as NSString
        definitions = document.formulaRanges.compactMap { formula in
            let latex = source.substring(with: formula.range)
            let names = Self.namesDefined(in: latex)
            return names.isEmpty ? nil : Definition(location: formula.range.location, latex: latex, names: names)
        }
        .sorted { $0.location < $1.location }
    }

    private init(definitions: [Definition]) {
        self.definitions = definitions
    }

    /// Whether both define the same commands, wherever in the document.
    public func matches(_ other: MathDefinitions) -> Bool {
        definitions.count == other.definitions.count
            && zip(definitions, other.definitions).allSatisfy { $0.latex == $1.latex }
    }

    /// The formulas whose definitions apply to `latex` at `location`, in the
    /// order to read them. Empty for a formula that uses none of the commands,
    /// so that it is drawn once for all documents.
    public func formulas(for latex: String, at location: Int) -> [String] {
        guard !definitions.isEmpty else { return [] }
        let used = Self.names(in: latex)
        let own = Self.namesDefined(in: latex)
        let earlier = definitions.prefix { $0.location < location }
        let later = definitions.dropFirst(earlier.count).filter { $0.location > location }
        let undefined = earlier.reduce(used.subtracting(own)) { $0.subtracting($1.names) }
        if later.contains(where: { !$0.names.isDisjoint(with: undefined) }) {
            // Last, so that the earlier definition of a command wins.
            return (later + earlier).map(\.latex)
        }
        // A definition reads those before it, so a list of them is read once.
        let applies = !own.isEmpty || earlier.contains { !$0.names.isDisjoint(with: used) }
        return applies ? earlier.map(\.latex) : []
    }

    /// The same definitions for text that is laid out apart from the document,
    /// such as the cells of a table at `location`.
    func seen(from location: Int) -> MathDefinitions {
        let earlier = definitions.prefix { $0.location < location }
        return MathDefinitions(definitions: (definitions.dropFirst(earlier.count) + earlier).map {
            Definition(location: -1, latex: $0.latex, names: $0.names)
        })
    }

    // MARK: - Reading LaTeX

    private static let definingCommands: Set<String> = [
        "\\def", "\\let", "\\newcommand", "\\renewcommand", "\\providecommand",
        "\\newenvironment", "\\renewenvironment", "\\newtagform", "\\renewtagform", "\\definecolor",
        "\\DeclareMathOperator", "\\DeclarePairedDelimiter", "\\DeclarePairedDelimiters",
        "\\DeclarePairedDelimiterX", "\\DeclarePairedDelimiterXPP"
    ]

    /// Whether `text` may hold a definition. It runs over the whole document
    /// with every keystroke, so it only looks at the letters after a backslash.
    static func mayDefine(_ text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            guard let start = bytes.baseAddress else { return false }
            let end = start + bytes.count
            var next = start
            while let slash = memchr(next, 0x5C, end - next) {
                next = UnsafePointer(slash.assumingMemoryBound(to: UInt8.self)) + 1
                let rest = UnsafeBufferPointer(start: next, count: end - next)
                if definingStarts.contains(where: { rest.starts(with: $0) }) { return true }
            }
            return false
        }
    }

    private static let definingStarts = ["def", "let", "new", "renew", "provide", "Declare"].map { Array($0.utf8) }

    static func namesDefined(in latex: String) -> Set<String> {
        guard mayDefine(latex) else { return [] }
        var names: Set<String> = []
        let scalars = Array(latex.unicodeScalars)
        var index = 0
        while index < scalars.count {
            guard let command = readCommand(scalars, &index) else {
                index += 1
                continue
            }
            guard definingCommands.contains(command) else { continue }
            while index < scalars.count, scalars[index] == "*" || scalars[index] == "{"
                || scalars[index].properties.isWhitespace { index += 1 }
            if let name = readCommand(scalars, &index) {
                names.insert(name)
            } else {
                // An environment or a color, or a command without its backslash.
                let name = String(String.UnicodeScalarView(scalars[index...].prefix { $0 != "}" }))
                names.formUnion(["{\(name)}", "\\\(name)"])
            }
        }
        return names
    }

    /// The commands in `latex`, and the words that stand alone in braces, which
    /// may name an environment or a color.
    private static func names(in latex: String) -> Set<String> {
        var names: Set<String> = []
        let scalars = Array(latex.unicodeScalars)
        var index = 0
        while index < scalars.count {
            if let command = readCommand(scalars, &index) {
                names.insert(command)
                continue
            }
            if scalars[index] == "{" {
                let word = scalars[(index + 1)...].prefix { $0 != "}" && $0 != "{" && $0 != "\\" }
                if word.endIndex < scalars.count, scalars[word.endIndex] == "}" {
                    names.insert("{\(String(String.UnicodeScalarView(word)))}")
                }
            }
            index += 1
        }
        return names
    }

    /// Reads a backslash with the letters, or the one other character, after it.
    private static func readCommand(_ scalars: [Unicode.Scalar], _ index: inout Int) -> String? {
        guard index + 1 < scalars.count, scalars[index] == "\\" else { return nil }
        let letters = scalars[(index + 1)...].prefix { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }
        let end = max(letters.endIndex, index + 2)
        defer { index = end }
        return String(String.UnicodeScalarView(scalars[index..<end]))
    }
}

extension ParsedMarkdown {
    /// The LaTeX of every formula in the text, in no particular order.
    var formulaRanges: [(range: NSRange, display: Bool)] {
        let length = source.utf16.count
        var ranges: [(range: NSRange, display: Bool)] = []
        func add(_ range: NSRange, display: Bool) {
            guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= length else { return }
            ranges.append((range, display))
        }
        for block in blocks {
            switch block.kind {
            case .mathBlock: add(block.contentRange, display: true)
            case let .fencedCodeBlock(language) where language?.lowercased() == "math":
                add(block.contentRange, display: true)
            default: break
            }
        }
        for span in spans where span.kind == .inlineMath { add(span.contentRange, display: false) }
        return ranges
    }
}

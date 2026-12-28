import Foundation

/// Random documents, caret moves and edits, for tests that compare an edited document with the
/// same document opened again. One seed always gives the same chain.
struct RandomEditChain {
    enum Style: CaseIterable {
        /// Lines of the constructs that reveal or conceal as a whole, in any order. Many of
        /// them stay open, so most edits need a parse of the whole document.
        case fragments
        /// Complete blocks with empty lines between them, and mostly words typed, as people
        /// write. Most edits are parsed and styled in place.
        case prose
        /// Hundreds of lines of a few constructs without an empty line, such as a long list. An
        /// edit is parsed inside the run, between lines that belong to the same block or paragraph.
        case longRun
    }

    enum Step: CustomStringConvertible {
        case select(NSRange)
        case replace(NSRange, with: String, of: String)

        var description: String {
            switch self {
            case let .select(range): "select \(range.location),\(range.length)"
            case let .replace(range, text, old):
                "replace \(old.debugDescription) at \(range.location) with \(text.debugDescription)"
            }
        }
    }

    private static let fragments = [
        "# Heading", "===", "---", "Plain paragraph with enough words to give the line some length.",
        "A second line of ordinary prose, long enough that edits land in the middle of it.",
        "**bold", "bold** after", "text with *emphasis* and `code` and a [link](https://x.example)",
        "![image](a.png)", "[![badge](i.png)](https://x.example)", "inline $x^2$ math here",
        "- item", "- [ ] task", "1. one", "> quote line", "> [!NOTE]", "> alert body line",
        "> | a | b |", "> | --- | --- |", "> | 1 | 2 |",
        "| A | B |", "|---|---|", "| 1 | 2 |",
        "```swift", "let value = 1", "```", "$$", "x = 1", "$$",
        "<!-- comment -->", "    indented line", "Term", ": definition", "[^1]: note", "text[^1] here", "",
        // Text outside ASCII: CJK, surrogate pairs, a ZWJ sequence, and a combining mark all
        // change the UTF-16 length of what a delimiter or offset is measured against.
        "\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\u{3002}\u{8FD9}\u{662F}\u{4E00}\u{4E2A}\u{6BB5}\u{843D}",
        "**\u{52A0}\u{7C97}**\u{6587}\u{672C}\u{548C}`\u{4EE3}\u{7801}`",
        "emoji \u{1F600} in a line \u{1F44D}", "family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} here",
        "cafe\u{301} au lait", "\u{524D}*\u{5F3A}\u{8C03}*\u{540E}",
        "> \u{5F15}\u{7528}\u{884C}", "- \u{5217}\u{8868}\u{9879}", "| \u{4F60} | \u{597D} |",
        // Right-to-left text, and lines without a letter, whose direction comes from their neighbours.
        "\u{645}\u{631}\u{62D}\u{628}\u{627} **\u{633}\u{644}\u{627}\u{645}**",
        "\u{5E9}\u{5DC}\u{5D5}\u{5DD} and `code`",
        "12 + 34",
        "> \u{633}\u{644}\u{627}\u{645}", "- \u{5E9}\u{5DC}\u{5D5}\u{5DD}",
        // Code in a list item, which ends with the item, and text behind a comment.
        "- ```swift", "- # Title", "1. ## *T* ##", "1. ~~~", "  ```", "   ```", "    ```", "  text in the item",
        "    text in the item",
        "<!-- comment --> and text", "[ref]:", "https://y.example", "  \"title\"", "    - nested"
    ]
    private static let blocks = [
        "# Heading with *emphasis*", "## Second heading", "Setext heading\n===",
        "Plain paragraph with enough words to give the line some length.\nIts second line has **bold** text.",
        "Text with *emphasis*, `code`, ~~old~~ words and a [link](https://x.example).",
        "**Bold *with emphasis* inside** and *emphasis **with bold** inside*.",
        "A line with $x^2$ and ==marked== words.  \nAfter a hard break.",
        "![image](a.png)", "[![badge](i.png)](https://x.example)",
        "- item\n- **bold** item\n  - nested item", "- [ ] task\n- [x] finished `task`", "1. one\n2. two\n3. three",
        "> quote line\n> second *quoted* line", "> [!NOTE]\n> alert body with `code`\n> and a second line",
        "> | a | b |\n> | --- | --- |\n> | 1 | **2** |", "| A | B |\n|---|---|\n| 1 | *2* |\n| 3 | `4` |",
        "```swift\nlet value = 1\n\nprint(value)\n```", "$$\nx = 1\n$$", "<!-- comment -->", "---",
        "    indented code", "Term\n: definition", "[^1]: A note.", "Text with a note[^1] in it.",
        "[ref]: https://x.example",
        "A [reference][ref] and <kbd>K</kbd> and https://x.example/a_b.", "[TOC]",
        "**A <u>line</u> and https://x.example/~a~ and \\* and ![image](a.png)** end",
        "[a :smile: ==b== $x$](https://x.example/==c==) *x <kbd>a<sub>2</sub></kbd> y* ~~5~6 <me@example.com>~~",
        "\u{4F60}\u{597D}\u{FF0C}**\u{4E16}\u{754C}**\u{3002}`\u{4EE3}\u{7801}`",
        "emoji \u{1F600} in a line \u{1F44D}", "cafe\u{301} au lait",
        "\u{524D}*\u{5F3A}\u{8C03} \u{1F600} and*\u{540E}\n**\u{524D} *\u{5F3A}* \u{540E}**",
        // An emoji where a drawn block, a list marker or a delimiter puts its first style.
        "$$\n\u{1F600} + 1\n$$", "$\u{1F600}$ and $$\u{1F600}$$", "\u{1F600} | b\n---|---\n1 | \u{1F44D}",
        "> \u{1F600} | b\n> ---|---\n> 1 | \u{1F44D}", "```mermaid\n\u{1F600}\n```",
        "- \u{1F600} item\n- [ ] \u{1F600} task",
        "# \u{1F600}", "**\u{1F600}** *\u{1F600}* `\u{1F600}` ==\u{1F600}== [\u{1F600}](\u{1F600}) \u{1F600}",
        "12 + 34\n\u{645}\u{631}\u{62D}\u{628}\u{627} **\u{633}\u{644}\u{627}\u{645}**\nand English",
        "> \u{633}\u{644}\u{627}\u{645}\n> second line\n> ```\n> code\n> ```",
        "> ~~~\n> **a** `b` $c$ # d\n> ~~~\n> *e*", "> [!TIP]\n> ```\n> - **f**\n> ```\n> $g$",
        "> [!NOTE]\n> \u{5E9}\u{5DC}\u{5D5}\u{5DD}", "- \u{5E9}\u{5DC}\u{5D5}\u{5DD}\n  second line\n- item",
        "- ```swift\n  let a = 1\n\n  - b\n  ```\n- item", "1. ~~~\n   code\n2. two",
        "- a\n\n  ```\n  code\n  ```\n  text",
        "- item\n\n      code\n\n  - ```\n    code\n    ```", "<!-- comment --> and **text**\nbelow it",
        "[ref]:\n  https://y.example\n  \"title\""
    ]
    private static let typed = ["x", " ", "*", "`", "$", "_", "|", "-", "#", ">", "\n", "[", "]", "(", ")", "!", "=",
                                "\u{4F60}", "\u{1F600}", "\u{301}", "\u{645}"]

    private static let words = [
        "x",
        "a",
        " ",
        " ",
        ".",
        "word",
        "two words",
        "\u{4F60}",
        "\u{1F600}",
        "\u{633}\u{644}\u{627}\u{645}"
    ]

    private static let lineStarts = [
        "# ",
        "- ",
        "> ",
        "1. ",
        "- [ ] ",
        "    ",
        "  ",
        "\n",
        "| ",
        ": ",
        "```",
        "$$",
        "> ~~~\n",
        "> ```\n",
        "- ```\n",
        "  ```\n",
        "<!-- a --> "
    ]
    /// Pasted text of several lines.
    private static let pasted = [
        "one\ntwo\n\nthree", "```\ncode\n```\n", "- a\n- b\n- c\n", "\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n",
        "> q\n> r\n\n", "\n\n# Title\n\n", "[^1]: other\n\n", "**a\nb\nc** d",
        "- ```\n  code\n  ```\n"
    ]

    private let style: Style
    private var state: UInt64

    init(seed: UInt64, style: Style) {
        state = seed
        self.style = style
    }

    /// The chains that a test runs. The environment can choose others:
    /// HIMARKDOWN_RENDER_CHAIN_COUNT, HIMARKDOWN_RENDER_CHAIN_FIRST (so that several processes
    /// can share the work), HIMARKDOWN_RENDER_CHAIN_STEPS, and HIMARKDOWN_RENDER_CHAIN_SEED for
    /// one chain that failed.
    static func requested(count: Int, steps: Int) -> (seeds: [UInt64], steps: Int) {
        let environment = ProcessInfo.processInfo.environment
        func number(_ name: String) -> Int? { environment["HIMARKDOWN_RENDER_CHAIN_\(name)"].flatMap(Int.init) }
        let steps = number("STEPS") ?? steps
        if let seed = environment["HIMARKDOWN_RENDER_CHAIN_SEED"].flatMap(UInt64.init) { return ([seed], steps) }
        let first = number("FIRST") ?? 0
        return ((first..<(first + (number("COUNT") ?? count))).map {
            0xA11CE &+ UInt64($0) &* 0x9E37_79B9_7F4A_7C15
        }, steps)
    }

    private mutating func pick(_ count: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 11) % UInt64(max(1, count)))
    }

    mutating func document() -> String {
        if style == .prose {
            return (0..<(
                20 + pick(20)
            )).map { _ in Self.blocks[pick(Self.blocks.count)] }.joined(separator: "\n\n") + "\n"
        }
        var lines: [String] = []
        if style == .longRun {
            let palette = (0..<(1 + pick(4)))
                .map { _ in Self.fragments.filter { !$0.isEmpty }[pick(Self.fragments.count - 1)] }
            return (0..<160).map { _ in palette[pick(palette.count)] }.joined(separator: "\n") + "\n\nThe end.\n"
        }
        for _ in 0..<(24 + pick(20)) { lines.append(Self.fragments[pick(Self.fragments.count)]) }
        return lines.joined(separator: "\n") + "\n"
    }

    private mutating func typedText() -> String {
        let choices = style != .fragments && pick(5) > 0 ? Self.words : Self.typed
        return choices[pick(choices.count)]
    }

    /// The next step for the current text, or nil when the text is too short for it.
    /// HIMARKDOWN_RENDER_CHAIN_TRACE=1 prints each one.
    mutating func step(in text: NSString) -> Step? {
        let step = nextStep(in: text)
        if ProcessInfo.processInfo.environment["HIMARKDOWN_RENDER_CHAIN_TRACE"] == "1" {
            print(style, step?.description ?? "no step")
        }
        return step
    }

    /// An edit that turns one line into another kind of block, or joins, splits or removes lines.
    private mutating func lineEdit(in text: NSString) -> (range: NSRange, replacement: String) {
        let line = text.lineRange(for: NSRange(location: pick(text.length), length: 0))
        let start = NSRange(location: line.location, length: 0)
        switch pick(8) {
        case 0...3:
            return (start, Self.lineStarts[pick(Self.lineStarts.count)])
        case 4, 5:
            // Up to and including the first space: "- ", "# ", "> ", or a word.
            let space = text.range(of: " ", options: [], range: line)
            let end = space.location == NSNotFound ? min(line.location + 1, NSMaxRange(line)) : NSMaxRange(space)
            let prefix = NSRange(location: line.location, length: end - line.location)
            return (text.rangeOfComposedCharacterSequences(for: prefix), "")
        case 6:
            return line.location == 0 ? (start, "\n") : (NSRange(location: line.location - 1, length: 1), "")
        default:
            return (line, "")
        }
    }

    /// Whether the next step follows before the editor has styled this one, as in fast typing or
    /// when several changes are undone.
    mutating func continuesAtOnce() -> Bool {
        style == .prose && pick(3) == 0
    }

    private mutating func nextStep(in text: NSString) -> Step? {
        func boundary(_ location: Int) -> Int {
            location >= text.length ? text.length : text.rangeOfComposedCharacterSequence(at: location).location
        }
        func replace(_ range: NSRange, with replacement: String) -> Step {
            .replace(range, with: replacement, of: text.substring(with: range))
        }
        if style == .prose, text.length > 0, pick(3) == 0 {
            let (range, replacement) = lineEdit(in: text)
            return replace(range, with: replacement)
        }
        if pick(12) == 0 {
            return replace(
                NSRange(location: boundary(pick(text.length + 1)), length: 0),
                with: Self.pasted[pick(Self.pasted.count)]
            )
        }
        switch pick(12) {
        case 0...3:
            let location = boundary(pick(text.length + 1))
            let length = pick(4) == 0
                ? boundary(location + pick(min(40, text.length - location) + 1)) - location
                : 0
            return .select(NSRange(location: location, length: length))
        case 4...7:
            let location = boundary(pick(text.length + 1))
            var inserted = typedText()
            // The system extends the font of a combining mark to the line ending before it,
            // so give a mark at the start of a line a letter to combine with.
            if inserted == "\u{301}", location == 0 || text.character(at: location - 1) == 0x0A {
                inserted = "e\u{301}"
            }
            return replace(NSRange(location: location, length: 0), with: inserted)
        case 8, 9:
            // Typing over a selection: the replaced range is not empty.
            guard text.length > 1 else { return nil }
            let location = boundary(pick(text.length - 1))
            let end = boundary(min(text.length, location + 1 + pick(min(24, text.length - location))))
            let replacement = pick(3) == 0 ? "" : typedText()
            return replace(NSRange(location: location, length: max(1, end - location)), with: replacement)
        default:
            guard text.length > 0 else { return nil }
            return replace(text.rangeOfComposedCharacterSequence(at: pick(text.length)), with: "")
        }
    }
}

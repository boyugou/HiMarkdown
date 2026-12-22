import Synchronization
import XCTest
@testable import MarkdownCore

/// Random edits recorded as the editors record them, then parsed in place. After every parse the
/// document must equal the same text parsed from nothing, in every field of every block and span.
/// One seed always gives the same chain; a failure prints it. The environment can choose others:
///   HIMARKDOWN_TRACKED_CHAIN_COUNT=20000 swift test --filter MarkdownTrackedEditChainTests
///   HIMARKDOWN_TRACKED_CHAIN_SEED=<seed> replays one chain
final class MarkdownTrackedEditChainTests: XCTestCase {
    func testParsingInPlaceEqualsParsingTheWholeText() {
        let environment = ProcessInfo.processInfo.environment
        if let seed = environment["HIMARKDOWN_TRACKED_CHAIN_SEED"].flatMap(UInt64.init) {
            var chain = Chain(seed: seed)
            if let failure = chain.run() { XCTFail(failure) }
            return
        }
        let count = environment["HIMARKDOWN_TRACKED_CHAIN_COUNT"].flatMap(Int.init) ?? 60
        let first = environment["HIMARKDOWN_TRACKED_CHAIN_FIRST"].flatMap(Int.init) ?? 0
        let failures = Mutex<[String]>([])
        let totals = Mutex<ParseStatistics>(ParseStatistics())
        DispatchQueue.concurrentPerform(iterations: count) { index in
            guard failures.withLock({ $0.count < 3 }) else { return }
            var chain = Chain(seed: 0x7AC4 &+ UInt64(first + index) &* 0x9E37_79B9_7F4A_7C15)
            if let failure = chain.run() { failures.withLock { $0.append(failure) } }
            let statistics = chain.statistics
            totals.withLock {
                $0.incrementalParses += statistics.incrementalParses
                $0.fullParses += statistics.fullParses
            }
        }
        for failure in failures.withLock({ $0 }) { XCTFail(failure) }
        let parses = totals.withLock { $0 }
        XCTAssertGreaterThan(parses.incrementalParses, count * 5, "many edits are parsed in place")
    }
}

private struct Chain {
    /// Lines of every construct, complete and broken.
    private static let lines = [
        "# Head", "===", "---", "+++", "...", "title: t", "plain **b** `c` words", "opens **bold", "closes** bold",
        "see [ref][rd] and [rd]", "[rd]: https://x.example", "[rd]: https://y.example \"Title\"", "[a](b", "c) d",
        "- item", "- [ ] task", "- [x] done *it*", "1. one", "2) two", "-", "- ", "> quote", "> **b", "> b** c", ">",
        "> [!NOTE]", "> [!tip]", "> ```", "> code *x*", "> ~~~", ">> deep", "| A | B |", "|---|---|", "| :-- | --: |",
        "| 1 | `2` |", "a | b", "---|---", "```", "```swift", "~~~", "````", "code *not* emphasis", "$$", "$$ x $$",
        "x = $1", "pays $5 and $6", "$a", "b$ c", "term", ": definition", ": ", "[^1]: note", "text[^1] here",
        "    indented", "\tTabbed", "   three spaces", "<!-- c -->", "<!-- open", "close -->", "<div>", "</div>",
        "<u>under", "line</u> x", "~~old", "new~~ x", "`tick", "tock` x", "\\*literal\\*", "hard break  ",
        "back\\", "[TOC]", "![i](a.png)", "[![b](i.png)](u)", "https://x.example/a_b", ":smile: ==mark== ~sub~ ^sup^",
        "\u{4F60}\u{597D}\u{FF0C}**\u{4E16}\u{754C}**", "\u{1F600} *\u{1F44D}*", "cafe\u{301}", "a\u{2028}b *c*", "",
        "", "", " ", "\t"
    ]
    private static let blocks = [
        "# Head *it*", "Title\n===", "plain **b** words\nand `more\nof` it", "opens **bold\ncloses** it",
        "see [ref][rd] and [a\nb](c)", "[rd]: https://x.example\n[re]: https://y.example", "- item\n- **b**\n  - deep",
        "1. one\n2. two\n   more", "- [ ] task\n- [x] done", "> quote\n> *more\n> of* it",
        "> [!NOTE]\n> body\n> `code`",
        "> [!TIP]\n> ```\n> code\n> ```\n> after", "| A | B |\n|---|---|\n| 1 | *2* |\n| 3 | `4` |",
        "```swift\nlet a = 1\n\nlet b = `2`\n```", "~~~\n```\n~~~", "$$\nx = 1\n\n+ 2\n$$", "$$ x $$",
        "pays $5 and $x$",
        "Term\n: definition\n: another", "[^1]: note\n    more", "text[^1] here", "    indented\n    code",
        "<!-- c\n\nd -->", "<div>\n*raw*\n</div>", "<u>under\nline</u>", "~~old\nnew~~", "***", "---", "[TOC]",
        "[![b](i.png)](u) https://x.example/a_b", "**a <u>b\nc</u> https://x.example/~d~ \\* ![i](a.png)**",
        "[a ==b== $x$ ![i](a.png)](https://x.example/==c==)", "*x <kbd>a<sub>2</sub></kbd> <me@example.com>* ~~5~6~~",
        "\u{4F60}\u{597D}\u{FF0C}**\u{4E16}\u{754C}**\n*\u{1F600}*"
    ]
    private static let typed = [
        "x", "y", " ", " ", ".", "*", "**", "_", "`", "```", "~", "~~", "$", "$$", "|", "-", "---", "=", "#", "# ", ">",
        "> ", "+", "[", "]", "(", ")", "!", ":", ": ", "<", "<!--", "-->", "\\", "\n", "\n", "\n", "\r\n", "\n\n",
        "\n- ", "\n> ", "word", "\u{4F60}", "\u{1F600}", "\t", "    ", "one\ntwo\n\nthree", "```\ncode\n```\n",
        "\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n", "a\n- b\n- c\n", "[rd]: z\n", "> q\n> r\n\n"
    ]

    let seed: UInt64
    private var state: UInt64
    private(set) var statistics = ParseStatistics()

    init(seed: UInt64) {
        self.seed = seed
        state = seed
    }

    private mutating func pick(_ count: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 11) % UInt64(max(1, count)))
    }

    private mutating func document() -> String {
        if pick(2) == 0 {
            // Complete blocks with blank lines between them, as people write.
            return (0..<(6 + pick(20))).map { _ in Self.blocks[pick(Self.blocks.count)] }
                .joined(separator: "\n\n") + "\n"
        }
        // Long runs without a blank line take the rules that work inside a run.
        let isLongRun = pick(3) == 0
        let count = isLongRun ? 260 + pick(120) : 8 + pick(40)
        // Runs of one construct meet more often than in a plain shuffle.
        let palette = isLongRun ? (0..<(2 + pick(6))).map { _ in Self.lines[pick(Self.lines.count)] } : Self.lines
        let lines = (0..<count).map { _ in palette[pick(palette.count)] }
        return lines.joined(separator: pick(12) == 0 ? "\r\n" : "\n") + (pick(3) == 0 ? "" : "\n")
    }

    private mutating func edit(of text: NSString) -> (range: NSRange, replacement: String) {
        // Stay near one place for a while, as a person does.
        let location = min(text.length, pick(2) == 0 ? pick(text.length + 1) : center + pick(24))
        center = max(0, location - 8)
        switch pick(8) {
        case 0, 1:
            return (NSRange(location: location, length: min(1, text.length - location)), "")
        case 2:
            return (NSRange(location: location, length: min(pick(40), text.length - location)), "")
        case 3:
            let length = min(pick(12), text.length - location)
            return (NSRange(location: location, length: length), Self.typed[pick(Self.typed.count)])
        default:
            return (NSRange(location: location, length: 0), Self.typed[pick(Self.typed.count)])
        }
    }

    private var center = 0

    /// No text view edits one half of an emoji.
    private static func wholeCharacters(_ range: NSRange, in text: NSString) -> NSRange {
        func isSplit(_ location: Int) -> Bool {
            location > 0 && location < text.length && UTF16.isTrailSurrogate(text.character(at: location))
                && UTF16.isLeadSurrogate(text.character(at: location - 1))
        }
        let start = isSplit(range.location) ? range.location - 1 : range.location
        let end = isSplit(NSMaxRange(range)) ? NSMaxRange(range) + 1 : NSMaxRange(range)
        return NSRange(location: start, length: end - start)
    }

    mutating func run() -> String? {
        let parser = MarkdownParser()
        var source = document()
        func resolve(
            _ source: String, prior: MarkdownParsePrior?, tracker: MarkdownEditTracker,
            into statistics: inout ParseStatistics
        ) -> MarkdownParseResolution {
            parser.resolveParse(
                source: source, prior: prior, pendingRange: tracker.pendingRange,
                spliceAllowed: prior != nil && !tracker.forcesFullReparse, statistics: &statistics
            )
        }
        let tracker = MarkdownEditTracker()
        var unused = ParseStatistics()
        var current = resolve(source, prior: nil, tracker: tracker, into: &unused).state
        center = pick((source as NSString).length)
        for step in 0..<30 {
            var edits: [String] = []
            let parsed = MarkdownEditTracker.ParsedState(
                sourceOrderedBlocks: current.sourceOrderedBlocks,
                sourceLength: (source as NSString).length,
                multiLineSpanRanges: current.multiLineSpanRanges,
                sourceOrderedBlockIndex: MarkdownSourceRangeIndex(
                    sourceOrderedRanges: current.sourceOrderedBlocks.map(\.sourceRange)
                )
            )
            for _ in 0..<(pick(4) == 0 ? 1 + pick(4) : 1) {
                let text = source as NSString
                let (unaligned, replacement) = edit(of: text)
                let range = Self.wholeCharacters(unaligned, in: text)
                edits.append("\(range) -> \(replacement.debugDescription)")
                source = text.replacingCharacters(in: range, with: replacement)
                let inserted = NSRange(location: range.location, length: (replacement as NSString).length)
                tracker.remap(forEditedRange: inserted, delta: inserted.length - range.length)
                tracker.recordEdit(
                    affectedRange: range, source: source, parsed: parsed, sourceCodeMode: false,
                    reachesOtherLines: replacement.filter(\.isNewline).count > 1
                )
            }
            let live = resolve(source, prior: current.asPrior, tracker: tracker, into: &statistics)
            let window = tracker.pendingRange
            tracker.consume()
            let cold = resolve(source, prior: nil, tracker: tracker, into: &unused).state
            if let difference = Self.difference(live.state, cold) {
                return """
                chain seed \(seed) step \(step), edits \(edits), window \(String(describing: window)), \
                spliced \(live.incrementalWindow != nil)
                \(difference)
                BEFORE: \(current.document.source.debugDescription)
                AFTER: \(source.debugDescription)
                """
            }
            current = live.state
        }
        return nil
    }

    private static func difference(_ live: MarkdownParseState, _ cold: MarkdownParseState) -> String? {
        func sorted(_ blocks: [MarkdownBlock]) -> [String] {
            blocks.map { "\($0)" }.sorted()
        }
        func sorted(_ spans: [MarkdownSpan]) -> [String] {
            spans.map { "\($0)" }.sorted()
        }
        let lists = [
            ("blocks", sorted(live.document.blocks), sorted(cold.document.blocks)),
            ("spans", sorted(live.document.spans), sorted(cold.document.spans)),
            ("nested emphasis", sorted(live.nestedEmphasis), sorted(cold.nestedEmphasis)),
            ("nested links", sorted(live.nestedLinks), sorted(cold.nestedLinks)),
            ("linked images", live.linkedImages.map { "\($0)" }.sorted(), cold.linkedImages.map { "\($0)" }.sorted())
        ]
        for (name, live, cold) in lists where live != cold {
            let extra = live.filter { !cold.contains($0) }.prefix(3)
            let missing = cold.filter { !live.contains($0) }.prefix(3)
            return "\(name): only in place \(Array(extra)), only from nothing \(Array(missing))"
        }
        return nil
    }
}

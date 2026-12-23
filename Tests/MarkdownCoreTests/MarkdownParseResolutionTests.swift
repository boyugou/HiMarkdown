import XCTest
@testable import MarkdownCore

/// `MarkdownParser.resolveParse` with `MarkdownEditTracker`: the incremental parse the macOS and
/// iOS editors share. Every resolved state must equal a fresh whole-document parse of the same text,
/// including when several edits accumulate between two parses (a debounced render).
///
/// Deep mining needs no source edits:
///   HIMARKDOWN_RESOLVE_CHAIN_COUNT=20000 HIMARKDOWN_RESOLVE_CHAIN_STEPS=20 \
///     swift test --filter MarkdownParseResolutionTests
/// A failure prints its chain seed; replay just that chain with HIMARKDOWN_RESOLVE_CHAIN_SEED=<seed>.
final class MarkdownParseResolutionTests: XCTestCase {
    private static var parser: MarkdownParser { MarkdownParser() }

    private static func wholeState(_ source: String) -> MarkdownParseState {
        var statistics = ParseStatistics()
        return Self.parser.resolveParse(
            source: source,
            prior: nil,
            pendingRange: nil,
            spliceAllowed: false,
            statistics: &statistics
        ).state
    }

    private static func sorted(_ blocks: [MarkdownBlock]) -> [String] {
        blocks.map { "\($0.kind)@\($0.sourceRange.location),\($0.sourceRange.length)" }.sorted()
    }

    private static func sorted(_ spans: [MarkdownSpan]) -> [String] {
        spans.map { span in
            let destination = span.linkDestinationRange.map { "@\($0.location),\($0.length)" } ?? ""
            return "\(span.kind)@\(span.sourceRange.location),\(span.sourceRange.length)\(destination)"
        }.sorted()
    }

    /// The first difference between two states, or nil when they agree.
    private static func difference(_ lhs: MarkdownParseState, _ rhs: MarkdownParseState) -> String? {
        let pairs: [(String, [String], [String])] = [
            ("blocks", Self.sorted(lhs.document.blocks), Self.sorted(rhs.document.blocks)),
            ("spans", Self.sorted(lhs.document.spans), Self.sorted(rhs.document.spans)),
            ("nested emphasis", Self.sorted(lhs.nestedEmphasis), Self.sorted(rhs.nestedEmphasis)),
            ("nested links", Self.sorted(lhs.nestedLinks), Self.sorted(rhs.nestedLinks)),
            ("source-ordered blocks", Self.sorted(lhs.sourceOrderedBlocks), Self.sorted(rhs.sourceOrderedBlocks)),
            ("source-ordered spans", Self.sorted(lhs.sourceOrderedSpans), Self.sorted(rhs.sourceOrderedSpans)),
            (
                "linked images",
                lhs.linkedImages.map { "\($0.image.sourceRange)\($0.href)" }.sorted(),
                rhs.linkedImages.map { "\($0.image.sourceRange)\($0.href)" }.sorted()
            )
        ]
        for (name, left, right) in pairs where left != right {
            let onlyLeft = Set(left).subtracting(right).sorted().prefix(3)
            let onlyRight = Set(right).subtracting(left).sorted().prefix(3)
            return "\(name) differ: only in resolved \(Array(onlyLeft)), only in whole parse \(Array(onlyRight))"
        }
        if lhs.hasBadgeOpener != rhs
            .hasBadgeOpener { return "hasBadgeOpener \(lhs.hasBadgeOpener) vs \(rhs.hasBadgeOpener)" }
        return nil
    }

    private let longDocument: String = (1...40).map {
        "# Section \($0)\n\nA paragraph with **strong** text, `code`, and a [link](https://example.com/\($0)).\nIt wraps onto a second line.\n\n- item one\n- item two\n"
    }.joined(separator: "\n")

    func testAColdParseIsWhole() {
        var statistics = ParseStatistics()
        let resolution = Self.parser.resolveParse(
            source: longDocument,
            prior: nil,
            pendingRange: nil,
            spliceAllowed: true,
            statistics: &statistics
        )
        XCTAssertEqual(statistics, { var s = ParseStatistics(); s.fullParses = 1; s.nestedFullScans = 1; return s }())
        XCTAssertNil(resolution.incrementalWindow)
        XCTAssertFalse(resolution.recomputedWholesale)
        XCTAssertFalse(resolution.state.hasBadgeOpener)
    }

    func testALocalEditSplicesAndMatchesAWholeParse() {
        let prior = Self.wholeState(longDocument)
        let tracker = MarkdownEditTracker()
        let location = (longDocument as NSString).range(of: "second line", range: NSRange(location: 3000, length: 500))
            .location + 3
        let affected = NSRange(location: location, length: 0)
        let edited = (longDocument as NSString).replacingCharacters(in: affected, with: "x")
        tracker.recordEdit(
            affectedRange: affected, source: edited,
            parsed: .init(
                sourceOrderedBlocks: prior.sourceOrderedBlocks,
                sourceLength: (longDocument as NSString).length,
                multiLineSpanRanges: prior.multiLineSpanRanges
            ),
            sourceCodeMode: false
        )

        var statistics = ParseStatistics()
        let resolution = Self.parser.resolveParse(
            source: edited, prior: prior.asPrior, pendingRange: tracker.pendingRange,
            spliceAllowed: !tracker.forcesFullReparse, statistics: &statistics
        )

        XCTAssertEqual(statistics.incrementalParses, 1)
        XCTAssertEqual(statistics.fullParses, 0)
        XCTAssertNotNil(resolution.incrementalWindow)
        XCTAssertNil(Self.difference(resolution.state, Self.wholeState(edited)))
    }

    func testNestedReferenceStillResolvesWhenItsDefinitionIsOutsideTheEdit() {
        let source = "**[local map][trail]** in this paragraph.\n\n" + longDocument + "\n[trail]: #map \"Map\""
        let prior = Self.wholeState(source)
        let tracker = MarkdownEditTracker()
        let label = (source as NSString).range(of: "local map")
        let affected = NSRange(location: label.location, length: 0)
        let edited = (source as NSString).replacingCharacters(in: affected, with: "the ")
        tracker.recordEdit(
            affectedRange: affected, source: edited,
            parsed: .init(
                sourceOrderedBlocks: prior.sourceOrderedBlocks,
                sourceLength: source.utf16.count,
                multiLineSpanRanges: prior.multiLineSpanRanges
            ),
            sourceCodeMode: false
        )

        var statistics = ParseStatistics()
        let resolved = Self.parser.resolveParse(
            source: edited, prior: prior.asPrior, pendingRange: tracker.pendingRange,
            spliceAllowed: !tracker.forcesFullReparse, statistics: &statistics
        )
        XCTAssertNotNil(resolved.incrementalWindow)
        XCTAssertNil(Self.difference(resolved.state, Self.wholeState(edited)))
        XCTAssertTrue(resolved.state.nestedLinks.contains {
            $0.kind == .link(destination: "#map", title: "Map")
        })
    }

    func testSplicingDisallowedParsesTheWholeDocument() {
        let prior = Self.wholeState(longDocument)
        let edited = longDocument + "tail\n"
        var statistics = ParseStatistics()
        let resolution = Self.parser.resolveParse(
            source: edited, prior: prior.asPrior, pendingRange: NSRange(
                location: (longDocument as NSString).length,
                length: 5
            ),
            spliceAllowed: false, statistics: &statistics
        )
        XCTAssertEqual(statistics.fullParses, 1)
        XCTAssertNil(resolution.incrementalWindow)
        XCTAssertNil(Self.difference(resolution.state, Self.wholeState(edited)))
    }

    func testTypingABadgeOpenerIsTrackedAcrossEdits() {
        var source = "Intro paragraph.\n\nTail paragraph.\n"
        var state = Self.wholeState(source)
        XCTAssertFalse(state.hasBadgeOpener)
        let tracker = MarkdownEditTracker()
        var statistics = ParseStatistics()
        let badge = "[![alt](img.png)](https://example.com)"
        var location = (source as NSString).range(of: "Intro paragraph.").upperBound
        for character in badge {
            let typed = String(character)
            let affected = NSRange(location: location, length: 0)
            source = (source as NSString).replacingCharacters(in: affected, with: typed)
            tracker.remap(
                forEditedRange: NSRange(location: location, length: typed.utf16.count),
                delta: typed.utf16.count
            )
            tracker.recordEdit(
                affectedRange: affected, source: source,
                parsed: .init(
                    sourceOrderedBlocks: state.sourceOrderedBlocks,
                    sourceLength: (state.document.source as NSString).length,
                    multiLineSpanRanges: state.multiLineSpanRanges
                ),
                sourceCodeMode: false
            )
            state = Self.parser.resolveParse(
                source: source, prior: state.asPrior, pendingRange: tracker.pendingRange,
                spliceAllowed: !tracker.forcesFullReparse, statistics: &statistics
            ).state
            tracker.consume()
            location += typed.utf16.count
            XCTAssertNil(
                Self.difference(state, Self.wholeState(source)),
                "after typing \(typed.debugDescription): \(source.debugDescription)"
            )
        }
        XCTAssertTrue(state.hasBadgeOpener)
        XCTAssertEqual(state.linkedImages.count, 1)
    }

    func testRandomEditChainsMatchWholeParses() {
        let env = ProcessInfo.processInfo.environment
        let steps = env["HIMARKDOWN_RESOLVE_CHAIN_STEPS"].flatMap(Int.init) ?? 12
        if let text = env["HIMARKDOWN_RESOLVE_CHAIN_SEED"], let seed = UInt64(text) {
            if let failure = Self.runChain(seed: seed, steps: steps) { XCTFail(failure) }
            return
        }
        let count = env["HIMARKDOWN_RESOLVE_CHAIN_COUNT"].flatMap(Int.init) ?? 40
        let sliceCount = max(1, min(count, ProcessInfo.processInfo.activeProcessorCount * 4))
        let failure = FailureBox()
        DispatchQueue.concurrentPerform(iterations: sliceCount) { slice in
            var index = slice
            while index < count, failure.message == nil {
                let seed = 0xB0A7 &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15
                if let message = Self.runChain(seed: seed, steps: steps) {
                    failure.record(message)
                    return
                }
                index += sliceCount
            }
        }
        if let message = failure.message { XCTFail(message) }
    }

    /// The first failure any parallel chain reports.
    private final class FailureBox: @unchecked Sendable {
        private let lock = NSLock()
        private var first: String?

        var message: String? {
            lock.lock()
            defer { lock.unlock() }
            return first
        }

        func record(_ message: String) {
            lock.lock()
            defer { lock.unlock() }
            if first == nil { first = message }
        }
    }

    /// Seeds whose chains found defects while the batched-edit resolver was built, replayed at the
    /// depth they were found at. Each comment names the rule the seed exercised. The seeds are only
    /// meaningful with the fragment and typed-character lists below, so changing either re-maps them.
    func testChainsThatFoundDefectsStayClean() {
        let defects: [(seed: UInt64, rule: String)] = [
            (9900880385834861018, "a link destination crossing a paragraph run needs the bracket pairing guard"),
            (5266890765482481338, "a link opened in one run and closed in the next needs the bracket pairing guard"),
            (
                15569544861197815591,
                "an unterminated backtick fence is closed only by its own marker, not by a tilde line"
            ),
            (9462015138043351887, "every paragraph run a window touches is expanded, not only the first"),
            (17370565639581430290, "a pipe line typed above a headerless table's separator forms a header"),
        ]
        for defect in defects {
            XCTAssertNil(Self.runChain(seed: defect.seed, steps: 20), defect.rule)
        }
    }

    private static let fragments = [
        "# Head", "===", "plain **b** `c` text", "see [ref][rd] here", "[rd]: https://x.example", "- item", "1. one",
        "> quote", "> [!NOTE]", "| A | B |", "|---|---|", "| 1 | 2 |", "```", "code", "$$", "x=1", "term",
        ": definition",
        "[^1]: note", "ref[^1] here", "<!-- c -->", "    indented", "- [ ] task", "---", "title: t", "",
        "<!-- open", "close -->", "```swift", "~~~", "<div>", "</div>", "$$ x $$", "![img](a.png)",
        "[![b](i.png)](https://x.example)",
        "*emphasis that\nspans lines*", "a [link\nacross](https://x.example) b", "inline $m^2$ math",
        "\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}",
        "emoji \u{1F600} line", "Plain paragraph with enough words that edits land in the middle of it.",
        "- ```swift", "1. ~~~", "  - ```", "  ```", "   ```", "    ```", "      ```", "  code in item",
        "    code in item",
        "<!-- a --> tail", "end --> tail", "[rd]:", "/url", "  \"title\"", "[rd]: /url \"t\" ok",
        "    - nested", "      - deep", "  text in item", "-     code behind"
    ]
    private static let typed = [
        "x",
        " ",
        "*",
        "`",
        "$",
        "_",
        "|",
        "-",
        "#",
        ">",
        "\n",
        "[",
        "]",
        "(",
        ")",
        "!",
        "=",
        "~",
        "<",
        "\u{4F60}",
        "\u{1F600}"
    ]

    /// One chain: batches of one to three edits, each followed by one parse of the accumulated
    /// window, compared against a fresh whole-document parse. Returns a failure dump, or nil.
    private static func runChain(seed: UInt64, steps: Int) -> String? {
        var generator = seed
        func next() -> UInt64 {
            generator = generator &* 6364136223846793005 &+ 1442695040888963407
            return generator >> 11
        }
        func pick(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }

        var source = (0..<(8 + pick(16))).map { _ in Self.fragments[pick(Self.fragments.count)] }
            .joined(separator: "\n") + "\n"
        var state = Self.wholeState(source)
        let tracker = MarkdownEditTracker()
        var statistics = ParseStatistics()
        for step in 0..<steps {
            var log: [String] = []
            let before = source
            for _ in 0..<(1 + pick(3)) {
                let ns = source as NSString
                let range: NSRange
                let replacement: String
                switch pick(4) {
                case 0:
                    guard ns.length > 0 else { continue }
                    range = ns.rangeOfComposedCharacterSequence(at: pick(ns.length))
                    replacement = ""
                case 1:
                    let location = ns.length == 0
                        ? 0
                        : ns.rangeOfComposedCharacterSequence(at: pick(ns.length)).location
                    let length = min(ns.length - location, 1 + pick(12))
                    range = NSRange(location: location, length: ns.length == 0 ? 0 : length)
                    replacement = Self.typed[pick(Self.typed.count)]
                default:
                    let location = ns.length == 0
                        ? 0
                        : (pick(ns.length + 1) == ns.length
                            ? ns.length
                            : ns.rangeOfComposedCharacterSequence(at: pick(ns.length)).location)
                    range = NSRange(location: location, length: 0)
                    replacement = Self.typed[pick(Self.typed.count)]
                }
                source = ns.replacingCharacters(in: range, with: replacement)
                let inserted = (replacement as NSString).length
                // The storage reports the edit before the change callback records it.
                tracker.remap(
                    forEditedRange: NSRange(location: range.location, length: inserted),
                    delta: inserted - range.length
                )
                tracker.recordEdit(
                    affectedRange: range, source: source,
                    parsed: .init(
                        sourceOrderedBlocks: state.sourceOrderedBlocks,
                        sourceLength: (state.document.source as NSString).length,
                        multiLineSpanRanges: state.multiLineSpanRanges,
                        sourceOrderedBlockIndex: MarkdownSourceRangeIndex(
                            sourceOrderedRanges: state.sourceOrderedBlocks
                                .map(\.sourceRange)
                        )
                    ),
                    sourceCodeMode: false
                )
                log.append("replace \(range) with \(replacement.debugDescription)")
            }
            let pending = tracker.pendingRange
            state = Self.parser.resolveParse(
                source: source, prior: state.asPrior, pendingRange: pending,
                spliceAllowed: !tracker.forcesFullReparse, statistics: &statistics
            ).state
            tracker.consume()
            if let problem = Self.difference(state, Self.wholeState(source)) {
                return "chain seed \(seed) step \(step) (\(log.joined(separator: "; "))): \(problem)\npending window: \(String(describing: pending))\nBEFORE:\n\(before)\nDOC:\n\(source)"
            }
        }
        return nil
    }
}

private extension NSRange {
    var upperBound: Int { location + length }
}

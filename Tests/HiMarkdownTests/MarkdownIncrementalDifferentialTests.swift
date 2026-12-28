import Synchronization
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Differential check of the per-keystroke incremental-parse fast path: for a
/// wide sweep of single-character insertions across a representative document,
/// the spliced incremental parse must produce the same blocks and spans as a
/// full parse of the post-edit source. The container's guards that divert an
/// edit to a full reparse (multi-line spans, multi-line inserts) are replicated
/// here so only edits that actually take the incremental path are asserted —
/// otherwise a "divergence" would just be a case the container reparses whole.
final class MarkdownIncrementalDifferentialTests: XCTestCase {
    private let parser = MarkdownParser()
    private let comparison = ParseComparison()

    /// Covers headings, paragraphs, emphasis/strong/code, links, lists (tight,
    /// ordered, task), a blockquote, a fenced code block, a pipe table, and an
    /// inline-math span — the block and span kinds the splice has to preserve.
    private let document = """
    # Title here

    A paragraph with **bold**, *italic*, `code`, and a [link](https://example.com).

    - first item
    - second item with *emphasis*
    - third

    1. one
    2. two

    - [ ] todo
    - [x] done

    > A quote with **strong** text.

    ```swift
    let x = 1
    print(x)
    ```

    | Col A | Col B |
    |-------|-------|
    | a1    | b1    |
    | a2    | b2    |

    Inline math $x^2 + y^2$ in a sentence.

    A reference [rlink][rd] usage line.

    [rd]: https://ref.example.com

    Final paragraph.
    """

    func testColdEditorParseAgreesWithIndividualInlinePasses() {
        let source = document + "\n\n" + """
        👩🏽‍💻 **[cafe\u{301}](url)\u{301} and _nested_** beside `[[literal]] #literal` and $x_*y*$.
        > A **wrapped
        > [link](dest)**

        [label]: somewhere
        ![图][label] [题][label] [[wiki]] #tag

        ```md
        **[[fenced]] #fenced**
        ```
        """
        let standalone = parser.parse(source)
        var statistics = ParseStatistics()
        let cold = parser.resolveParse(
            source: source,
            prior: nil,
            pendingRange: nil,
            spliceAllowed: false,
            statistics: &statistics
        ).state
        XCTAssertEqual(cold.document.blocks, standalone.blocks)
        XCTAssertEqual(cold.document.spans, standalone.spans)
        XCTAssertEqual(cold.nestedEmphasis, parser.nestedEmphasisSpans(source, blocks: standalone.blocks))
        XCTAssertEqual(cold.nestedLinks, parser.nestedLinkSpans(source, blocks: standalone.blocks))
        let linkRange = (source as NSString).range(of: "[cafe\u{301}](url)", options: .literal)
        XCTAssertTrue(cold.nestedLinks.contains { $0.sourceRange == linkRange })
    }

    /// Stresses blank-line boundaries specifically — the splice's weak spot:
    /// consecutive blank lines, blanks between list items, and a trailing blank.
    private let blankHeavyDocument = """
    Para one.



    Para two after two blanks.

    - item one

    - item two after a blank

    - item three


    > quote


    Last line.

    """

    /// Indented lines whose block kind depends on the line above them: code after
    /// a blank line or heading, continuation text under a paragraph or list item,
    /// and three-space lines one keystroke from the four-column threshold.
    private let indentedDocument = """
    Para line.

        code after a blank line

    Another para.
        continuation of that paragraph

    - item text
        continuation of the item

    # Head
        code after a heading

    ***
        code after a rule

    Three-space neighbours.
       almost four columns

       almost four after blank

    Last.
    """

    func testSingleCharInsertionsMatchFullParse() {
        for document in [document, blankHeavyDocument, indentedDocument] {
            assertInsertionsMatchFullParse(in: document)
        }
    }

    private func assertInsertionsMatchFullParse(in base: String) {
        let prior = parser.parse(base)
        let multiLine = comparison.multiLineSpanRanges(in: base, prior: prior)
        let ns = base as NSString

        var checkedIncremental = 0
        // Insert at a sweep of positions, with a few representative characters.
        // A lone backtick is intentionally excluded: inserting one unmatched
        // inline-code delimiter can open a code span that pairs with a distant
        // backtick, forming a span longer than any bounded reparse window can
        // see. That is an inherent limitation of windowed parsing (and is
        // mitigated in the app, where auto-pairing inserts a balanced `` pair),
        // not the splice-boundary correctness this test guards.
        for location in stride(from: 0, through: ns.length, by: 1) {
            for insert in ["x", "*", " ", "#", "-", "=", "|", "[", "\n"] {
                if let mismatch = comparison.differential(
                    base: base, prior: prior, multiLine: multiLine,
                    insert: insert, at: location
                ) {
                    XCTFail(mismatch)
                    return
                }
                if comparison.takesIncrementalPath(insert: insert, at: location, base: base, multiLine: multiLine) {
                    checkedIncremental += 1
                }
            }
        }
        // Guard against the whole sweep silently falling back to full parses,
        // which would make the test vacuous.
        XCTAssertGreaterThan(checkedIncremental, 100, "expected many edits to exercise the incremental path")
    }

    /// Random-document fuzz over the same differential: the fixed sweeps
    /// cover positions exhaustively on one representative document; this
    /// varies the DOCUMENT (seeded grammar including the splice's historic
    /// weak spots — reference definitions, setext underlines, tables, blank
    /// runs) and asserts a random sample of edits per document.
    func testRandomDocumentsMatchFullParse() {
        var state: UInt64 = 0x1ACE
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
        func pick(_ n: Int) -> Int { Int(next() % UInt64(n)) }

        let fragments = [
            "# Head", "Heading text", "===", "---", "plain **b** *i* `c` text",
            "see [ref][rd] here", "[rd]: https://x.example", "- item",
            "- [ ] task", "1. one", "> quote", "| A | B |", "|---|---|",
            "| 1 | 2 |", "```", "code line", "Inline $m+1$ math.", "",
            "    indented", "        deeper indented", "   three spaces",
            "- ```swift", "- # *H", "1. ## H\\", "1. ~~~", "  - ```", "  ```", "   ```", "    ```", "      ```",
            "  code in item",
            "    code in item",
            "<!-- a --> tail", "end --> tail", "[rd]:", "/url", "  \"title\"", "[rd]: /url \"t\" ok",
            "    - nested", "      - deep", "  text in item", "-     code behind"
        ]
        for _ in 0..<25 {
            var lines: [String] = []
            for _ in 0..<(6 + pick(18)) { lines.append(fragments[pick(fragments.count)]) }
            let base = lines.joined(separator: "\n") + "\n"
            let prior = parser.parse(base)
            let multiLine = comparison.multiLineSpanRanges(in: base, prior: prior)
            let ns = base as NSString
            for _ in 0..<12 {
                let location = pick(ns.length + 1)
                let insert = ["x", "*", " ", "#", "-", "=", "|", "[", "][", "$$", "|--", "> "][pick(12)]
                if let mismatch = comparison.differential(
                    base: base, prior: prior, multiLine: multiLine,
                    insert: insert, at: location
                ) {
                    XCTFail("doc fuzz: \(mismatch)\nDOC:\n\(base)")
                    return
                }
            }
            for _ in 0..<8 where ns.length > 1 {
                let location = pick(ns.length - 1)
                if let mismatch = comparison.deletionDifferential(
                    base: base, prior: prior, multiLine: multiLine,
                    deletedRange: NSRange(location: location, length: 1)
                ) {
                    XCTFail("doc fuzz (delete): \(mismatch)\nDOC:\n\(base)")
                    return
                }
            }
        }
    }

    /// CERTIFIED DEPTH: 1,000,000 chains x 20 steps run clean on the
    /// parallel harness (~43 min — twenty million edits differentially
    /// verified); the retired serial seed stream had separately certified
    /// 500,000 chains. CI runs 15 chains; deep mining needs no source
    /// edits:
    ///   HIMARKDOWN_CHAIN_COUNT=1000000 HIMARKDOWN_CHAIN_STEPS=20 \
    ///     swift test --filter testSequentialEditChainsMatchFullParse
    /// A failure prints its chain SEED; replay just that chain in
    /// milliseconds with HIMARKDOWN_CHAIN_SEED=<seed>.
    ///
    /// Sequence fuzz: the container feeds each incremental result back as
    /// the next edit's prior, so a divergence can ACCUMULATE across
    /// keystrokes even when every single step looks acceptable. Chains of
    /// random edits must stay byte-equivalent to a full parse at every step,
    /// with guard-diverted steps taking the full parse as their next prior
    /// exactly as the container does. Chains are independent (per-chain
    /// seeds derived from the chain index), so they run in parallel across
    /// cores.
    func testSequentialEditChainsMatchFullParse() {
        let env = ProcessInfo.processInfo.environment
        if let seedText = env["HIMARKDOWN_CHAIN_SEED"], let seed = UInt64(seedText) {
            let steps = env["HIMARKDOWN_CHAIN_STEPS"].flatMap(Int.init) ?? 20
            if let failure = comparison.runEditChain(seed: seed, steps: steps) {
                XCTFail(failure)
            }
            return
        }
        let chainCount = env["HIMARKDOWN_CHAIN_COUNT"].flatMap(Int.init) ?? 15
        let steps = env["HIMARKDOWN_CHAIN_STEPS"].flatMap(Int.init) ?? 10

        // Chunked striding: one dispatch per slice (not per chain) keeps
        // all cores saturated on million-chain runs instead of paying
        // per-iteration dispatch and early-exit lock checks.
        let sliceCount = max(1, min(chainCount, ProcessInfo.processInfo.activeProcessorCount * 4))
        let firstFailure = Mutex<String?>(nil)
        DispatchQueue.concurrentPerform(iterations: sliceCount) { slice in
            let comparison = ParseComparison()
            var chainIndex = slice
            while chainIndex < chainCount {
                if chainIndex % 256 == slice % 256 {
                    let alreadyFailed = firstFailure.withLock { $0 != nil }
                    if alreadyFailed { return }
                }
                let seed = 0x5E01 &+ UInt64(chainIndex) &* 0x9E37_79B9_7F4A_7C15
                if let failure = comparison.runEditChain(seed: seed, steps: steps) {
                    firstFailure.withLock { if $0 == nil { $0 = failure } }
                    return
                }
                chainIndex += sliceCount
            }
        }
        if let failure = firstFailure.withLock({ $0 }) {
            XCTFail(failure)
        }
    }

    /// Front-matter contiguity (a blank line disqualifies) interacts with
    /// the splice in both directions; both must match a full parse.
    func testFrontMatterFormationAndDissolutionMatchFullParse() {
        // Dissolution: a blank typed inside existing front matter.
        let pre = "---\ntitle: x\nkey: y\n---\nBody text here.\n"
        let prior = parser.parse(pre)
        XCTAssertTrue(prior.blocks.contains { $0.kind == .frontMatter })
        let ns = pre as NSString
        let at = ns.range(of: "title: x\n").upperBound
        let post = ns.replacingCharacters(in: NSRange(location: at, length: 0), with: "\n")
        let planned = MarkdownReparseWindowPlanner().reparseRange(
            source: post, parsedBlocks: prior.blocks,
            editRange: NSRange(location: at, length: 0), editDelta: 1,
            parsedBlocksAreSourceOrdered: false
        )
        let reparse = (post as NSString).paragraphRange(for: planned)
        let inc = parser.parseIncremental(source: post, prior: prior, safeRange: reparse)
        let full = parser.parse(post)
        XCTAssertEqual(
            inc.blocks.map { "\($0.kind)@\($0.sourceRange)" }.sorted(),
            full.blocks.map { "\($0.kind)@\($0.sourceRange)" }.sorted()
        )
        XCTAssertFalse(full.blocks.contains { $0.kind == .frontMatter }, "the blank dissolved the block")
    }

    func testSingleCharDeletionsMatchFullParse() {
        let base = document
        let prior = parser.parse(base)
        let multiLine = comparison.multiLineSpanRanges(in: base, prior: prior)
        let ns = base as NSString

        var checkedIncremental = 0
        for location in 0..<ns.length {
            let deletedRange = NSRange(location: location, length: 1)
            if let mismatch = comparison.deletionDifferential(
                base: base, prior: prior, multiLine: multiLine, deletedRange: deletedRange
            ) {
                XCTFail(mismatch)
                return
            }
            if comparison.deletionTakesIncrementalPath(deletedRange: deletedRange, base: base, multiLine: multiLine) {
                checkedIncremental += 1
            }
        }
        XCTAssertGreaterThan(checkedIncremental, 100, "expected many deletions to exercise the incremental path")
    }

    func testSelectAndReplaceMatchesFullParse() {
        for base in [document, blankHeavyDocument] {
            assertReplacementsMatchFullParse(in: base)
        }
    }

    private func assertReplacementsMatchFullParse(in base: String) {
        let prior = parser.parse(base)
        let multiLine = comparison.multiLineSpanRanges(in: base, prior: prior)
        let ns = base as NSString

        var checked = 0
        // Replace a short selection with a short string: net delta of any sign.
        // This sweeps boundary-block interiors (fenced code, tables) too — the
        // planner maps their pre-edit ranges through the edit delta, so the window
        // covers a grown/shrunk block's full new extent.
        for location in stride(from: 0, through: ns.length, by: 2) {
            for length in [1, 4] {
                for replacement in ["z", "word", "ab cd"] {
                    let range = NSRange(location: location, length: length)
                    if let mismatch = comparison.replacementDifferential(
                        base: base, prior: prior, multiLine: multiLine,
                        range: range, replacement: replacement
                    ) {
                        XCTFail(mismatch)
                        return
                    }
                    if comparison.replacementTakesIncrementalPath(
                        range: range,
                        replacement: replacement,
                        base: base,
                        multiLine: multiLine
                    ) {
                        checked += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 100, "expected many replacements to exercise the incremental path")
    }
}

/// One per serial test or parallel slice. The nested span cache must never
/// resolve one chain's edit against another chain's prior document.
private final class ParseComparison {
    private let parser = MarkdownParser()
    private var nestedPrior: MarkdownParsePrior?

    /// One independent edit chain; returns a failure dump (nil = clean).
    /// The seed fully determines the chain — replay any failure standalone
    /// via HIMARKDOWN_CHAIN_SEED.
    func runEditChain(seed: UInt64, steps: Int) -> String? {
        var state: UInt64 = seed
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
        func pick(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }

        let fragments = [
            "# Head", "===", "plain **b** `c`", "see [ref][rd] here",
            "[rd]: https://x.example", "- item", "1. one", "> quote",
            "> [!NOTE]", "| A | B |", "|---|---|", "| 1 | 2 |", "```",
            "code", "$$", "x=1", "term", ": definition", "[^1]: note",
            "ref[^1] here", "<!-- c -->", "    indented", "- [ ] task",
            "---", "title: t", "", "        deeper indented", "   three spaces", "\tTabbed",
            "<!-- open", "close -->", "```swift", "~~~", "<div>", "</div>", "$$ x $$",
            "- ```swift", "- # *H", "1. ## H\\", "1. ~~~", "  - ```", "  ```", "   ```", "    ```", "      ```",
            "  code in item",
            "    code in item",
            "<!-- a --> tail", "end --> tail", "[rd]:", "/url", "  \"title\"", "[rd]: /url \"t\" ok",
            "    - nested", "      - deep", "  text in item", "-     code behind",
            "- [ ] ```", "\u{FEFF}```", "-\t```", "10) ```js", "  > q", "    # h", "\t- tab item", "\t\tcode",
            "break\\", "- item\\", "open *emphasis", "closed* here", "`open code", "close` it"
        ]
        var lines: [String] = []
        for _ in 0..<(6 + pick(14)) { lines.append(fragments[pick(fragments.count)]) }
        var source = lines.joined(separator: "\n") + "\n"
        var prior = parser.parse(source)

        for step in 0..<steps {
            let ns = source as NSString
            let multiLine = multiLineSpanRanges(in: source, prior: prior)

            // One step in four DELETES a character — the reverse cascades
            // (a deletion that FORMS a closer, dissolves a marker, or merges
            // a run) explore guard directions insertion never reaches.
            if pick(4) == 0, ns.length > 1 {
                let deletedRange = NSRange(location: pick(ns.length), length: 1)
                guard deletionTakesIncrementalPath(deletedRange: deletedRange, base: source, multiLine: multiLine)
                else {
                    source = ns.replacingCharacters(in: deletedRange, with: "")
                    prior = parser.parse(source)
                    continue
                }
                let newSource = ns.replacingCharacters(in: deletedRange, with: "")
                let planned = MarkdownReparseWindowPlanner().reparseRange(
                    source: newSource, parsedBlocks: prior.blocks,
                    editRange: deletedRange, editDelta: -1,
                    parsedBlocksAreSourceOrdered: false
                )
                let validRange = MarkdownSelectionRangeValidator.isValid(
                    planned,
                    sourceLength: (newSource as NSString).length
                )
                    ? planned
                    : NSRange(location: 0, length: (newSource as NSString).length)
                let reparseRange = (newSource as NSString).paragraphRange(for: validRange)
                let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: reparseRange)
                let full = parser.parse(newSource)
                if signature(incremental.blocks) != signature(full.blocks)
                    || spanSignature(incremental.spans) != spanSignature(full.spans) {
                    return """
                    chain seed \(seed) step \(step) diverged deleting at \(deletedRange.location) (char \(escaped(ns.substring(with: deletedRange))))
                      priB:  \(signature(prior.blocks))
                      incB:  \(signature(incremental.blocks))
                      fullB: \(signature(full.blocks))
                      incS:  \(spanSignature(incremental.spans))
                      fullS: \(spanSignature(full.spans))
                    DOC:
                    \(newSource)
                    """
                }
                if let nestedMismatch = nestedSpanDivergence(
                    prior: prior, newSource: newSource, reparseRange: reparseRange,
                    full: full, label: "chain seed \(seed) step \(step)"
                ) {
                    return """
                    chain nested: \(nestedMismatch)
                    edit: delete at \(deletedRange.location), window \(reparseRange)
                    priorB: \(signature(prior.blocks))
                    DOC:
                    \(newSource)
                    """
                }
                source = newSource
                prior = incremental
                continue
            }

            let location = pick(ns.length + 1)
            let insert = ["x", "*", " ", "#", "-", "=", "|", "["][pick(8)]

            guard takesIncrementalPath(insert: insert, at: location, base: source, multiLine: multiLine) else {
                // The container would full-reparse here; mirror it.
                source = ns.replacingCharacters(in: NSRange(location: location, length: 0), with: insert)
                prior = parser.parse(source)
                continue
            }
            let newSource = ns.replacingCharacters(in: NSRange(location: location, length: 0), with: insert)
            let planned = MarkdownReparseWindowPlanner().reparseRange(
                source: newSource, parsedBlocks: prior.blocks,
                editRange: NSRange(location: location, length: 0), editDelta: 1,
                parsedBlocksAreSourceOrdered: false
            )
            let reparseRange = (newSource as NSString).paragraphRange(for: planned)
            let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: reparseRange)
            let full = parser.parse(newSource)
            if signature(incremental.blocks) != signature(full.blocks)
                || spanSignature(incremental.spans) != spanSignature(full.spans) {
                return """
                chain seed \(seed) step \(step) diverged inserting \(escaped(insert)) at \(location)
                  priB:  \(signature(prior.blocks))
                  incB:  \(signature(incremental.blocks))
                  fullB: \(signature(full.blocks))
                  incS:  \(spanSignature(incremental.spans))
                  fullS: \(spanSignature(full.spans))
                DOC:
                \(newSource)
                """
            }
            if let nestedMismatch = nestedSpanDivergence(
                prior: prior, newSource: newSource, reparseRange: reparseRange,
                full: full, label: "chain seed \(seed) step \(step)"
            ) {
                return """
                chain nested: \(nestedMismatch)
                edit: insert \(escaped(insert)) at \(location), window \(reparseRange)
                priorB: \(signature(prior.blocks))
                DOC:
                \(newSource)
                """
            }
            source = newSource
            prior = incremental // feed back, as the container does
        }
        return nil
    }

    func replacementDifferential(
        base: String, prior: ParsedMarkdown, multiLine: [NSRange],
        range: NSRange, replacement: String
    ) -> String? {
        guard replacementTakesIncrementalPath(range: range, replacement: replacement, base: base, multiLine: multiLine)
        else {
            return nil
        }
        let ns = base as NSString
        let newSource = ns.replacingCharacters(in: range, with: replacement)

        let planned = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: range,
            editDelta: (newSource as NSString).length - ns.length,
            parsedBlocksAreSourceOrdered: false
        )
        let validRange = MarkdownSelectionRangeValidator.isValid(planned, sourceLength: (newSource as NSString).length)
            ? planned
            : NSRange(location: 0, length: (newSource as NSString).length)
        let reparseRange = (newSource as NSString).paragraphRange(for: validRange)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: reparseRange)
        let full = parser.parse(newSource)

        if signature(incremental.blocks) != signature(full.blocks) {
            return "Block divergence replacing \(range) with \(escaped(replacement)):\n  inc:  \(signature(incremental.blocks))\n  full: \(signature(full.blocks))"
        }
        if spanSignature(incremental.spans) != spanSignature(full.spans) {
            return "Span divergence replacing \(range) with \(escaped(replacement)):\n  inc:  \(spanSignature(incremental.spans))\n  full: \(spanSignature(full.spans))"
        }
        return nestedSpanDivergence(
            prior: prior,
            newSource: newSource,
            reparseRange: reparseRange,
            full: full,
            label: "replacing \(range) with \(escaped(replacement))"
        )
    }

    func replacementTakesIncrementalPath(
        range: NSRange,
        replacement: String,
        base: String,
        multiLine: [NSRange]
    ) -> Bool {
        let ns = base as NSString
        guard MarkdownSelectionRangeValidator.isValid(range, sourceLength: ns.length) else { return false }
        // Multi-line replacement strings force a full reparse (`insertSpansMultipleLines`).
        if MarkdownTextViewContainer.insertSpansMultipleLines(replacement) { return false }
        // A replacement that removes or introduces a code-span/newline delimiter
        // can change spans outside the window — the documented windowing limit.
        let removed = ns.substring(with: range)
        if removed.contains("`") || removed.contains("\n") || replacement.contains("`") || replacement.contains("\n") {
            return false
        }
        for span in multiLine where NSIntersectionRange(range, span).length > 0 { return false }
        return true
    }

    func deletionDifferential(
        base: String, prior: ParsedMarkdown, multiLine: [NSRange], deletedRange: NSRange
    ) -> String? {
        guard deletionTakesIncrementalPath(deletedRange: deletedRange, base: base, multiLine: multiLine) else {
            return nil
        }
        let ns = base as NSString
        let newSource = ns.replacingCharacters(in: deletedRange, with: "")

        let planned = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: deletedRange,
            editDelta: (newSource as NSString).length - ns.length,
            parsedBlocksAreSourceOrdered: false
        )
        let validRange = MarkdownSelectionRangeValidator.isValid(planned, sourceLength: (newSource as NSString).length)
            ? planned
            : NSRange(location: 0, length: (newSource as NSString).length)
        let reparseRange = (newSource as NSString).paragraphRange(for: validRange)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: reparseRange)
        let full = parser.parse(newSource)

        if signature(incremental.blocks) != signature(full.blocks) {
            return "Block divergence deleting at \(deletedRange.location) (char \(escaped(ns.substring(with: deletedRange)))):\n  inc:  \(signature(incremental.blocks))\n  full: \(signature(full.blocks))"
        }
        if spanSignature(incremental.spans) != spanSignature(full.spans) {
            return "Span divergence deleting at \(deletedRange.location):\n  inc:  \(spanSignature(incremental.spans))\n  full: \(spanSignature(full.spans))"
        }
        return nestedSpanDivergence(
            prior: prior,
            newSource: newSource,
            reparseRange: reparseRange,
            full: full,
            label: "deleting at \(deletedRange.location)"
        )
    }

    /// The container records the deleted (pre-edit) range; the same multi-line and
    /// structural guards apply. Deleting a newline joins lines outside the
    /// window, and deleting any pairing delimiter (` * _ $) re-pairs spans
    /// document-wide — the coordinator's removalCouplesPairing forces a full
    /// reparse for those, so the harness diverts them identically.
    func deletionTakesIncrementalPath(deletedRange: NSRange, base: String, multiLine: [NSRange]) -> Bool {
        let ns = base as NSString
        guard MarkdownSelectionRangeValidator.isValid(deletedRange, sourceLength: ns.length) else { return false }
        let deleted = ns.substring(with: deletedRange)
        if deleted.contains("\n") || deleted.contains("`")
            || deleted.contains("*") || deleted.contains("_") || deleted.contains("$") { return false }
        for range in multiLine {
            if NSIntersectionRange(deletedRange, range).length > 0 { return false }
        }
        return true
    }

    /// Returns a failure message if the incremental and full parses diverge for
    /// an edit that takes the incremental path, else nil.
    func differential(
        base: String, prior: ParsedMarkdown, multiLine: [NSRange],
        insert: String, at location: Int
    ) -> String? {
        let affectedRange = NSRange(location: location, length: 0)
        guard takesIncrementalPath(insert: insert, at: location, base: base, multiLine: multiLine) else {
            return nil
        }
        let ns = base as NSString
        let newSource = ns.replacingCharacters(in: affectedRange, with: insert)

        let planned = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: affectedRange,
            editDelta: (newSource as NSString).length - ns.length,
            parsedBlocksAreSourceOrdered: false
        )
        let reparseRange = (newSource as NSString).paragraphRange(for: planned)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: reparseRange)
        let full = parser.parse(newSource)

        if signature(incremental.blocks) != signature(full.blocks) {
            return "Block divergence inserting \(escaped(insert)) at \(location):\n  inc:  \(signature(incremental.blocks))\n  full: \(signature(full.blocks))"
        }
        if spanSignature(incremental.spans) != spanSignature(full.spans) {
            return "Span divergence inserting \(escaped(insert)) at \(location):\n  inc:  \(spanSignature(incremental.spans))\n  full: \(spanSignature(full.spans))"
        }
        return nestedSpanDivergence(
            prior: prior,
            newSource: newSource,
            reparseRange: reparseRange,
            full: full,
            label: "inserting \(escaped(insert)) at \(location)"
        )
    }

    /// Check the editor's actual nested scans against the standalone full scan
    /// whenever the resolver can splice the edit.
    private func nestedSpanDivergence(
        prior: ParsedMarkdown, newSource: String, reparseRange: NSRange,
        full: ParsedMarkdown, label: String
    ) -> String? {
        var statistics = ParseStatistics()
        if nestedPrior?.document.source.isLiterallyEqual(to: prior.source) != true {
            nestedPrior = parser.resolveParse(
                source: prior.source,
                prior: nil,
                pendingRange: nil,
                spliceAllowed: false,
                statistics: &statistics
            ).state.asPrior
        }
        let resolved = parser.resolveParse(
            source: newSource, prior: nestedPrior, pendingRange: reparseRange,
            spliceAllowed: true, statistics: &statistics
        )
        guard resolved.incrementalWindow != nil else { return nil }

        let scans = [
            ("emphasis", resolved.state.nestedEmphasis, parser.nestedEmphasisSpans(newSource, blocks: full.blocks)),
            ("link", resolved.state.nestedLinks, parser.nestedLinkSpans(newSource, blocks: full.blocks)),
        ]
        for (name, incremental, whole) in scans {
            if spanSignature(incremental) != spanSignature(whole) {
                return "Nested \(name) divergence \(label):\n  inc:  \(spanSignature(incremental))\n  full: \(spanSignature(whole))"
            }
        }
        return nil
    }

    /// Replicates `recordPendingSourceEdit`'s diversion logic: an edit that the
    /// container would send to a full reparse does not exercise the splice.
    func takesIncrementalPath(insert: String, at location: Int, base: String, multiLine: [NSRange]) -> Bool {
        let affectedRange = NSRange(location: location, length: 0)
        guard MarkdownSelectionRangeValidator.isValid(affectedRange, sourceLength: (base as NSString).length) else {
            return false
        }
        // Multi-line span guard (zero-length insertion variant).
        for range in multiLine {
            if NSLocationInRange(location, range) || location == NSMaxRange(range) { return false }
        }
        // Multi-line inserts force a full reparse.
        if MarkdownTextViewContainer.insertSpansMultipleLines(insert) { return false }
        return true
    }

    func multiLineSpanRanges(in source: String, prior: ParsedMarkdown) -> [NSRange] {
        let ns = source as NSString
        let nested = parser.nestedEmphasisSpans(source, blocks: prior.blocks)
            + parser.nestedLinkSpans(source, blocks: prior.blocks)
        var ranges: [NSRange] = []
        for span in prior.spans + nested {
            let range = span.sourceRange
            guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= ns.length else { continue }
            if ns.rangeOfCharacter(from: .newlines, range: range).location != NSNotFound {
                ranges.append(range)
            }
        }
        return ranges
    }

    private func signature(_ blocks: [MarkdownBlock]) -> String {
        MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks)
            .map { "\($0.kind)@\($0.sourceRange.location),\($0.sourceRange.length)" }
            .joined(separator: "|")
    }

    private func spanSignature(_ spans: [MarkdownSpan]) -> String {
        MarkdownReparseWindowPlanner.sourceOrderedSpans(spans)
            .map { span in
                let destination = span.linkDestinationRange.map { "@\($0.location),\($0.length)" } ?? ""
                return "\(span.kind)@\(span.sourceRange.location),\(span.sourceRange.length)\(destination)"
            }
            .joined(separator: "|")
    }

    private func escaped(_ s: String) -> String {
        s == "\n" ? "\\n" : "'\(s)'"
    }
}

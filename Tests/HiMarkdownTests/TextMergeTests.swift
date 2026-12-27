import MarkdownCore
import XCTest

final class TextMergeTests: XCTestCase {
    private let base = "# Trip\n\nFirst day.\n\nSecond day.\n\nThird day.\n"

    func testChangesToDifferentLinesComeTogether() {
        let ours = base.replacingOccurrences(of: "First day.", with: "First day by train.")
        let theirs = base.replacingOccurrences(of: "Third day.", with: "Third day.\n\nFourth day.")
        XCTAssertEqual(
            TextMerge.merge(base: base, ours: ours, theirs: theirs),
            "# Trip\n\nFirst day by train.\n\nSecond day.\n\nThird day.\n\nFourth day.\n"
        )
        XCTAssertEqual(
            TextMerge.merge(base: base, ours: theirs, theirs: ours), TextMerge.merge(
                base: base,
                ours: ours,
                theirs: theirs
            )
        )
    }

    func testSeveralChangesOnEachSideKeepTheirOrder() {
        let ours = base.replacingOccurrences(of: "# Trip", with: "# Our trip")
            .replacingOccurrences(of: "Second day.", with: "Second day at sea.")
        let theirs = base.replacingOccurrences(of: "First day.", with: "")
            .replacingOccurrences(of: "Third day.", with: "Last day.")
        XCTAssertEqual(
            TextMerge.merge(base: base, ours: ours, theirs: theirs),
            "# Our trip\n\n\n\nSecond day at sea.\n\nLast day.\n"
        )
    }

    /// Texts with few different lines, because several ways to compare them are right then.
    func testRandomChangesArriveCompletelyAndInEitherOrder() {
        var random = SystemRandomNumberGenerator()
        func edited(_ lines: [String]) -> [String] {
            var lines = lines
            for _ in 0..<Int.random(in: 0...3, using: &random) {
                let at = Int.random(in: 0...lines.count, using: &random)
                if Bool.random(using: &random), at < lines.count { lines.remove(at: at) }
                if Bool.random(using: &random) { lines.insert(["", "a", "b"].randomElement(using: &random)!, at: at) }
            }
            return lines
        }
        func text(_ lines: [String]) -> String { lines.map { $0 + "\n" }.joined() }
        for _ in 0..<5000 {
            let lines = (0..<Int.random(in: 0...9, using: &random)).map { _ in
                ["", "", "a", "b", "c"].randomElement(using: &random)!
            }
            let base = text(lines), ours = text(edited(lines)), theirs = text(edited(lines))
            XCTAssertEqual(
                TextMerge.merge(base: base, ours: base, theirs: theirs),
                theirs,
                "from \(base.debugDescription)"
            )
            XCTAssertEqual(TextMerge.merge(base: base, ours: ours, theirs: base), ours, "from \(base.debugDescription)")
            XCTAssertEqual(
                TextMerge.merge(base: base, ours: ours, theirs: theirs),
                TextMerge.merge(base: base, ours: theirs, theirs: ours),
                "\([base, ours, theirs])"
            )
        }
    }

    func testTheSameLinesNeedADecision() {
        let ours = base.replacingOccurrences(of: "Second day.", with: "Second day at sea.")
        let theirs = base.replacingOccurrences(of: "Second day.", with: "Second day inland.")
        XCTAssertNil(TextMerge.merge(base: base, ours: ours, theirs: theirs))
        XCTAssertNil(TextMerge.merge(base: base, ours: base + "Ours\n", theirs: base + "Theirs\n"), "both at the end")
        XCTAssertNil(
            TextMerge.merge(base: "a\nb\nc\n", ours: "a\n", theirs: "a\nb\nC\n"),
            "changed in one, gone in the other"
        )
    }

    func testAChangeOnOneSideOrTheSameOnBothNeedsNone() {
        let changed = base.replacingOccurrences(of: "Second", with: "Next")
        XCTAssertEqual(TextMerge.merge(base: base, ours: changed, theirs: base), changed)
        XCTAssertEqual(TextMerge.merge(base: base, ours: base, theirs: changed), changed)
        XCTAssertEqual(TextMerge.merge(base: base, ours: changed, theirs: changed), changed)
        XCTAssertEqual(TextMerge.merge(base: "", ours: "a", theirs: ""), "a")
        XCTAssertEqual(TextMerge.merge(base: base, ours: base, theirs: ""), "")
    }

    /// The two spellings of an accented letter are equal as text and different in the file.
    func testBytesAreComparedInsteadOfCharacters() {
        XCTAssertEqual(
            TextMerge.merge(base: "caf\u{E9}\n\nend", ours: "cafe\u{301}\n\nend", theirs: "caf\u{E9}\n\nend.")
                .map { Array($0.utf8) },
            Array("cafe\u{301}\n\nend.".utf8)
        )
    }

    func testLongTextsWithLittleInCommonAnswerQuickly() {
        let base = (0..<20000).map { "old \($0)\n" }.joined()
        let ours = (0..<20000).map { "new \($0)\n" }.joined()
        let start = ContinuousClock.now
        XCTAssertNil(TextMerge.merge(base: base, ours: ours, theirs: base + "end\n"))
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(5))
    }

    func testReplacementCoversOnlyTheLinesThatDiffer() throws {
        let old = "Eins\nZwei 👩🏽‍💻\nDrei\n", new = "Eins\nZwei 👩🏽\nund mehr\nDrei\n"
        let change = try XCTUnwrap(TextMerge.replacement(from: old, to: new))
        XCTAssertEqual((old as NSString).substring(with: change.range), "Zwei 👩🏽‍💻\n")
        XCTAssertEqual((old as NSString).replacingCharacters(in: change.range, with: change.text), new)
        XCTAssertNil(TextMerge.replacement(from: old, to: old))
        XCTAssertEqual(TextMerge.replacement(from: "", to: "a")?.text, "a")
    }

    func testReplacementsOfLinksLeaveTheRestAlone() {
        let old = "🧭 [a](a.md) one\r\n\r\ntwo [b](bread.md) and\nthree\n"
        let new = "🧭 [a](x/a.md) one\r\n\r\ntwo [b](x/é.md) and\nthree\n"
        let changes = TextMerge.replacements(from: old, to: new)
        XCTAssertEqual(changes.map(\.text), ["x/", "x/é"])
        for word in ["one", "two", "and", "three", "🧭", "[b]"] {
            XCTAssertEqual(
                TextMerge.selection((old as NSString).range(of: word), after: changes),
                (new as NSString).range(of: word), word
            )
        }
        let address = (old as NSString).range(of: "bread.md")
        XCTAssertEqual(
            TextMerge.selection(address, after: changes), (new as NSString).range(of: "x/é.md")
        )
        let name = NSRange(location: address.location - 2, length: 4)
        XCTAssertEqual(TextMerge.selection(name, after: changes).length, 0)
    }

    func testReplacementsMakeTheNewText() {
        var random = SystemRandomNumberGenerator()
        let parts = ["a", "b", "e\u{301}", "é", "👨‍👩‍👧", "🇩🇪", "\n", "\r\n", "\n\n", " ", "text"]
        for _ in 0..<2000 {
            func text() -> String {
                (0..<Int.random(in: 0...8, using: &random)).map { _ in parts.randomElement(using: &random)! }.joined()
            }
            let old = text() + text(), new = Bool.random()
                ? text() + text()
                : old.replacingOccurrences(of: "b", with: "")
            let changes = TextMerge.replacements(from: old, to: new)
            let result = NSMutableString(string: old)
            for change in changes.reversed() { result.replaceCharacters(in: change.range, with: change.text) }
            XCTAssertTrue(
                (result as String).utf16.elementsEqual(new.utf16),
                "\(old.debugDescription) \(new.debugDescription)"
            )
            XCTAssertTrue(zip(changes, changes.dropFirst()).allSatisfy { NSMaxRange($0.range) <= $1.range.location })
            for location in 0...old.utf16.count {
                let place = TextMerge.selection(
                    NSRange(location: location, length: old.utf16.count - location),
                    after: changes
                )
                XCTAssertTrue(place.location >= 0 && place.length >= 0 && NSMaxRange(place) <= new.utf16.count)
            }
        }
    }

    /// Any two edits either ask or keep every line that either side added.
    func testRandomEditsNeverDropALine() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            let lines = (0..<Int.random(in: 0...12, using: &random)).map { "line \($0)" }
            func edited(_ mark: String) -> [String] {
                var copy = lines
                for number in 0..<Int.random(in: 0...3, using: &random) {
                    let place = Int.random(in: 0...copy.count, using: &random)
                    if place < copy.count, Bool.random(using: &random) { copy.remove(at: place) }
                    else { copy.insert("\(mark) \(number)", at: min(place, copy.count)) }
                }
                return copy
            }
            let ours = edited("ours"), theirs = edited("theirs")
            func text(_ lines: [String]) -> String { lines.map { $0 + "\n" }.joined() }
            guard let merged = TextMerge.merge(base: text(lines), ours: text(ours), theirs: text(theirs))
            else { continue }
            let result = merged.split(separator: "\n").map(String.init)
            let expected = lines.filter { ours.contains($0) && theirs.contains($0) }
            XCTAssertEqual(result.filter { $0.hasPrefix("line") }, expected)
            XCTAssertEqual(result.filter { $0.hasPrefix("ours") }, ours.filter { $0.hasPrefix("ours") })
            XCTAssertEqual(result.filter { $0.hasPrefix("theirs") }, theirs.filter { $0.hasPrefix("theirs") })
        }
    }
}

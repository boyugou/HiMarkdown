import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceSearchTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/w/\(name)") }

    func testChangedNoteOnlySelectsTheOriginalPassage() throws {
        let old = "Date: Friday\r\nRoute:\theadland\r\nTime: 08:30"
        let hit = try XCTUnwrap(
            WorkspaceSearch.search(query: "headland", in: [(url("field.md"), old)]).first?.matches
                .first
        )
        let new = "天气 🌧️\n" + old
        XCTAssertEqual(hit.selection(in: old), (old as NSString).range(of: "headland"))
        XCTAssertEqual(hit.selection(in: new), (new as NSString).range(of: "headland"))
        XCTAssertNil(hit.selection(in: "Current note has no matching word."))
        XCTAssertNil(hit.selection(in: new + "\n" + new))
        XCTAssertNil(hit.selection(in: "New note"))
    }

    func testRelocationRespectsTheBoundariesOfTheMatchedLine() throws {
        let root = url("field.md")
        for (query, options) in [
            ("^cat$", WorkspaceSearchOptions(regex: true)),
            ("cat", WorkspaceSearchOptions(wholeWord: true))
        ] {
            let hit = try XCTUnwrap(WorkspaceSearch.search(
                query: query, in: [(root, "cat")], options: options
            ).first?.matches.first)
            XCTAssertNil(hit.selection(in: "caterpillar"))
            XCTAssertNil(hit.selection(in: "bobcat"))
            XCTAssertEqual(hit.selection(in: "犬\r\ncat\r\n"), NSRange(location: 3, length: 3))
        }
    }

    func testLongLookaheadCannotBeValidatedFromATruncatedPreview() throws {
        let note = "cat" + String(repeating: " ", count: 230) + "food"
        let hit = try XCTUnwrap(WorkspaceSearch.search(
            query: "cat(?= +food)", in: [(url("field.md"), note)], options: WorkspaceSearchOptions(regex: true)
        ).first?.matches.first)
        XCTAssertEqual(hit.selection(in: note), NSRange(location: 0, length: 3))
        XCTAssertNil(hit.selection(in: note.replacingOccurrences(of: "food", with: "nap")))
    }

    func testSearchNavigatesByWholeCharactersEvenWhenARegexMatchesEachScalar() throws {
        let emoji = "👩🏽‍💻"
        let contents = emoji + "e\u{301}"
        let matches = try XCTUnwrap(WorkspaceSearch.search(
            query: ".", in: [(url("field.md"), contents)], options: WorkspaceSearchOptions(regex: true)
        ).first?.matches)
        XCTAssertEqual(matches.map(\.documentRange), [
            NSRange(location: 0, length: emoji.utf16.count),
            NSRange(location: emoji.utf16.count, length: 2)
        ])
        for hit in matches {
            let range = try XCTUnwrap(hit.selection(in: contents))
            XCTAssertEqual(
                (contents as NSString).substring(with: range),
                (hit.lineText as NSString).substring(with: hit.range)
            )
        }
        let letter = try XCTUnwrap(
            WorkspaceSearch.search(query: "e", in: [(url("field.md"), "e")]).first?.matches
                .first
        )
        XCTAssertNil(letter.selection(in: "e\u{301}"))
    }

    func testLongMatchIsNotVerifiedByItsPreviewAlone() throws {
        let body = String(repeating: "a", count: 275)
        let hit = try XCTUnwrap(WorkspaceSearch.search(query: body, in: [(url("field.md"), body)]).first?.matches.first)
        XCTAssertEqual(hit.selection(in: body), hit.documentRange)
        XCTAssertNil(hit.selection(in: body.dropLast() + "b"))
    }

    func testResultsBecomeInactiveWhenTheQueryChangesOrIsCleared() {
        let request = WorkspaceSearchRequest(query: "beta", options: .default)
        let results = WorkspaceSearch.search(query: request.query, in: [(url("a.md"), "alpha beta")])
        let finished = WorkspaceSearchPresentation.finished(request, results)

        XCTAssertEqual(finished.forRequest(request), finished)
        XCTAssertEqual(finished.forRequest(.init(query: "alpha", options: .default)), .idle)
        XCTAssertEqual(finished.forRequest(.init(query: "", options: .default)), .idle)
    }

    func testSearchStateBelongsToTheSubmittedMatchingOptions() {
        let original = WorkspaceSearchRequest(query: "beta", options: .default)
        let wholeWord = WorkspaceSearchRequest(query: "beta", options: .init(wholeWord: true))
        XCTAssertEqual(WorkspaceSearchPresentation.searching(original).forRequest(wholeWord), .idle)
        XCTAssertEqual(WorkspaceSearchPresentation.finished(original, []).forRequest(wholeWord), .idle)
        XCTAssertEqual(
            WorkspaceSearchPresentation.finished(wholeWord, []).forRequest(wholeWord),
            .finished(wholeWord, [])
        )
    }

    func testCancelledSearchDoesNotReturnMatches() async {
        let file = url("a.md")
        let worker = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return WorkspaceSearch.search(query: "beta", in: [(file, "alpha beta")])
        }
        let results = await worker.value
        XCTAssertTrue(results.isEmpty)
    }

    func testFindsMatchesWithLineNumbersAndRanges() {
        let contents = [(url: url("a.md"), text: "alpha\nbeta gamma beta\ndelta")]
        let results = WorkspaceSearch.search(query: "beta", in: contents)
        XCTAssertEqual(results.count, 1)
        let matches = results[0].matches
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual(matches[0].lineNumber, 2)
        XCTAssertEqual(matches[0].range, NSRange(location: 0, length: 4))
        XCTAssertEqual(matches[1].range, NSRange(location: 11, length: 4))
    }

    func testExcerptsKeepDistantHitsVisibleAndNavigateToOriginalOffsets() throws {
        let start = "Intro 🌕\r\n"
        let prefix = String(repeating: "潮汐观测记录", count: 35) + "👩🏽‍🔬" + String(repeating: "水", count: 20)
        let first = start + prefix
        let second = first + "Lagoon" + String(repeating: " near the coast", count: 30)
        let text = second + "lagoon at sunset"
        let found = WorkspaceSearch.search(query: "lagoon", in: [(url("a.md"), text)])
        let matches = try XCTUnwrap(found.first?.matches)
        XCTAssertEqual(matches.map(\.lineNumber), [2, 2])
        XCTAssertEqual(matches.map(\.documentRange.location), [first.utf16.count, second.utf16.count])
        for hit in matches {
            let highlight = try XCTUnwrap(Range(hit.range, in: hit.lineText))
            let original = try XCTUnwrap(Range(hit.documentRange, in: text))
            XCTAssertEqual(hit.lineText[highlight], text[original])
            XCTAssertLessThan(hit.range.location, 35)
            XCTAssertLessThan(hit.lineText.utf16.count, 160)
            XCTAssertFalse(hit.lineText.contains("�"))
        }
        XCTAssertTrue(matches[0].lineText.hasPrefix("…👩🏽‍🔬"))
        XCTAssertTrue(matches[1].lineText.hasSuffix("at sunset"))
    }

    func testSearchIndentationAndLongRegexOnlyAffectThePreview() throws {
        let indent = "\t\t\t  \t\t"
        let body = String(repeating: "rolling hills ", count: 70)
        let result = WorkspaceSearch.search(
            query: "rolling.*", in: [(url("a.md"), indent + body)], options: .init(regex: true)
        )
        let hit = try XCTUnwrap(result.first?.matches.first)
        XCTAssertEqual(hit.documentRange, NSRange(location: indent.utf16.count, length: body.utf16.count))
        XCTAssertTrue(hit.lineText.hasPrefix("rolling hills"))
        XCTAssertTrue(hit.lineText.hasSuffix("…"))
        let highlight = try XCTUnwrap(Range(hit.range, in: hit.lineText))
        XCTAssertEqual(hit.lineText[highlight], hit.lineText.dropLast())
    }

    func testRegexLimitFallsInsideALineAndSkipsZeroLengthMatches() throws {
        let total = WorkspaceSearch.matchLimit
        let body = String(repeating: "1.", count: total * 5)
        let results = WorkspaceSearch.search(
            query: "[0-9]|(?=\\.)", in: [(url("a.md"), "0"), (url("b.md"), body)], options: .init(regex: true)
        )
        let last = try XCTUnwrap(results.last?.matches)
        XCTAssertEqual(last.count, total - 1)
        XCTAssertEqual(last.last?.documentRange, NSRange(location: (total - 2) * 2, length: 1))
    }

    func testSameNameResultsCarryDistinctWorkspacePaths() {
        let folders = ["North", "South"]
        let contents = folders.map { (url("\($0)/Reports/Detail note.md"), "Same tide observation") }
        let results = WorkspaceSearch.search(query: "tide", in: contents)
        let root = URL(fileURLWithPath: "/w")

        XCTAssertEqual(results.map(\.fileURL), contents.map { $0.0 })
        XCTAssertEqual(results.map { WorkspaceFolderTree.displayPath(for: $0.fileURL, workspaceRoot: root) }, [
            "North/Reports/Detail note.md",
            "South/Reports/Detail note.md",
        ])
    }

    func testDocumentRangeIsAbsoluteOffset() {
        // "alpha\n" = 6 chars; "beta..." starts at offset 6; second "beta" at 6+11.
        let results = WorkspaceSearch.search(query: "beta", in: [(url("a.md"), "alpha\nbeta gamma beta\ndelta")])
        let matches = results[0].matches
        XCTAssertEqual(matches[0].documentRange, NSRange(location: 6, length: 4))
        XCTAssertEqual(matches[1].documentRange, NSRange(location: 17, length: 4))
    }

    func testDocumentRangeAccountsForCRLFLineEndings() throws {
        // `.byLines` splits on the CRLF, so "beta" is the second line. Its absolute
        // documentRange (used to scroll the editor to the hit) must land on the real
        // file offset: "alpha\r\n" = 7 UTF-16 units, so "beta" begins at offset 7.
        let results = WorkspaceSearch.search(query: "beta", in: [(url("a.md"), "alpha\r\nbeta gamma")])
        let match = try XCTUnwrap(results.first?.matches.first)
        XCTAssertEqual(match.lineNumber, 2)
        XCTAssertEqual(match.range, NSRange(location: 0, length: 4))
        XCTAssertEqual(match.documentRange, NSRange(location: 7, length: 4))
    }

    func testCROnlyFileSplitsIntoRealLines() throws {
        // A bare-CR file must split into real lines (not collapse to one), so a hit
        // on the second line reports line 2. "alpha\r" = 6 UTF-16 units.
        let results = WorkspaceSearch.search(query: "beta", in: [(url("a.md"), "alpha\rbeta gamma")])
        let match = try XCTUnwrap(results.first?.matches.first)
        XCTAssertEqual(match.lineNumber, 2)
        XCTAssertEqual(match.range, NSRange(location: 0, length: 4))
        XCTAssertEqual(match.documentRange, NSRange(location: 6, length: 4))
    }

    func testCaseInsensitive() {
        let results = WorkspaceSearch.search(query: "HELLO", in: [(url("a.md"), "say hello there")])
        XCTAssertEqual(results.first?.matches.first?.lineNumber, 1)
    }

    func testEmptyQueryReturnsNothing() {
        XCTAssertTrue(WorkspaceSearch.search(query: "  ", in: [(url("a.md"), "anything")]).isEmpty)
    }

    func testGroupsResultsPerFileAndSkipsNonMatching() {
        let contents = [
            (url("a.md"), "needle here"),
            (url("b.md"), "nothing relevant"),
            (url("c.md"), "another needle and needle"),
        ]
        let results = WorkspaceSearch.search(query: "needle", in: contents)
        XCTAssertEqual(results.map(\.fileURL.lastPathComponent), ["a.md", "c.md"])
        XCTAssertEqual(results[1].matches.count, 2)
    }

    func testRespectsMatchLimit() {
        let manyLines = Array(repeating: "x", count: 600).joined(separator: "\n")
        let results = WorkspaceSearch.search(query: "x", in: [(url("a.md"), manyLines)])
        let total = results.reduce(0) { $0 + $1.matches.count }
        XCTAssertEqual(total, WorkspaceSearch.matchLimit)
    }

    func testNoMatchYieldsEmpty() {
        XCTAssertTrue(WorkspaceSearch.search(query: "zzz", in: [(url("a.md"), "abc")]).isEmpty)
    }

    // MARK: - Match options

    func testCaseSensitiveDistinguishesCase() {
        let contents = [(url("a.md"), "Hello hello HELLO")]
        let sensitive = WorkspaceSearch.search(
            query: "hello", in: contents, options: WorkspaceSearchOptions(caseSensitive: true)
        )
        XCTAssertEqual(sensitive.first?.matches.count, 1, "only the exact-case 'hello' matches")
        XCTAssertEqual(sensitive.first?.matches.first?.range, NSRange(location: 6, length: 5))

        let insensitive = WorkspaceSearch.search(query: "hello", in: contents)
        XCTAssertEqual(insensitive.first?.matches.count, 3)
    }

    func testWholeWordExcludesSubstrings() {
        let contents = [(url("a.md"), "cat category scatter cat")]
        let wholeWord = WorkspaceSearch.search(
            query: "cat", in: contents, options: WorkspaceSearchOptions(wholeWord: true)
        )
        // "category" and "scatter" contain "cat" but are not the whole word.
        XCTAssertEqual(wholeWord.first?.matches.count, 2)
        XCTAssertEqual(wholeWord.first?.matches.map(\.range.location), [0, 21])
    }

    func testWholeWordMatchesQueriesWithNonWordEdgeCharacters() {
        // A query whose first or last character is a non-word character (the
        // common case for code search: `c++`, `@name`, `.env`, `C#`) must still
        // match — `\b...\b` could never find these because a `+`/`@`/`.` next to a
        // space is no word boundary.
        func match(_ query: String, _ text: String) -> NSRange? {
            WorkspaceSearch.search(
                query: query,
                in: [(url("a.md"), text)],
                options: WorkspaceSearchOptions(wholeWord: true)
            )
            .first?.matches.first?.range
        }
        XCTAssertEqual(match("c++", "use c++ here"), NSRange(location: 4, length: 3))
        XCTAssertEqual(match("@name", "hi @name there"), NSRange(location: 3, length: 5))
        XCTAssertEqual(match(".env", "the .env file"), NSRange(location: 4, length: 4))
        XCTAssertEqual(match("C#", "a C# app"), NSRange(location: 2, length: 2))
        // The whole-word constraint still holds where it should: a word-char-edged
        // query is still excluded when embedded inside a larger word.
        XCTAssertNil(match("name", "username here")) // "name" inside "username"
    }

    func testRegexMatchesPattern() {
        let contents = [(url("a.md"), "id-12 id-7 idx id-999")]
        let results = WorkspaceSearch.search(
            query: "id-[0-9]+", in: contents, options: WorkspaceSearchOptions(regex: true)
        )
        XCTAssertEqual(results.first?.matches.count, 3)
        XCTAssertEqual(results.first?.matches.map(\.range.length), [5, 4, 6])
    }

    func testRegexIsCaseInsensitiveByDefaultAndRespectsCaseSensitiveOption() {
        let contents = [(url("a.md"), "Foo foo")]
        let insensitive = WorkspaceSearch.search(
            query: "foo", in: contents, options: WorkspaceSearchOptions(regex: true)
        )
        XCTAssertEqual(insensitive.first?.matches.count, 2)

        let sensitive = WorkspaceSearch.search(
            query: "foo", in: contents, options: WorkspaceSearchOptions(caseSensitive: true, regex: true)
        )
        XCTAssertEqual(sensitive.first?.matches.count, 1)
    }

    func testInvalidRegexYieldsNoMatchesAndReportsInvalid() {
        let options = WorkspaceSearchOptions(regex: true)
        XCTAssertFalse(WorkspaceSearch.isValidQuery("a(b", options: options))
        XCTAssertTrue(
            WorkspaceSearch.search(query: "a(b", in: [(url("a.md"), "a(b literal")], options: options)
                .isEmpty
        )
        // A literal query is always valid, even with regex metacharacters.
        XCTAssertTrue(WorkspaceSearch.isValidQuery("a(b", options: .default))
    }

    func testRegexQueryKeepsSignificantWhitespace() {
        // A trailing-space pattern is meaningful in regex mode and must not be trimmed away.
        let results = WorkspaceSearch.search(
            query: "end +", in: [(url("a.md"), "the end   here")], options: WorkspaceSearchOptions(regex: true)
        )
        XCTAssertEqual(results.first?.matches.count, 1)
    }

    // MARK: - Off-main input-bundle search

    func testInputSearchReadsFilesFromDisk() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("a.md")
        try "alpha\nbeta gamma beta\ndelta".write(to: fileURL, atomically: true, encoding: .utf8)

        let input = WorkspaceSearchInput(accessURL: root, files: [fileURL], openTexts: [:])
        let results = WorkspaceSearch.search(query: "beta", input: input)

        // Identical to reading on-disk text and calling search(query:in:).
        let direct = WorkspaceSearch.search(query: "beta", in: [(fileURL, "alpha\nbeta gamma beta\ndelta")])
        XCTAssertEqual(results, direct)
        XCTAssertEqual(results.first?.matches.count, 2)
    }

    func testInputSearchSubstitutesOpenDocumentText() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("a.md")
        try "stale needle on disk".write(to: fileURL, atomically: true, encoding: .utf8)

        // The in-memory (unsaved) text is searched instead of the disk bytes.
        let openTexts = [fileURL.standardizedFileURL.path: "fresh needle unsaved\nsecond needle"]
        let input = WorkspaceSearchInput(accessURL: root, files: [fileURL], openTexts: openTexts)
        let results = WorkspaceSearch.search(query: "needle", input: input)

        XCTAssertEqual(results.first?.matches.count, 2, "open-document override is searched, not the single disk hit")
        XCTAssertEqual(results.first?.matches.first?.lineText, "fresh needle unsaved")
    }

    func testInputSearchSkipsUnreadableFiles() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let present = root.appendingPathComponent("a.md")
        try "found here".write(to: present, atomically: true, encoding: .utf8)
        let missing = root.appendingPathComponent("ghost.md")

        let input = WorkspaceSearchInput(accessURL: root, files: [missing, present], openTexts: [:])
        let results = WorkspaceSearch.search(query: "found", input: input)
        XCTAssertEqual(results.map(\.fileURL.lastPathComponent), ["a.md"])
    }

    func testInputSearchSearchesOpenDocumentEvenWhenDiskCopyIsUnreadable() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        // A document open with unsaved edits whose on-disk copy is missing (or
        // would fail the size/encoding read filters) must still be searched via
        // its in-memory text, not silently dropped from the results.
        let openOnly = root.appendingPathComponent("unsaved.md")
        let openTexts = [openOnly.standardizedFileURL.path: "needle in the unsaved buffer\nsecond needle"]
        let input = WorkspaceSearchInput(accessURL: root, files: [openOnly], openTexts: openTexts)

        let results = WorkspaceSearch.search(query: "needle", input: input)

        XCTAssertEqual(results.first?.fileURL.lastPathComponent, "unsaved.md")
        XCTAssertEqual(results.first?.matches.count, 2)
    }

    private func makeTempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

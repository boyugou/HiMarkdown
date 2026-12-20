import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Property sweep for outline section reorder (move heading + its whole subtree
/// among siblings). Invariants:
/// 1. Content preservation: a move only reorders — the multiset of non-blank
///    lines is unchanged (no heading or body line dropped, duplicated, or
///    altered). Blank-line spacing may be normalized, so blanks are excluded.
/// 2. Round-trip: for documents whose sibling sections are already separated by
///    a single blank line (the normalized form the reorder emits), moving a
///    section down then back up restores the document exactly.
final class MarkdownOutlineReorderPropertyTests: XCTestCase {
    private func applyReorder(
        _ text: String,
        at location: Int,
        _ move: MarkdownSectionMove
    ) -> (text: String, location: Int)? {
        guard let edit = MarkdownOutlineReorder.edit(in: text, headingAt: location, move: move) else { return nil }
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: edit.range, with: edit.replacement)
        return (mutable as String, edit.movedHeadingLocation)
    }

    private func headingLocations(in text: String) -> [Int] {
        MarkdownOutline.items(for: text).map { $0.sourceRange.location }
    }

    /// Sections separated by exactly one blank line (reorder's normalized form).
    private let normalizedDocuments: [String] = [
        "# A\n\n# B\n\n# C\n",
        "## A\nbody a\n\n## B\nbody b\n\n## C\nbody c\n",
        "# A\n\n## A1\n\n## A2\n\n# B\n",                       // subtree under A
        "# One\ntext\n\n# Two\nmore text\nand more\n\n# Three\n",
    ]

    private let arbitraryDocuments: [String] = [
        "# A\n# B\n# C\n",                                       // no blank separators
        "## A\nbody\n## B\nbody\n",
        "# A\n\n\n# B\n",                                        // extra blanks
        "# Top\n\n## Child\ndeep body\n\n## Child2\n\n# Next\n",
        "Intro paragraph.\n\n# A\nbody\n\n# B\nbody\n",          // preamble before first heading
    ]

    func testReorderPreservesNonBlankLineMultiset() {
        for doc in normalizedDocuments + arbitraryDocuments {
            for location in headingLocations(in: doc) {
                for move in [MarkdownSectionMove.up, .down] {
                    guard let moved = applyReorder(doc, at: location, move) else { continue }
                    XCTAssertEqual(
                        nonBlankLines(moved.text), nonBlankLines(doc),
                        "\(move) at \(location) changed content for \(doc.debugDescription)"
                    )
                }
            }
        }
    }

    func testDownThenUpRestoresNormalizedDocuments() {
        for doc in normalizedDocuments {
            for location in headingLocations(in: doc) {
                guard let down = applyReorder(doc, at: location, .down) else { continue }
                guard let up = applyReorder(down.text, at: down.location, .up) else {
                    XCTFail("down succeeded but up failed for \(doc.debugDescription) at \(location)")
                    continue
                }
                XCTAssertEqual(up.text, doc, "down-then-up != identity for \(doc.debugDescription) at \(location)")
            }
        }
    }

    private func nonBlankLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted()
    }
}

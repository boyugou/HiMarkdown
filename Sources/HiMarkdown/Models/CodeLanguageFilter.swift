import EditorKit
import Foundation

/// Ranking for the code-block language picker's type-to-filter list, kept free
/// of UI so the ordering is unit-tested without presenting the popover.
enum CodeLanguageFilter {
    struct Candidate: Identifiable, Equatable {
        /// The fence info string this row writes; empty selects a plain block.
        let language: String
        /// The row's display title.
        let title: String

        var id: String { language.isEmpty ? "\u{0}plain" : language }
        var isPlain: Bool { language.isEmpty }
    }

    /// Query tokens that surface the "Plain (no language)" row.
    private static let plainSynonyms = ["plain", "none", "no language", "text", "plaintext"]

    /// Ranked candidates for `query`.
    ///
    /// An empty query lists Plain, then `popular` in its given order, then the
    /// remaining languages alphabetically. A non-empty query keeps languages
    /// whose token contains it, ranked exact → prefix → substring with popular
    /// languages boosted within each tier (ties keep the popular-first / alpha
    /// order). Plain appears for a non-empty query only when it prefixes a
    /// plain/none/text synonym.
    static func candidates(
        query: String,
        all: [String],
        popular: [String],
        plainTitle: String
    ) -> [Candidate] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let plain = Candidate(language: "", title: plainTitle)

        let popularKeys = Set(popular.map { $0.lowercased() })
        let rest = all.filter { !popularKeys.contains($0.lowercased()) }.sorted()
        let ordered = popular + rest

        if q.isEmpty {
            return [plain] + ordered.map { Candidate(language: $0, title: $0) }
        }

        func rank(_ language: String) -> Int? {
            let key = language.lowercased()
            let popularBoost = popularKeys.contains(key) ? 0 : 1
            if key == q { return 0 + popularBoost }
            if key.hasPrefix(q) { return 2 + popularBoost }
            if key.contains(q) { return 4 + popularBoost }
            return nil
        }

        let matched = ordered.enumerated().compactMap { offset, language -> (Candidate, Int, Int)? in
            guard let rank = rank(language) else { return nil }
            return (Candidate(language: language, title: language), rank, offset)
        }
        let sorted = matched.sorted { lhs, rhs in
            lhs.1 != rhs.1 ? lhs.1 < rhs.1 : lhs.2 < rhs.2
        }.map(\.0)

        let plainRows = plainSynonyms.contains { $0.hasPrefix(q) } ? [plain] : []
        return plainRows + sorted
    }

    /// The row that is highlighted before the person moves or types: the block's
    /// own language while the whole list shows, so that Return changes nothing,
    /// and the best match while filtering.
    static func initialSelection(in candidates: [Candidate], query: String, current: String?) -> Int {
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }
        return candidates.firstIndex { isCurrent($0, language: current) } ?? 0
    }

    static func isCurrent(_ candidate: Candidate, language: String?) -> Bool {
        let key = (language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if candidate.isPlain {
            return key.isEmpty || key == CodeFenceLanguageCompletion.explicitPlainTextLanguage
        }
        return candidate.language.lowercased() == key
    }

    /// `all` with the block's own language added when the highlighter does not
    /// know it, so that the list can always show what is set.
    static func languages(_ all: [String], including current: String?) -> [String] {
        let name = (current ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = name.lowercased()
        guard !key.isEmpty, key != CodeFenceLanguageCompletion.explicitPlainTextLanguage,
              !all.contains(where: { $0.lowercased() == key }) else { return all }
        return all + [name]
    }
}

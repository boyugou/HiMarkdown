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
}

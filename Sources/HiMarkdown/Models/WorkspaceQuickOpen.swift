import Foundation

/// Fuzzy file matching for the workspace Quick Open palette (⇧⌘P).
///
/// Flattens the folder tree to its files and ranks them against a query by a
/// subsequence fuzzy match on the file name, with bonuses for matches at word
/// boundaries and for consecutive runs, so typing `rdme` surfaces `README.md`
/// ahead of incidental matches. Pure logic over `WorkspaceFileNode`, so the
/// matching and ranking are unit-testable.
enum WorkspaceQuickOpen {
    enum SectionKind: Equatable, Sendable {
        case recent
        case folder

        var titleKey: String {
            switch self {
            case .recent:
                return "Recent"
            case .folder:
                return "Folder"
            }
        }
    }

    struct Section: Equatable, Identifiable, Sendable {
        let kind: SectionKind
        let files: [WorkspaceFileNode]

        var id: SectionKind { kind }
    }

    /// All file (non-directory) nodes anywhere in `nodes`, depth-first.
    static func flattenFiles(_ nodes: [WorkspaceFileNode]) -> [WorkspaceFileNode] {
        var result: [WorkspaceFileNode] = []
        for node in nodes {
            if node.isDirectory {
                result.append(contentsOf: flattenFiles(node.children ?? []))
            } else {
                result.append(node)
            }
        }
        return result
    }

    /// Files matching `query`, best first. An empty query returns every file
    /// sorted by name. Matching is case-insensitive on the file name first, then
    /// the displayed path as a fallback so folder-qualified searches like `agents`
    /// can find `research/agents/notes.md`. Ties break by shorter name then
    /// alphabetical order.
    static func rank(files: [WorkspaceFileNode], query: String, root: URL? = nil) -> [WorkspaceFileNode] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return WorkspaceFolderTree.sorted(files, by: .nameAscending)
        }
        // Ancestors outside the workspace are not visible in the palette.
        // Including them can make every note match a query like "work".
        let prefix = trimmed.hasPrefix("/") ? nil : root.map { $0.path == "/" ? "/" : $0.path + "/" }
        let characters = Array(trimmed.lowercased())
        var scored: [(node: WorkspaceFileNode, score: Int)] = []
        for file in files {
            if Task.isCancelled { return [] }
            guard let score = bestFuzzyScore(query: characters, file: file, folderPrefix: prefix) else { continue }
            scored.append((file, score))
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.node.name.count != rhs.node.name.count { return lhs.node.name.count < rhs.node.name.count }
            return lhs.node.name.localizedStandardCompare(rhs.node.name) == .orderedAscending
        }.map(\.node)
    }

    static let displayLimit = 50

    struct Folder: Equatable, Sendable {
        let files: [WorkspaceFileNode]
        let recentPaths: [String]
        var root: URL?

        // The sidebar refreshes dates after an autosave. Nothing displayed
        // or ranked here depends on them. Keep the current keyboard choice.
        static func == (lhs: Self, rhs: Self) -> Bool {
            guard lhs.root == rhs.root, lhs.recentPaths == rhs.recentPaths else { return false }
            return lhs.files == rhs.files || lhs.files.elementsEqual(rhs.files) {
                $0.url == $1.url && $0.name == $1.name
            }
        }
    }

    /// Resolve aliases once for a folder snapshot. Moving the selection and
    /// typing another letter never need to touch the file system.
    struct Index: Sendable {
        let folder: Folder
        private let recentOrder: [URL: Int]

        init(_ folder: Folder) {
            self.folder = folder
            var order: [URL: Int] = [:]
            if !folder.recentPaths.isEmpty {
                var positions: [String: Int] = [:]
                for (i, path) in folder.recentPaths.enumerated() {
                    if positions[path] == nil { positions[path] = i }
                }
                for file in folder.files {
                    if Task.isCancelled { break }
                    if let position = positions[normalizedPath(file.url)] { order[file.url] = position }
                }
            }
            recentOrder = order
        }

        /// Keep the best-ranked spelling of each recent file, in recent
        /// order. The two groups share the palette's display limit.
        func sections(query: String, limit: Int = displayLimit) -> [Section] {
            guard limit > 0, !Task.isCancelled else { return [] }
            var recent: [Int: WorkspaceFileNode] = [:]
            var rest: [WorkspaceFileNode] = []
            for file in rank(files: folder.files, query: query, root: folder.root) {
                if let position = recentOrder[file.url] {
                    if recent[position] == nil { recent[position] = file }
                } else if rest.count < limit {
                    rest.append(file)
                }
                if recent.count == recentOrder.count, rest.count + recent.count >= limit { break }
            }
            let first = recent.keys.sorted().prefix(limit).compactMap { recent[$0] }
            var sections: [Section] = []
            if !first.isEmpty { sections.append(Section(kind: .recent, files: first)) }
            if first.count < limit, !rest.isEmpty {
                sections.append(Section(kind: .folder, files: Array(rest.prefix(limit - first.count))))
            }
            return sections
        }
    }

    private static func bestFuzzyScore(query: [Character], file: WorkspaceFileNode, folderPrefix: String?) -> Int? {
        let nameScore = fuzzyScore(queryChars: query, candidate: file.name)
        let path = file.url.path
        let candidate = folderPrefix.flatMap { path.hasPrefix($0) ? String(path.dropFirst($0.count)) : nil } ?? path
        if candidate == file.name { return nameScore.map { $0 + 20 } }
        let pathScore = fuzzyScore(queryChars: query, candidate: candidate)
        switch (nameScore, pathScore) {
        case let (name?, path?):
            return max(name + 20, path)
        case let (name?, nil):
            return name + 20
        case let (nil, path?):
            return path
        case (nil, nil):
            return nil
        }
    }

    private static func normalizedPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Best-alignment subsequence fuzzy score, or `nil` when `query` is not a
    /// subsequence of `candidate` (case-insensitive). Higher is better: each
    /// matched character scores 1, a match immediately after the previous match
    /// adds a consecutive-run bonus (+3), and a match at a word boundary (start,
    /// or after a separator) adds a boundary bonus (+5).
    ///
    /// Unlike a single left-to-right greedy pass — which consumes each query
    /// character at its first occurrence and can miss a later contiguous run —
    /// this evaluates every monotone alignment via dynamic programming and
    /// returns the maximum, so a candidate that literally contains the query
    /// (e.g. `tests` for `test`) scores above an incidental scatter match.
    /// Candidates are short file names/paths, so O(query × candidate) is cheap.
    static func fuzzyScore(query: String, candidate: String) -> Int? {
        fuzzyScore(queryChars: Array(query.lowercased()), candidate: candidate)
    }

    private static let separators: Set<Character> = [" ", "-", "_", ".", "/"]

    private static func fuzzyScore(queryChars: [Character], candidate: String) -> Int? {
        let candidateChars = Array(candidate.lowercased())
        let n = queryChars.count
        guard n > 0 else { return 0 }
        let m = candidateChars.count
        guard m >= n else { return nil }

        let negInf = Int.min / 2

        // Rolling DP over candidate positions. For the candidate prefix length i:
        //   best[j]  = best score matching the first j query chars (j-th matched
        //              anywhere in the prefix), and
        //   match[j] = best score where the j-th query char matched at the LAST
        //              prefix position (needed for the consecutive-run bonus).
        var best = Array(repeating: negInf, count: n + 1)
        best[0] = 0
        var match = Array(repeating: negInf, count: n + 1)

        // Walk the query backwards so both predecessors still refer to
        // the previous candidate character. Reuse the two rows in place.
        for i in 1...m {
            let atBoundary = i == 1 || separators.contains(candidateChars[i - 2])
            let bonus = atBoundary ? 6 : 1
            var j = min(i, n)
            while j > 0 {
                let consecutive = match[j - 1] == negInf ? negInf : match[j - 1] + 3
                let prior = max(consecutive, best[j - 1])
                if prior != negInf, candidateChars[i - 1] == queryChars[j - 1] {
                    match[j] = prior + bonus
                    best[j] = max(best[j], match[j])
                } else {
                    match[j] = negInf
                }
                j -= 1
            }
        }
        return best[n] == negInf ? nil : best[n]
    }
}

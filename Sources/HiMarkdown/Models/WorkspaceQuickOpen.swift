import Foundation

/// Fuzzy file matching for the workspace Quick Open palette (⌘P).
///
/// Flattens the folder tree to its files and ranks them against a query by a
/// subsequence fuzzy match on the file name, with bonuses for matches at word
/// boundaries and for consecutive runs, so typing `rdme` surfaces `README.md`
/// ahead of incidental matches. Pure logic over `WorkspaceFileNode`, so the
/// matching and ranking are unit-testable.
enum WorkspaceQuickOpen {
    enum SectionKind: Equatable {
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

    struct Section: Equatable, Identifiable {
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
    /// the full path as a fallback so folder-qualified searches like `agents`
    /// can find `research/agents/notes.md`. Ties break by shorter name then
    /// alphabetical order.
    static func rank(files: [WorkspaceFileNode], query: String) -> [WorkspaceFileNode] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return files.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        let scored = files.compactMap { file -> (node: WorkspaceFileNode, score: Int)? in
            guard let score = bestFuzzyScore(query: trimmed, file: file) else { return nil }
            return (file, score)
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.node.name.count != rhs.node.name.count { return lhs.node.name.count < rhs.node.name.count }
            return lhs.node.name.localizedCaseInsensitiveCompare(rhs.node.name) == .orderedAscending
        }.map(\.node)
    }

    /// Ranked Quick Open sections. Recent workspace files are promoted into
    /// their own group, preserving recent-document order, while the remaining
    /// matches stay in the ordinary folder group.
    static func sections(files: [WorkspaceFileNode], query: String, recentURLs: [URL]) -> [Section] {
        let ranked = rank(files: files, query: query)
        guard !ranked.isEmpty else { return [] }

        // Merge on duplicate resolved paths instead of trapping: the folder tree
        // follows symlinks, so two distinct nodes (e.g. sibling symlinks to one
        // target, or a directory symlink re-entering the tree) can resolve to the
        // same real path. Keep the first (best-ranked) node for that path.
        let rankedByPath = Dictionary(ranked.map { (normalizedPath($0.url), $0) }, uniquingKeysWith: { first, _ in first })
        var recentFiles: [WorkspaceFileNode] = []
        var recentPaths: Set<String> = []
        for url in recentURLs {
            let path = normalizedPath(url)
            guard let file = rankedByPath[path], !recentPaths.contains(path) else { continue }
            recentFiles.append(file)
            recentPaths.insert(path)
        }

        let folderFiles = ranked.filter { !recentPaths.contains(normalizedPath($0.url)) }
        var sections: [Section] = []
        if !recentFiles.isEmpty {
            sections.append(Section(kind: .recent, files: recentFiles))
        }
        if !folderFiles.isEmpty {
            sections.append(Section(kind: .folder, files: folderFiles))
        }
        return sections
    }

    private static func bestFuzzyScore(query: String, file: WorkspaceFileNode) -> Int? {
        let nameScore = fuzzyScore(query: query, candidate: file.name)
        let pathScore = fuzzyScore(query: query, candidate: file.url.path)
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

    /// Display path for a Quick Open row. Prefer a path relative to the open
    /// workspace so deep duplicate names are distinguishable without exposing a
    /// noisy absolute filesystem path.
    static func displayPath(for file: WorkspaceFileNode, workspaceRoot: URL?) -> String {
        if let relative = relativePath(for: file.url, under: workspaceRoot), !relative.isEmpty {
            return relative
        }

        let parentName = file.url.deletingLastPathComponent().lastPathComponent
        guard !parentName.isEmpty else { return file.name }
        return "\(parentName)/\(file.name)"
    }

    private static func relativePath(for fileURL: URL, under workspaceRoot: URL?) -> String? {
        guard let workspaceRoot else { return nil }
        let fileComponents = fileURL.standardizedFileURL.pathComponents
        let rootComponents = workspaceRoot.standardizedFileURL.pathComponents
        guard fileComponents.count > rootComponents.count,
              Array(fileComponents.prefix(rootComponents.count)) == rootComponents else {
            return nil
        }

        return fileComponents.dropFirst(rootComponents.count).joined(separator: "/")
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
        let queryChars = Array(query.lowercased())
        let candidateChars = Array(candidate.lowercased())
        let n = queryChars.count
        guard n > 0 else { return 0 }
        let m = candidateChars.count
        guard m >= n else { return nil }

        let separators: Set<Character> = [" ", "-", "_", ".", "/"]
        let negInf = Int.min / 2

        // Rolling DP over candidate positions. For the candidate prefix length i:
        //   best[j]  = best score matching the first j query chars (j-th matched
        //              anywhere in the prefix), and
        //   match[j] = best score where the j-th query char matched at the LAST
        //              prefix position (needed for the consecutive-run bonus).
        var best = Array(repeating: negInf, count: n + 1)
        best[0] = 0
        var match = Array(repeating: negInf, count: n + 1)

        for i in 1...m {
            var bestCur = Array(repeating: negInf, count: n + 1)
            var matchCur = Array(repeating: negInf, count: n + 1)
            bestCur[0] = 0
            let atBoundary = i - 1 == 0 || separators.contains(candidateChars[i - 2])
            let boundaryBonus = atBoundary ? 5 : 0
            for j in 1...min(i, n) where candidateChars[i - 1] == queryChars[j - 1] {
                let consecutive = match[j - 1] == negInf ? negInf : match[j - 1] + 3
                let prior = Swift.max(consecutive, best[j - 1])
                if prior != negInf {
                    matchCur[j] = prior + 1 + boundaryBonus
                }
            }
            for j in 1...n {
                bestCur[j] = Swift.max(best[j], matchCur[j])
            }
            best = bestCur
            match = matchCur
        }
        return best[n] == negInf ? nil : best[n]
    }
}

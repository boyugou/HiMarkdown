import Foundation

struct RecentDocumentsMenuItem: Identifiable, Equatable {
    let url: URL
    let title: String
    let helpText: String
    let accessibilityLabel: String

    var id: URL { url }

    static func makeItems(for urls: [URL]) -> [RecentDocumentsMenuItem] {
        let urlsByFileName = Dictionary(grouping: urls, by: \.lastPathComponent)
        let disambiguatingParentSuffixes = urlsByFileName.values
            .filter { $0.count > 1 }
            .flatMap { makeParentSuffixes(for: $0) }
            .reduce(into: [URL: String]()) { suffixes, pair in
                suffixes[pair.url] = pair.suffix
            }

        return urls.map { url in
            let fileName = url.lastPathComponent
            let title: String
            if let parentSuffix = disambiguatingParentSuffixes[url], !parentSuffix.isEmpty {
                title = "\(fileName) (\(parentSuffix))"
            } else {
                title = fileName
            }
            let presentation = RecentDocumentRowPresentation(url: url)
            return RecentDocumentsMenuItem(
                url: url,
                title: title,
                helpText: presentation.helpText,
                accessibilityLabel: presentation.accessibilityLabel
            )
        }
    }

    private static func makeParentSuffixes(for urls: [URL]) -> [(url: URL, suffix: String)] {
        let parentComponentsByURL = urls.map { url in
            (
                url: url,
                components: url.deletingLastPathComponent().pathComponents.filter { $0 != "/" }
            )
        }
        let maxDepth = parentComponentsByURL.map(\.components.count).max() ?? 0

        for depth in 1...max(maxDepth, 1) {
            let suffixes = parentComponentsByURL.map { item in
                (
                    url: item.url,
                    suffix: item.components.suffix(depth).joined(separator: "/")
                )
            }
            let uniqueSuffixCount = Set(suffixes.map(\.suffix)).count
            if uniqueSuffixCount == suffixes.count {
                return suffixes
            }
        }

        return parentComponentsByURL.map { item in
            (url: item.url, suffix: item.components.joined(separator: "/"))
        }
    }
}

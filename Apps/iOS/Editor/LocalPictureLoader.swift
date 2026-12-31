import MarkdownRender
import PlatformKit
import UIKit

/// Reads the pictures that a document shows from its folder.
@MainActor
final class LocalPictureLoader {
    /// The document came without permission for the folder that its pictures are in.
    var onMissingPermission: (() -> Void)?
    var onArrival: (() -> Void)?
    private var requested: Set<URL> = []

    func load(_ url: URL, using cache: MarkdownImageCache) -> MarkdownLocalImageLoadResult {
        guard MyFilesStore.isDataless(url) else {
            let result = cache.load(at: url)
            if case .permissionDenied = result, let onMissingPermission {
                Task { onMissingPermission() }
            }
            return result
        }
        // Reading a picture that a sync service has not downloaded yet waits for the
        // network, which must not hold up the text.
        if requested.insert(url).inserted {
            Task {
                await Task.detached(priority: .utility) {
                    guard !url.isKnownNonregularFile else { return }
                    NSFileCoordinator().coordinate(readingItemAt: url, error: nil) { _ = try? Data(regularFileAt: $0) }
                }.value
                onArrival?()
            }
        }
        return .loading
    }
}

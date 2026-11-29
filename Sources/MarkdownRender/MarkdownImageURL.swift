import Foundation
import PlatformKit
import MarkdownCore

/// Classifies an image reference URL. Lives with the renderer (which decides
/// whether to ask its injected provider for a remote image) so the render layer
/// carries no dependency on the app's network loader; `MarkdownRemoteImageLoader`
/// delegates here so the rule stays single-sourced.
public enum MarkdownImageURL {
    /// The URL if `urlString` is a fetchable `http`/`https` image reference,
    /// else `nil` (data URLs, relative paths, and other schemes return nil).
    public static func remote(from urlString: String) -> URL? {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }
}

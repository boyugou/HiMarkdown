import Foundation
import PlatformKit

/// What is known about the picture at an address.
public enum RemotePicture {
    case image(PlatformImage)
    case loading
    case failed
}

/// Fetches `http`/`https` images for inline rendering, decoding them off the
/// main thread and caching the results so a render pass never blocks on the
/// network.
///
/// The contract mirrors `DiagramRenderer`: `picture(for:)` is a synchronous
/// cache probe that, on a miss, enqueues an async fetch and answers `.loading`.
/// When the fetch finishes the loader tells its observers, and each editor runs
/// one more render pass that shows the image or says that it could not be loaded.
///
/// Security posture (these are load-bearing, not advisory):
///
/// - Only `http`/`https` URLs are fetched. Every other scheme returns `nil`
///   immediately and is never enqueued; `data:` and local-file paths keep their
///   own pipelines in the renderer.
/// - The session is `.ephemeral` with cookies and credential storage disabled,
///   so a fetch carries no ambient authentication.
/// - Redirects are followed only when they stay on `http`/`https`; a redirect to
///   any other scheme is refused (the task is cancelled and the URL recorded as
///   failed).
/// - Responses are capped at `maxResponseBytes`; a `Content-Length` over the cap
///   is rejected before download, and a body that streams past the cap aborts.
/// - The request times out after `requestTimeout`.
/// - The payload must decode as a real platform image with positive dimensions; bytes
///   that are not a usable image are treated as a failure.
///
/// Failures are remembered, so a broken address is not asked again by every
/// render pass. After `retryInterval` the next pass asks once more: the network
/// can be back. The decoded-image cache is bounded by a pixel-cost budget, matching `MarkdownImageCache`.
@MainActor
public final class MarkdownRemoteImageLoader {
    public static let shared = MarkdownRemoteImageLoader()

    /// Hard caps. A 10 MB body is generous for an inline document image while
    /// still bounding memory; 15 s keeps a slow host from stalling re-renders.
    public nonisolated static let maxResponseBytes = 10 * 1024 * 1024
    public nonisolated static let requestTimeout: TimeInterval = 15

    /// Editor surfaces to notify on the main actor whenever a fetch completes
    /// with a usable image, so each live window invalidates its render snapshot
    /// and repaints. Every document window registers, so completion fans out to
    /// all of them rather than only the last created.
    private let imageObservers = AsyncRenderedImageObserverRegistry()

    public func addImageObserver(_ observer: AsyncRenderedImageObserver) {
        imageObservers.add(observer)
    }

    public func removeImageObserver(_ observer: AsyncRenderedImageObserver) {
        imageObservers.remove(observer)
    }

    private struct CacheEntry {
        let image: PlatformImage
        let pixelCost: Int
        var lastAccess: UInt64
    }

    private var cache: [URL: CacheEntry] = [:]
    private var inflight: Set<URL> = []
    private var failures: [URL: ContinuousClock.Instant] = [:]
    private let retryInterval: Duration
    private let maxPixelCost: Int
    private var currentPixelCost = 0
    private var accessCounter: UInt64 = 0

    private let session: URLSession

    /// - Parameter protocolClasses: Tests answer requests themselves.
    public init(
        maxPixelCost: Int = 48_000_000, retryInterval: Duration = .seconds(60),
        protocolClasses: [AnyClass]? = nil
    ) {
        self.maxPixelCost = max(1, maxPixelCost)
        self.retryInterval = retryInterval
        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        configuration.timeoutIntervalForResource = Self.requestTimeout
        self.session = URLSession(
            configuration: configuration,
            delegate: RedirectGuard(),
            delegateQueue: nil
        )
    }

    /// The cached image for `urlString`, or how far its fetch is. Starts the fetch
    /// if there was none. An address that is not `http(s)` is never fetched.
    public func picture(for urlString: String) -> RemotePicture {
        guard let url = Self.remoteURL(from: urlString) else { return .failed }

        if var entry = cache[url] {
            accessCounter += 1
            entry.lastAccess = accessCounter
            cache[url] = entry
            return .image(entry.image)
        }
        let failure = failures[url]
        if !inflight.contains(url), failure.map({ $0.duration(to: .now) >= retryInterval }) ?? true {
            startFetch(of: url)
        }
        return failure == nil ? .loading : .failed
    }

    private func startFetch(of url: URL) {
        inflight.insert(url)
        let maxBytes = Self.maxResponseBytes
        Task { @MainActor in
            let image = await Self.fetch(url: url, session: session, maxBytes: maxBytes)
            inflight.remove(url)
            if let image {
                failures[url] = nil
                store(image, for: url)
            } else if failures.updateValue(.now, forKey: url) != nil {
                // The page says already that it could not be loaded.
                return
            }
            imageObservers.notifyImageDidBecomeAvailable()
        }
    }

    /// Parses `urlString` into an `http`/`https` URL, or `nil` for any other
    /// scheme (or a schemeless / malformed value). This is the single gate that
    /// keeps the loader from ever touching a `file:`, `data:`, or exotic scheme.
    public nonisolated static func remoteURL(from urlString: String) -> URL? {
        MarkdownImageURL.remote(from: urlString)
    }

    private func store(_ image: PlatformImage, for url: URL) {
        let pixelCost = Self.pixelCost(of: image)
        cache[url] = CacheEntry(image: image, pixelCost: pixelCost, lastAccess: accessCounter)
        currentPixelCost += pixelCost
        accessCounter += 1
        evictIfNeeded(keeping: url)
    }

    private func evictIfNeeded(keeping protectedURL: URL) {
        while currentPixelCost > maxPixelCost, cache.count > 1 {
            guard let victim = cache
                .filter({ $0.key != protectedURL })
                .min(by: { $0.value.lastAccess < $1.value.lastAccess })?
                .key, let entry = cache.removeValue(forKey: victim) else {
                return
            }
            currentPixelCost = max(0, currentPixelCost - entry.pixelCost)
        }
    }

    private static func pixelCost(of image: PlatformImage) -> Int {
        #if canImport(AppKit)
        let pixelSize = image.representations
            .map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) }
            .first { $0.width > 0 && $0.height > 0 } ?? image.size
        return max(1, Int(pixelSize.width * pixelSize.height))
        #else
        let scale = image.scale
        return max(1, Int(image.size.width * scale * image.size.height * scale))
        #endif
    }

    /// Downloads `url`, enforcing the size cap on both the advertised
    /// `Content-Length` and the streamed body, then decodes the bytes as an
    /// image. Returns `nil` on any network error, oversized response, non-image
    /// payload, or zero-sized image.
    ///
    /// `nonisolated`: the class is main-actor-isolated, and an isolated static
    /// would run the byte-accumulation loop (up to megabytes) and the image
    /// decode on the main actor, hitching typing while a large image streams.
    /// The freshly decoded image transfers to the caller via `sending`.
    private nonisolated static func fetch(
        url: URL,
        session: URLSession,
        maxBytes: Int
    ) async -> sending PlatformImage? {
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        do {
            let (bytes, response) = try await session.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            if response.expectedContentLength > 0, response.expectedContentLength > Int64(maxBytes) {
                return nil
            }
            var data = Data()
            data.reserveCapacity(min(maxBytes, 1 << 20))
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes {
                    return nil
                }
            }
            guard let image = PlatformImage(data: data),
                  image.size.width > 0, image.size.height > 0 else {
                return nil
            }
            return image
        } catch {
            return nil
        }
    }

    /// Refuses any redirect that leaves `http`/`https`. Returning `nil` from the
    /// delegate cancels the redirect (and the task), so the fetch fails closed
    /// rather than following a `Location:` that points at a non-web scheme.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let scheme = request.url?.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }
}

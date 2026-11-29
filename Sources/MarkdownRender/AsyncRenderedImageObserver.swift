import Foundation

/// Adopted by an editor surface that paints images produced asynchronously by a
/// process-wide renderer (Mermaid diagrams, remote images). The renderer calls
/// `asyncRenderedImageDidBecomeAvailable()` once a render/fetch completes so the
/// surface can repaint the now-available image in place of its source text.
@MainActor
public protocol AsyncRenderedImageObserver: AnyObject {
    func asyncRenderedImageDidBecomeAvailable()
}

/// A weak set of `AsyncRenderedImageObserver`s for a shared async-image renderer.
///
/// The renderers are process-wide singletons but every document window has its
/// own editor surface, so completion must fan out to all live surfaces — a
/// single callback slot would be clobbered by the most recently created window,
/// leaving the others showing raw source. Observers are held weakly so a closed
/// window deregisters automatically.
@MainActor
public final class AsyncRenderedImageObserverRegistry {
    public init() {}

    private let observers = NSHashTable<AnyObject>.weakObjects()

    public func add(_ observer: AsyncRenderedImageObserver) {
        observers.add(observer)
    }

    public func remove(_ observer: AsyncRenderedImageObserver) {
        observers.remove(observer)
    }

    public func notifyImageDidBecomeAvailable() {
        for case let observer as AsyncRenderedImageObserver in observers.allObjects {
            observer.asyncRenderedImageDidBecomeAvailable()
        }
    }
}

import Foundation

/// How a web view ended the drawing of a diagram.
public enum DiagramDrawing<Picture> {
    case drawn(Picture)
    /// The diagram has a mistake. Another attempt ends the same way.
    case refused
    /// Nothing came back in time: the device was busy, or the system stopped the web view.
    case unanswered

    public var picture: Picture? {
        if case let .drawn(picture) = self { return picture }
        return nil
    }
}

/// The diagrams that have been drawn, and the queue of those that are still missing. An attempt
/// without an answer is repeated, so that a busy moment does not leave a diagram out.
@MainActor
public final class DiagramStore<Key: Hashable, Picture> {
    /// Called when a diagram that `picture(for:)` did not have is there.
    public var onDrawn: (() -> Void)?

    private let attempts = 3
    private let draw: @MainActor (Key) async -> DiagramDrawing<Picture>
    private let cache: LRUCache<Key, Picture>
    private var waiting: [Key] = []
    private var current: Key?
    private var refused: Set<Key> = []
    private var unanswered: [Key: Int] = [:]

    public init(capacity: Int = 64, draw: @escaping @MainActor (Key) async -> DiagramDrawing<Picture>) {
        cache = LRUCache(capacity: capacity)
        self.draw = draw
    }

    /// The picture if there is one. If not, it is drawn after those that wait already: one at a
    /// time, because each needs a web view.
    public func picture(for key: Key) -> Picture? {
        if let picture = cache.value(forKey: key) { return picture }
        guard current != key, !waiting.contains(key), !refused.contains(key),
              unanswered[key, default: 0] < attempts else { return nil }
        waiting.append(key)
        drawNext()
        return nil
    }

    /// For an export, which cannot come back when the picture is ready. Nil if the diagram has a
    /// mistake or no attempt had an answer.
    public func drawnPicture(for key: Key) async -> Picture? {
        for _ in 0..<attempts {
            if let picture = cache.value(forKey: key) { return picture }
            guard !refused.contains(key) else { return nil }
            keep(await draw(key), for: key)
        }
        return cache.value(forKey: key)
    }

    /// Makes `picture(for:)` try again what could not be drawn.
    public func forgetFailures() {
        refused.removeAll()
        unanswered.removeAll()
    }

    private func drawNext() {
        guard current == nil, !waiting.isEmpty else { return }
        let key = waiting.removeFirst()
        current = key
        Task {
            let drawing = await draw(key)
            current = nil
            keep(drawing, for: key)
            switch drawing {
            case .drawn: onDrawn?()
            case .refused: break
            case .unanswered:
                unanswered[key, default: 0] += 1
                // The others in the queue come first.
                if unanswered[key, default: 0] < attempts, !waiting.contains(key) { waiting.append(key) }
            }
            drawNext()
        }
    }

    private func keep(_ drawing: DiagramDrawing<Picture>, for key: Key) {
        switch drawing {
        case let .drawn(picture):
            cache.insert(picture, forKey: key)
            unanswered[key] = nil
        case .refused: refused.insert(key)
        case .unanswered: break
        }
    }
}

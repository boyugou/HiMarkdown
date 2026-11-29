import Foundation
import PlatformKit
import MarkdownCore

/// A small fixed-capacity least-recently-used cache. Both reads and writes mark
/// an entry most-recently-used; inserting past `capacity` evicts the
/// least-recently-used entries. Used by session-lived singletons (e.g. the
/// Mermaid renderer) whose caches would otherwise grow without bound.
///
/// Not thread-safe — callers confine access to a single actor/queue.
public final class LRUCache<Key: Hashable, Value> {
    private var storage: [Key: Value] = [:]
    // A recency "timestamp" per key rather than an ordered array of keys:
    // marking an entry used is an O(1) dictionary write instead of an O(n)
    // array scan-and-move, which matters since `value(forKey:)` — the hot,
    // per-render-cache-hit path — touches on every read, not just on insert.
    private var recency: [Key: UInt64] = [:]
    private var clock: UInt64 = 0
    private let capacity: Int

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    public func value(forKey key: Key) -> Value? {
        guard let value = storage[key] else { return nil }
        touch(key)
        return value
    }

    public func insert(_ value: Value, forKey key: Key) {
        storage[key] = value
        touch(key)
        // Eviction (finding the least-recently-used key) stays an O(capacity)
        // scan — it only runs when a new key pushes the cache over capacity,
        // far rarer than the read/touch path above.
        while storage.count > capacity, let oldest = recency.min(by: { $0.value < $1.value })?.key {
            storage.removeValue(forKey: oldest)
            recency.removeValue(forKey: oldest)
        }
    }

    /// Drops every entry. Image caches call this on an appearance/theme change to
    /// force a re-raster in the new appearance's colors.
    public func removeAll() {
        storage.removeAll()
        recency.removeAll()
        clock = 0
    }

    private func touch(_ key: Key) {
        clock += 1
        recency[key] = clock
    }
}

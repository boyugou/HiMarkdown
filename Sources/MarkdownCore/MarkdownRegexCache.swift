import Foundation

/// Lazily caches compiled `NSRegularExpression` instances by pattern + options
/// so the Markdown parser doesn't recompile the same patterns on every
/// `MarkdownParser().parse(_:)` call. The parser is invoked many times during
/// HTML export (table cells, link text, blockquote content, alert bodies, …),
/// and without caching each call would recompile ~15 regexes from scratch,
/// adding hundreds of milliseconds to long-document exports.
public enum MarkdownRegexCache {
    private static let lock = NSLock()
    // Mutation is guarded by `lock`, so the global storage is safe under
    // concurrent access despite the strict-concurrency warning.
    nonisolated(unsafe) private static var cache: [String: NSRegularExpression] = [:]

    /// Returns the compiled regex for `pattern` (with `options`), or `nil` if
    /// the pattern is invalid. The first call compiles; subsequent calls hit
    /// the cache. Thread-safe.
    public static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)\u{1}\(pattern)"
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        lock.lock()
        cache[key] = compiled
        lock.unlock()
        return compiled
    }
}

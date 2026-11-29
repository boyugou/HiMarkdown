import Foundation
import PlatformKit
import MarkdownCore
import JavaScriptCore

/// Renders LaTeX to a self-contained SVG string using a DOM-free MathJax build
/// hosted in a JavaScriptCore context.
///
/// This covers the full-LaTeX constructs the native `BlockMathRenderer` does not
/// draw (alignment environments, arrays, `gather`, nested environments, and
/// arbitrary macros); the native path still handles the common fraction / root /
/// symbol / matrix cases without paying the JavaScriptCore cost.
///
/// The bundle (`Resources/mathjax-svg.bundle.js`, rebuilt by
/// `script/build_mathjax_bundle.sh`) and its context are created lazily on first
/// use and reused, and successful results are cached per LaTeX string.
/// JavaScriptCore contexts are not thread-safe; the renderer is confined to the
/// main actor, where block-math layout already runs.
@MainActor
public final class MathJaxSVGRenderer {
    public static let shared = MathJaxSVGRenderer()

    private lazy var context: JSContext? = Self.makeContext()
    // LRU-bounded: this is an app-lifetime singleton, and editing inside an
    // equation produces a distinct intermediate LaTeX body per keystroke
    // (`\fra`, `\frac`, `\frac{`, …), so an unbounded cache would accumulate a
    // multi-KB SVG string for every intermediate forever. Mirrors the bounded
    // downstream MarkdownBlockMathImageCache.
    private let cache = LRUCache<String, String>(capacity: 256)
    // Failures are cached too: `tex2svg` is deterministic per input, and an
    // intermediate invalid body (`\fra`, `\frac{`, …) otherwise re-ran a
    // failing synchronous JSCore eval on EVERY render pass while typing
    // inside the equation. A fixed equation is a different key, so it always
    // re-renders; Refresh Rendered Previews clears remembered failures as an
    // escape hatch (mirroring the Mermaid renderer).
    private var failedKeys = LRUCache<String, Bool>(capacity: 256)

    private init() {}

    /// Rendered SVG for `latex`, or `nil` when MathJax cannot render it or the
    /// bundle is unavailable. `display` selects display vs. inline layout.
    /// Successes and failures are both cached per input.
    public func svg(forLatex latex: String, display: Bool = true) -> String? {
        let key = (display ? "D:" : "I:") + latex
        if let cached = cache.value(forKey: key) { return cached }
        if failedKeys.value(forKey: key) != nil { return nil }
        guard let rendered = renderUncached(latex: latex, display: display) else {
            failedKeys.insert(true, forKey: key)
            return nil
        }
        cache.insert(rendered, forKey: key)
        return rendered
    }

    /// Forgets remembered failures so a user-invoked refresh re-attempts
    /// every expression (e.g. after the failure was environmental).
    public func retryFailedRenders() {
        failedKeys = LRUCache<String, Bool>(capacity: 256)
    }

    private func renderUncached(latex: String, display: Bool) -> String? {
        guard let function = context?.objectForKeyedSubscript("tex2svg"),
              let value = function.call(withArguments: [latex, display]) else { return nil }
        let svg = value.toString() ?? ""
        // The bundle returns an `ERR:`-prefixed string (or empty) on failure.
        guard svg.contains("<svg") else { return nil }
        return svg
    }

    private static func makeContext() -> JSContext? {
        guard let url = MarkdownRenderResource.url("mathjax-svg.bundle", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(source)
        return context
    }
}

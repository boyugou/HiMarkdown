import Foundation
import JavaScriptCore
import MarkdownCore
import PlatformKit
import Synchronization

/// Lays LaTeX out with a DOM-free MathJax build in JavaScriptCore. Every
/// formula goes through it, so all formulas share one typeface and one layout.
///
/// The bundle (`Resources/mathjax-svg.bundle.js`, rebuilt by
/// `script/build_mathjax_bundle.sh`) is loaded on first use.
@MainActor
public final class MathJaxSVGRenderer {
    public struct Formula: Hashable, Sendable {
        let latex: String
        /// Display layout rather than inline layout.
        let display: Bool

        /// Whether it defines a command, such as with `\newcommand`, that later
        /// formulas can use. A false match only costs speed.
        fileprivate var definesCommands: Bool {
            ["\\def", "\\gdef", "\\let", "\\new", "\\renew", "\\Declare", "\\provide"].contains { latex.contains($0) }
        }
    }

    public static let shared = MathJaxSVGRenderer()

    private static let capacity = 4096

    private lazy var context = MathJaxContext()
    // Bounded because editing a formula makes a new body with every keystroke.
    // A drawing does not depend on the text size or color, and shares its
    // letters with the others, so thousands take little memory.
    private let drawings = LRUCache<Formula, MathJaxSVGDrawing>(capacity: capacity)
    private let svgs = LRUCache<Formula, String>(capacity: 256)
    // A body that fails keeps failing, and would otherwise run again with
    // every render while it is being typed.
    private let failures = LRUCache<Formula, Bool>(capacity: 256)

    /// Definitions live in `context`, so once there are any, every formula has
    /// to be laid out there, in order.
    private var hasDefinitions = false

    private init() {}

    /// The SVG for `latex`, or nil when MathJax cannot lay it out.
    public func svg(forLatex latex: String, display: Bool = true) -> String? {
        let formula = Formula(latex: latex, display: display)
        return cached(formula, in: svgs) { $0.svg(for: formula) }
    }

    /// The outlines of a formula, or nil when MathJax cannot lay it out.
    func drawing(for formula: Formula) -> MathJaxSVGDrawing? {
        cached(formula, in: drawings) { $0.drawing(for: formula) }
    }

    /// Forgets remembered failures so a user-invoked refresh tries again.
    public func retryFailedRenders() {
        failures.removeAll()
    }

    /// Lays out the formulas of a document on several threads and returns when
    /// they are ready. One formula takes about a millisecond on a device
    /// without a JavaScript compiler, so a long paper would hold the main
    /// thread for seconds. A few formulas, and formulas that may use commands
    /// defined in others, are left for `drawing(for:)`.
    func prepare(_ formulas: [Formula]) {
        if formulas.contains(where: \.definesCommands) { hasDefinitions = true }
        guard !hasDefinitions else { return }
        var seen: Set<Formula> = []
        let missing = formulas.filter {
            drawings.value(forKey: $0) == nil && failures.value(forKey: $0) == nil && seen.insert($0).inserted
        }.prefix(Self.capacity).map(\.self)
        let threads = min(4, ProcessInfo.processInfo.activeProcessorCount, missing.count / Self.formulasPerThread)
        guard threads > 1, let context else { return }
        let results = Mutex<[(Formula, MathJaxSVGDrawing?)]>([])
        DispatchQueue.concurrentPerform(iterations: threads) { thread in
            guard let context = thread == 0 ? context : MathJaxContext() else { return }
            let share = stride(from: thread, to: missing.count, by: threads).map { index in
                (missing[index], context.drawing(for: missing[index]))
            }
            results.withLock { $0 += share }
        }
        for (formula, drawing) in results.withLock({ $0 }) {
            if let drawing { drawings.insert(drawing, forKey: formula) } else { failures.insert(true, forKey: formula) }
        }
    }

    /// Loading MathJax costs a thread about as much as this many formulas.
    private static let formulasPerThread = 40

    private func cached<Value>(
        _ formula: Formula,
        in cache: LRUCache<Formula, Value>,
        make: (MathJaxContext) -> Value?
    ) -> Value? {
        if let value = cache.value(forKey: formula) { return value }
        guard failures.value(forKey: formula) == nil, let context else { return nil }
        if formula.definesCommands { hasDefinitions = true }
        guard let value = make(context) else {
            failures.insert(true, forKey: formula)
            return nil
        }
        cache.insert(value, forKey: formula)
        return value
    }
}

/// One MathJax instance, used by one thread at a time.
private final class MathJaxContext: @unchecked Sendable {
    private let function: JSValue
    private let outlines = MathJaxOutlineCache()

    init?() {
        guard let url = MarkdownRenderResource.url("mathjax-svg.bundle", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(source)
        guard let function = context.objectForKeyedSubscript("tex2svg"), !function.isUndefined else { return nil }
        self.function = function
    }

    func svg(for formula: MathJaxSVGRenderer.Formula) -> String? {
        autoreleasepool {
            // A failure is a message that starts with "ERR:".
            guard let svg = function.call(withArguments: [formula.latex, formula.display])?.toString(),
                  svg.contains("<svg") else { return nil }
            return svg
        }
    }

    func drawing(for formula: MathJaxSVGRenderer.Formula) -> MathJaxSVGDrawing? {
        svg(for: formula).flatMap { MathJaxSVGDrawing(svg: $0, outlines: outlines) }
    }
}

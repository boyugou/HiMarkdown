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
        /// The formulas whose definitions it uses, in order. They are part of
        /// its identity, because documents can define a command differently.
        var definitions: [String] = []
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

    private init() {}

    /// The SVG for `latex`, or nil when MathJax cannot lay it out.
    public func svg(forLatex latex: String, display: Bool = true, definitions: [String] = []) -> String? {
        let formula = Formula(latex: latex, display: display, definitions: definitions)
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
    /// thread for seconds. A few formulas are left for `drawing(for:)`.
    func prepare(_ formulas: [Formula]) {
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
    private let resetDefinitions: JSValue
    /// The formulas read since the last reset, whose definitions apply now.
    private var definitions: [String] = []
    private let outlines = MathJaxOutlineCache()

    init?() {
        guard let url = MarkdownRenderResource.url("mathjax-svg.bundle", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(source)
        guard let function = context.objectForKeyedSubscript("tex2svg"), !function.isUndefined,
              let resetDefinitions = context.objectForKeyedSubscript("resetDefinitions"),
              !resetDefinitions.isUndefined else { return nil }
        self.function = function
        self.resetDefinitions = resetDefinitions
    }

    func svg(for formula: MathJaxSVGRenderer.Formula) -> String? {
        autoreleasepool {
            // A formula that defines commands must not define them for others.
            let defines = !MathDefinitions.namesDefined(in: formula.latex).isEmpty
            let isolated = defines || !formula.definitions.isEmpty
            if isolated { read(formula.definitions) }
            let svg = function.call(withArguments: [formula.latex, formula.display, isolated])?.toString()
            if defines { definitions.append(formula.latex) }
            // A failure is a message that starts with "ERR:".
            guard let svg, svg.contains("<svg") else { return nil }
            return svg
        }
    }

    /// Makes `wanted` the definitions that apply. Going down a document only
    /// adds to them.
    private func read(_ wanted: [String]) {
        if !wanted.starts(with: definitions) {
            resetDefinitions.call(withArguments: [])
            definitions = []
        }
        for latex in wanted.dropFirst(definitions.count) {
            function.call(withArguments: [latex, true, true])
            definitions.append(latex)
        }
    }

    func drawing(for formula: MathJaxSVGRenderer.Formula) -> MathJaxSVGDrawing? {
        svg(for: formula).flatMap { MathJaxSVGDrawing(svg: $0, outlines: outlines) }
    }
}

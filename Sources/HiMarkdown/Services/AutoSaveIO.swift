import AppKit
import CoreFoundation
import Foundation

/// Where `AutoSaveScheduler` runs the actual disk write. Injectable so the real
/// scheduler writes off the main actor on a serial queue, while tests can drive
/// the same code path synchronously and deterministically.
///
/// The contract is what makes the backgrounding-safety guarantee hold: a
/// debounced write is enqueued with `enqueue` (returns immediately, runs off the
/// main thread) and its main-actor follow-up is delivered later with
/// `deliverOnMain`; a flush enqueues its writes and then calls `barrier`, which
/// MUST NOT return until every write enqueued before it has finished. Because
/// the real queue is serial, a `barrier` also drains any still-in-flight
/// debounced write, so the flush's caller is guaranteed the bytes are on disk
/// before it continues (e.g. before the window closes or the scene backgrounds).
struct AutoSaveIO: Sendable {
    /// Enqueue an off-main write. FIFO and serial: writes never overlap.
    let enqueue: @Sendable (@escaping @Sendable () -> Void) -> Void
    /// Block the caller until every write enqueued before this call has
    /// finished. This is the durability barrier the flush path depends on.
    let barrier: @Sendable () -> Void
    /// Deliver a main-actor follow-up after an async write completes.
    let deliverOnMain: @Sendable (@escaping @MainActor @Sendable () -> Void) -> Void

    /// Production IO: a private serial queue for the writes, hopping results back
    /// to the main actor. The serial queue gives the barrier its meaning — a
    /// `sync {}` on a serial queue cannot return until all previously enqueued
    /// async blocks have run.
    static func serial(label: String = "com.himarkdown.autosave-io") -> AutoSaveIO {
        let queue = DispatchQueue(label: label, qos: .utility)
        return AutoSaveIO(
            enqueue: { work in queue.async(execute: work) },
            barrier: { queue.sync {} },
            deliverOnMain: { work in
                // AppKit runs a modal loop while waiting for a deferred Quit.
                let loop = CFRunLoopGetMain()
                let modes = [RunLoop.Mode.common.rawValue, RunLoop.Mode.modalPanel.rawValue] as CFArray
                CFRunLoopPerformBlock(loop, modes) {
                    MainActor.assumeIsolated { work() }
                }
                CFRunLoopWakeUp(loop)
            }
        )
    }

    /// Synchronous inline IO for tests: writes run immediately on the caller, the
    /// barrier is a no-op (nothing is ever outstanding), and follow-ups run
    /// inline. Every autosave completes before the requesting call returns, so
    /// tests can assert without waiting. Must be constructed and driven on the
    /// main actor (the scheduler is `@MainActor`).
    @MainActor
    static func synchronous() -> AutoSaveIO {
        AutoSaveIO(
            enqueue: { work in work() },
            barrier: {},
            deliverOnMain: { work in MainActor.assumeIsolated { work() } }
        )
    }
}

/// Collects the results of a flush's writes off the main actor, for the flush to
/// read back after its barrier.
///
/// `@unchecked Sendable`: appends happen only on `AutoSaveIO`'s serial write
/// queue, and the reader calls `drain()` only after `AutoSaveIO.barrier()` has
/// synchronized with that queue, so every append happens-before the read.
final class AutoSaveResultCollector: @unchecked Sendable {
    private var results: [DocumentAutoSaveResult] = []

    func record(_ result: DocumentAutoSaveResult) {
        results.append(result)
    }

    func drain() -> [DocumentAutoSaveResult] {
        results
    }
}

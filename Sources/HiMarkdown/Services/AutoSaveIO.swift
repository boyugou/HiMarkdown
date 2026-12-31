import AppKit
import CoreFoundation
import Foundation
import Synchronization

/// Where `AutoSaveScheduler` runs the actual disk write. Injectable so the real
/// scheduler writes off the main actor on a serial queue, while tests can drive
/// the same code path synchronously and deterministically.
///
/// Writes finish in dispatch order. A flush uses `barrier` to read their
/// receipts on the main actor before dispatching any later edits. It cannot
/// wait for the callbacks because the main actor is running the flush.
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

/// Written once on the serial queue. Either its delivery callback or a
/// flush after the queue barrier reads it on the main actor.
final class AutoSaveReceipt: Sendable {
    private let storage = Mutex<DocumentAutoSaveResult?>(nil)

    func record(_ result: DocumentAutoSaveResult) {
        storage.withLock { $0 = result }
    }

    var result: DocumentAutoSaveResult {
        storage.withLock { value in
            guard let value else { preconditionFailure("Autosave result read before its write completed") }
            return value
        }
    }
}

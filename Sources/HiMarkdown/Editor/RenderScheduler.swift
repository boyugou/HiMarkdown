import Foundation

/// Coalesces render requests onto a debounced main-queue tick.
///
/// Each request cancels the in-flight `DispatchWorkItem` and reschedules the
/// render `delay` milliseconds from the current moment, so during continuous
/// activity (an animation, rapid typing) the render fires only once activity
/// settles rather than mid-frame — which keeps long animations smooth. The
/// closure-injected `Schedule` form lets tests run the render synchronously.
final class RenderScheduler {
    typealias Schedule = (@escaping () -> Void) -> Void

    private let delay: TimeInterval
    private let scheduleOverride: Schedule?
    private var pendingRender: (() -> Void)?
    private var pendingWorkItem: DispatchWorkItem?

    /// Constructor used by tests — `schedule` typically runs the closure
    /// synchronously so per-request render output is observable.
    init(schedule: @escaping Schedule) {
        self.delay = 0
        self.scheduleOverride = schedule
    }

    /// Default constructor used by the editor: ~16 ms (one frame) debounce.
    convenience init(delay: TimeInterval = 0.016) {
        self.init(delay: delay, scheduleOverride: nil)
    }

    private init(delay: TimeInterval, scheduleOverride: Schedule?) {
        self.delay = delay
        self.scheduleOverride = scheduleOverride
    }

    func requestRender(_ render: @escaping () -> Void) {
        pendingRender = render

        if let scheduleOverride {
            // Test path: run synchronously through the injected schedule.
            scheduleOverride { [weak self] in
                guard let self else { return }
                let render = pendingRender
                pendingRender = nil
                render?()
            }
            return
        }

        // Cancel any in-flight scheduled fire; the new request resets the
        // deadline to "delay from now". This is what makes the scheduler a
        // true debounce — continuous activity holds the render off until it
        // settles.
        pendingWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let render = pendingRender
            pendingRender = nil
            pendingWorkItem = nil
            render?()
        }
        pendingWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RenderSchedulerTests: XCTestCase {
    func testCoalescesMultipleRequestsIntoOneScheduledRender() {
        var scheduled: (() -> Void)?
        let scheduler = RenderScheduler { action in
            scheduled = action
        }
        var renderCount = 0

        scheduler.requestRender { renderCount += 1 }
        scheduler.requestRender { renderCount += 10 }
        scheduler.requestRender { renderCount += 100 }

        XCTAssertEqual(renderCount, 0)

        scheduled?()

        XCTAssertEqual(renderCount, 100)
    }

    func testAllowsNewRequestAfterScheduledRenderRuns() {
        var scheduledActions: [() -> Void] = []
        let scheduler = RenderScheduler { action in
            scheduledActions.append(action)
        }
        var renderCount = 0

        scheduler.requestRender { renderCount += 1 }
        scheduledActions.removeFirst()()
        scheduler.requestRender { renderCount += 1 }
        scheduledActions.removeFirst()()

        XCTAssertEqual(renderCount, 2)
    }
}

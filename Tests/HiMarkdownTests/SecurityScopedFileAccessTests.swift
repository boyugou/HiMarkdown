import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SecurityScopedFileAccessTests: XCTestCase {
    func testRunsOperationAndStopsAccessWhenScopeWasOpened() throws {
        var events: [String] = []
        let access = SecurityScopedFileAccess(
            startAccessing: { _ in
                events.append("start")
                return true
            },
            stopAccessing: { _ in
                events.append("stop")
            }
        )

        let value = access.withAccess(to: URL(fileURLWithPath: "/tmp/example.md")) {
            events.append("operation")
            return 42
        }

        XCTAssertEqual(value, 42)
        XCTAssertEqual(events, ["start", "operation", "stop"])
    }

    func testDoesNotStopAccessWhenScopeWasNotOpened() throws {
        var events: [String] = []
        let access = SecurityScopedFileAccess(
            startAccessing: { _ in
                events.append("start")
                return false
            },
            stopAccessing: { _ in
                events.append("stop")
            }
        )

        access.withAccess(to: URL(fileURLWithPath: "/tmp/example.md")) {
            events.append("operation")
        }

        XCTAssertEqual(events, ["start", "operation"])
    }

    func testCoordinatesReadInsideSecurityScopedAccess() throws {
        var events: [String] = []
        let requestedURL = URL(fileURLWithPath: "/tmp/requested.md")
        let coordinatedURL = URL(fileURLWithPath: "/tmp/coordinated.md")
        let access = SecurityScopedFileAccess(
            startAccessing: { _ in
                events.append("start")
                return true
            },
            stopAccessing: { _ in
                events.append("stop")
            },
            coordinateReading: { url, operation in
                events.append("coordinate read \(url.lastPathComponent)")
                try operation(coordinatedURL)
            },
            coordinateWriting: { _, _ in
                XCTFail("Read access should not coordinate a write.")
            }
        )

        let value = try access.withReadAccess(to: requestedURL) { url in
            events.append("operation \(url.lastPathComponent)")
            return 42
        }

        XCTAssertEqual(value, 42)
        XCTAssertEqual(
            events,
            [
                "start",
                "coordinate read requested.md",
                "operation coordinated.md",
                "stop"
            ]
        )
    }

    func testCoordinatesWriteInsideSecurityScopedAccess() throws {
        var events: [String] = []
        let requestedURL = URL(fileURLWithPath: "/tmp/requested.md")
        let coordinatedURL = URL(fileURLWithPath: "/tmp/coordinated.md")
        let access = SecurityScopedFileAccess(
            startAccessing: { _ in
                events.append("start")
                return true
            },
            stopAccessing: { _ in
                events.append("stop")
            },
            coordinateReading: { _, _ in
                XCTFail("Write access should not coordinate a read.")
            },
            coordinateWriting: { url, operation in
                events.append("coordinate write \(url.lastPathComponent)")
                try operation(coordinatedURL)
            }
        )

        let value = try access.withWriteAccess(to: requestedURL) { url in
            events.append("operation \(url.lastPathComponent)")
            return 42
        }

        XCTAssertEqual(value, 42)
        XCTAssertEqual(
            events,
            [
                "start",
                "coordinate write requested.md",
                "operation coordinated.md",
                "stop"
            ]
        )
    }
}

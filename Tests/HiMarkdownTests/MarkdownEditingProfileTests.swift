import XCTest
@testable import HiMarkdown

/// An opt-in sustained workload for sampling steady editing after cold layout.
/// Keep it separate from XCTest's short measured benchmark iterations.
@MainActor
final class MarkdownEditingProfileTests: XCTestCase {
    func testProfileSteadyEditing() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["HIMARKDOWN_PROFILE_EDITING"] == "1" else {
            throw XCTSkip("Set HIMARKDOWN_PROFILE_EDITING=1 to sample steady editing in release.")
        }
        let byteCount = min(10_485_760, max(1_024, Int(environment["HIMARKDOWN_PROFILE_BYTES"] ?? "") ?? 1_048_576))
        let fraction = min(0.99, max(0, Double(environment["HIMARKDOWN_PROFILE_POSITION"] ?? "") ?? 0.95))
        let seconds = min(60, max(1, Double(environment["HIMARKDOWN_PROFILE_SECONDS"] ?? "") ?? 14))
        let source = LargeMarkdownFixture.make(byteCount: byteCount)
        let ns = source as NSString
        let start = Int(Double(ns.length) * fraction)
        var phrase = ns.range(of: "intentionally", range: NSRange(location: start, length: ns.length - start))
        if phrase.location == NSNotFound { phrase = ns.range(of: "intentionally", options: .backwards) }
        guard phrase.location != NSNotFound else { return XCTFail("Fixture has no prose to edit.") }
        let location = phrase.location + 3
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)

        func edit(inserting: Bool) {
            let range = NSRange(location: location, length: inserting ? 0 : 1)
            container.textView.textStorage?.replaceCharacters(in: range, with: inserting ? "x" : "")
            container.textView.setSelectedRange(NSRange(location: location + (inserting ? 1 : 0), length: 0))
            container.recordPendingSourceEdit(affectedRange: range)
            container.applyMarkdownRendering(preservingSelection: true)
        }

        edit(inserting: true)
        edit(inserting: false)
        let ready = "PROFILE_READY pid=\(ProcessInfo.processInfo.processIdentifier) bytes=\(ns.length) position=\(location)\n"
        FileHandle.standardOutput.write(Data(ready.utf8))
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1_000_000_000)
        var samples = TypingSweep.Samples()
        while DispatchTime.now().uptimeNanoseconds < deadline {
            samples.record("type at \(location)") { edit(inserting: true) }
            samples.record("delete at \(location)") { edit(inserting: false) }
        }
        print(samples.summary(label: "steady editing at \(fraction)"))
        print("  parses: \(container.parseStatistics)")
        XCTAssertEqual(Array(container.textView.string.utf8), Array(source.utf8))
        XCTAssertEqual(container.parseStatistics.fullParses, 1)
        XCTAssertGreaterThan(container.parseStatistics.incrementalParses, 2)
    }
}

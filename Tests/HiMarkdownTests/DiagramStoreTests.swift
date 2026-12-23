import MarkdownRender
import XCTest

/// The rules for drawing diagrams. Both editors and all exports use them.
@MainActor
final class DiagramStoreTests: XCTestCase {
    /// Draws a diagram as `answers` say, one after the other, and then always.
    @MainActor private final class Drawer {
        var answers: [DiagramDrawing<String>] = []
        private(set) var asked: [String] = []

        func draw(_ key: String) -> DiagramDrawing<String> {
            asked.append(key)
            return answers.isEmpty ? .drawn("picture of \(key)") : answers.removeFirst()
        }
    }

    private func makeStore(_ answers: [DiagramDrawing<String>] = []) -> (DiagramStore<String, String>, Drawer) {
        let drawer = Drawer()
        drawer.answers = answers
        return (DiagramStore { drawer.draw($0) }, drawer)
    }

    private func finishDrawing() async {
        for _ in 0..<20 { await Task.yield() }
    }

    func testAnExportAsksAgainWhenThereIsNoAnswer() async {
        let (store, drawer) = makeStore([.unanswered, .unanswered])
        let picture = await store.drawnPicture(for: "A")
        XCTAssertEqual(picture, "picture of A")
        XCTAssertEqual(drawer.asked, ["A", "A", "A"])
        XCTAssertEqual(store.picture(for: "A"), "picture of A", "the editor has it too")
        XCTAssertEqual(drawer.asked.count, 3)
    }

    func testAnExportEndsWhenNothingAnswers() async {
        let (store, drawer) = makeStore(Array(repeating: .unanswered, count: 9))
        let picture = await store.drawnPicture(for: "A")
        XCTAssertNil(picture)
        XCTAssertEqual(drawer.asked.count, 3)
    }

    func testADiagramWithAMistakeIsDrawnOnce() async {
        let (store, drawer) = makeStore([.refused])
        let first = await store.drawnPicture(for: "A")
        let second = await store.drawnPicture(for: "A")
        XCTAssertNil(first)
        XCTAssertNil(second)
        XCTAssertNil(store.picture(for: "A"))
        await finishDrawing()
        XCTAssertEqual(drawer.asked, ["A"])

        store.forgetFailures()
        let third = await store.drawnPicture(for: "A")
        XCTAssertEqual(third, "picture of A")
    }

    func testTheEditorIsToldWhenAPictureThatWasLateIsThere() async {
        let (store, drawer) = makeStore([.unanswered])
        var calls = 0
        store.onDrawn = { calls += 1 }
        XCTAssertNil(store.picture(for: "A"))
        XCTAssertNil(store.picture(for: "B"))
        XCTAssertNil(store.picture(for: "A"), "asking again does not queue it twice")
        await finishDrawing()
        XCTAssertEqual(drawer.asked, ["A", "B", "A"])
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(store.picture(for: "A"), "picture of A")
        XCTAssertEqual(store.picture(for: "B"), "picture of B")
    }

    func testTheEditorStopsAskingUntilARefresh() async {
        let (store, drawer) = makeStore([.unanswered, .unanswered, .unanswered])
        XCTAssertNil(store.picture(for: "A"))
        await finishDrawing()
        XCTAssertNil(store.picture(for: "A"))
        await finishDrawing()
        XCTAssertEqual(drawer.asked.count, 3)
        store.forgetFailures()
        XCTAssertNil(store.picture(for: "A"))
        await finishDrawing()
        XCTAssertEqual(store.picture(for: "A"), "picture of A")
    }
}

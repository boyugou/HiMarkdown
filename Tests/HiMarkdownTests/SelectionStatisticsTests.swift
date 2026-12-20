import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SelectionStatisticsTests: XCTestCase {
    func testCountsWordsAndCharactersOfSelectedText() {
        let stats = SelectionStatistics(selectedText: "hello there world")
        XCTAssertEqual(stats.words, 3)
        XCTAssertEqual(stats.characters, 17)
        XCTAssertFalse(stats.isEmpty)
    }

    func testEmptyTextIsEmpty() {
        XCTAssertTrue(SelectionStatistics(selectedText: "").isEmpty)
        XCTAssertEqual(SelectionStatistics.empty.words, 0)
    }

    func testCJKCountsOneWordPerGlyph() {
        let stats = SelectionStatistics(selectedText: "你好世界")
        XCTAssertEqual(stats.words, 4)
        XCTAssertEqual(stats.characters, 4)
    }

    func testFromRangesConcatenatesSelectedSubstrings() {
        let full = "alpha beta gamma" as NSString
        let ranges = [NSRange(location: 0, length: 5), NSRange(location: 11, length: 5)] // "alpha" + "gamma"
        let stats = SelectionStatistics.from(fullText: full, ranges: ranges)
        XCTAssertEqual(stats.words, 2)
        XCTAssertEqual(stats.characters, 10)
    }

    func testFromRangesIgnoresEmptyAndOutOfBounds() {
        let full = "abc" as NSString
        let ranges = [NSRange(location: 0, length: 0), NSRange(location: 2, length: 99)]
        XCTAssertTrue(SelectionStatistics.from(fullText: full, ranges: ranges).isEmpty)
    }

    func testFromRangesEmptyWhenNoRanges() {
        XCTAssertTrue(SelectionStatistics.from(fullText: "abc", ranges: []).isEmpty)
    }

    @MainActor
    func testCoordinatorDoesNotRepostUnchangedSelectionNotifications() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        editor.container.updateText("alpha beta gamma")
        let coordinator = MarkdownEditorCoordinator(text: .constant(textView.string))
        let recorder = SelectionNotificationRecorder()
        let locationObserver = NotificationCenter.default.addObserver(
            forName: .hiMarkdownSelectionDidChange,
            object: nil,
            queue: nil
        ) { notification in
            if let location = (notification.userInfo?[SelectionNotificationKey.location] as? NSNumber)?.intValue {
                recorder.selectionLocations.append(location)
            }
        }
        let statsObserver = NotificationCenter.default.addObserver(
            forName: .hiMarkdownSelectionStatsDidChange,
            object: nil,
            queue: nil
        ) { notification in
            if let value = notification.userInfo?[SelectionNotificationKey.statistics] as? SelectionStatistics {
                recorder.stats.append(value)
            }
        }
        defer {
            NotificationCenter.default.removeObserver(locationObserver)
            NotificationCenter.default.removeObserver(statsObserver)
        }

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        coordinator.textViewDidChangeSelection(Notification(
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        ))
        coordinator.textViewDidChangeSelection(Notification(
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        ))

        XCTAssertEqual(recorder.selectionLocations, [0])
        XCTAssertEqual(recorder.stats, [.empty])

        textView.setSelectedRange(NSRange(location: 0, length: 5))
        coordinator.textViewDidChangeSelection(Notification(
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        ))
        XCTAssertEqual(recorder.selectionLocations, [0])
        XCTAssertEqual(recorder.stats.last, SelectionStatistics(words: 1, characters: 5))

        textView.setSelectedRange(NSRange(location: 6, length: 0))
        coordinator.textViewDidChangeSelection(Notification(
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        ))

        XCTAssertEqual(recorder.selectionLocations, [0, 6])
        XCTAssertEqual(recorder.stats.last, .empty)
    }
}

private final class SelectionNotificationRecorder: @unchecked Sendable {
    var selectionLocations: [Int] = []
    var stats: [SelectionStatistics] = []
}

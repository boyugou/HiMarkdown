import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorFormattingCommandTests: XCTestCase {
    func testToolbarCommandsCoverCommonWritingActions() {
        XCTAssertEqual(
            EditorFormattingCommand.toolbarCommands.map(\.title),
            [
                "Bold",
                "Italic",
                "Underline",
                "Strikethrough",
                "Code",
                "Code Block",
                "Link",
                "Image",
                "Image from File",
                "Bulleted List",
                "Numbered List",
                "Task List",
                "Blockquote",
                "Thematic Break"
            ]
        )
    }

    func testToolbarCommandsUseNativeSymbolNames() {
        XCTAssertEqual(
            EditorFormattingCommand.toolbarCommands.map(\.systemImage),
            [
                "bold",
                "italic",
                "underline",
                "strikethrough",
                "chevron.left.forwardslash.chevron.right",
                "curlybraces.square",
                "link",
                "photo",
                "photo.badge.plus",
                "list.bullet",
                "list.number",
                "checklist",
                "text.quote",
                "minus"
            ]
        )
    }

    func testToolbarCommandsDispatchExpectedNotifications() {
        XCTAssertEqual(EditorFormattingCommand.bold.notificationName, .applyHiMarkdownStrong)
        XCTAssertEqual(EditorFormattingCommand.italic.notificationName, .applyHiMarkdownEmphasis)
        XCTAssertEqual(EditorFormattingCommand.underline.notificationName, .applyHiMarkdownUnderline)
        XCTAssertEqual(EditorFormattingCommand.strikethrough.notificationName, .applyHiMarkdownStrikethrough)
        XCTAssertEqual(EditorFormattingCommand.code.notificationName, .applyHiMarkdownCode)
        XCTAssertEqual(EditorFormattingCommand.codeBlock.notificationName, .applyHiMarkdownCodeBlock)
        XCTAssertEqual(EditorFormattingCommand.link.notificationName, .applyHiMarkdownLink)
        XCTAssertEqual(EditorFormattingCommand.image.notificationName, .applyHiMarkdownImage)
        XCTAssertEqual(EditorFormattingCommand.imageFile.notificationName, .insertHiMarkdownImageFile)
        XCTAssertEqual(EditorFormattingCommand.bulletedList.notificationName, .applyHiMarkdownUnorderedList)
        XCTAssertEqual(EditorFormattingCommand.numberedList.notificationName, .applyHiMarkdownOrderedList)
        XCTAssertEqual(EditorFormattingCommand.taskList.notificationName, .applyHiMarkdownTaskList)
        XCTAssertEqual(EditorFormattingCommand.blockquote.notificationName, .applyHiMarkdownBlockquote)
        XCTAssertEqual(EditorFormattingCommand.thematicBreak.notificationName, .applyHiMarkdownThematicBreak)
    }
}

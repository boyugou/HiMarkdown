import Foundation

struct EditorFormattingCommand: Equatable, Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let notificationName: Notification.Name

    func perform(center: NotificationCenter = .default) {
        center.post(name: notificationName, object: nil)
    }

    static let bold = EditorFormattingCommand(
        id: "bold",
        title: "Bold",
        systemImage: "bold",
        notificationName: .applyHiMarkdownStrong
    )

    static let italic = EditorFormattingCommand(
        id: "italic",
        title: "Italic",
        systemImage: "italic",
        notificationName: .applyHiMarkdownEmphasis
    )

    static let underline = EditorFormattingCommand(
        id: "underline",
        title: "Underline",
        systemImage: "underline",
        notificationName: .applyHiMarkdownUnderline
    )

    static let strikethrough = EditorFormattingCommand(
        id: "strikethrough",
        title: "Strikethrough",
        systemImage: "strikethrough",
        notificationName: .applyHiMarkdownStrikethrough
    )

    static let code = EditorFormattingCommand(
        id: "code",
        title: "Code",
        systemImage: "chevron.left.forwardslash.chevron.right",
        notificationName: .applyHiMarkdownCode
    )

    static let codeBlock = EditorFormattingCommand(
        id: "code-block",
        title: "Code Block",
        systemImage: "curlybraces.square",
        notificationName: .applyHiMarkdownCodeBlock
    )

    static let link = EditorFormattingCommand(
        id: "link",
        title: "Link",
        systemImage: "link",
        notificationName: .applyHiMarkdownLink
    )

    static let image = EditorFormattingCommand(
        id: "image",
        title: "Image",
        systemImage: "photo",
        notificationName: .applyHiMarkdownImage
    )

    static let imageFile = EditorFormattingCommand(
        id: "image-file",
        title: "Image from File",
        systemImage: "photo.badge.plus",
        notificationName: .insertHiMarkdownImageFile
    )

    static let bulletedList = EditorFormattingCommand(
        id: "bulleted-list",
        title: "Bulleted List",
        systemImage: "list.bullet",
        notificationName: .applyHiMarkdownUnorderedList
    )

    static let numberedList = EditorFormattingCommand(
        id: "numbered-list",
        title: "Numbered List",
        systemImage: "list.number",
        notificationName: .applyHiMarkdownOrderedList
    )

    static let taskList = EditorFormattingCommand(
        id: "task-list",
        title: "Task List",
        systemImage: "checklist",
        notificationName: .applyHiMarkdownTaskList
    )

    static let blockquote = EditorFormattingCommand(
        id: "blockquote",
        title: "Blockquote",
        systemImage: "text.quote",
        notificationName: .applyHiMarkdownBlockquote
    )

    static let thematicBreak = EditorFormattingCommand(
        id: "thematic-break",
        title: "Thematic Break",
        systemImage: "minus",
        notificationName: .applyHiMarkdownThematicBreak
    )

    static let toolbarCommandGroups: [[EditorFormattingCommand]] = [
        [.bold, .italic, .underline, .strikethrough, .code],
        [.codeBlock, .link, .image, .imageFile],
        [.bulletedList, .numberedList, .taskList, .blockquote, .thematicBreak]
    ]

    static let toolbarCommands: [EditorFormattingCommand] = toolbarCommandGroups.flatMap { $0 }
}

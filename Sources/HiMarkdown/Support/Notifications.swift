import Foundation

extension Notification.Name {
    static let newHiMarkdownDocument = Notification.Name("newHiMarkdownDocument")
    /// Posted by `ServicesProvider` with the selected text as `object` when
    /// the user invokes "New Markdown Document from Selection" from another
    /// app's Services menu.
    static let newHiMarkdownDocumentFromSelection = Notification.Name("newHiMarkdownDocumentFromSelection")
    static let newHiMarkdownWindow = Notification.Name("newHiMarkdownWindow")
    /// Moves the active document of the window to a window of its own.
    static let openHiMarkdownDocumentInNewWindow = Notification.Name("openHiMarkdownDocumentInNewWindow")
    static let closeHiMarkdownDocument = Notification.Name("closeHiMarkdownDocument")
    static let closeHiMarkdownWindow = Notification.Name("closeHiMarkdownWindow")
    static let reopenClosedHiMarkdownDocument = Notification.Name("reopenClosedHiMarkdownDocument")
    /// Switches to the previous open tab (wraps around to the last tab when
    /// the active tab is the first one).
    static let switchToPreviousHiMarkdownTab = Notification.Name("switchToPreviousHiMarkdownTab")
    /// Switches to the next open tab (wraps around to the first tab when the
    /// active tab is the last one).
    static let switchToNextHiMarkdownTab = Notification.Name("switchToNextHiMarkdownTab")
    static let openHiMarkdownDocument = Notification.Name("openHiMarkdownDocument")
    static let openHiMarkdownFileURL = Notification.Name("openHiMarkdownFileURL")
    static let openHiMarkdownExternalFiles = Notification.Name("openHiMarkdownExternalFiles")
    /// Asks for a folder, or opens the one given as `object`.
    static let openHiMarkdownFolder = Notification.Name("openHiMarkdownFolder")
    static let reopenHiMarkdownWithEncoding = Notification.Name("reopenHiMarkdownWithEncoding")
    static let openHiMarkdownWikilink = Notification.Name("openHiMarkdownWikilink")
    static let searchHiMarkdownFolderForTag = Notification.Name("searchHiMarkdownFolderForTag")
    static let hiMarkdownSelectionStatsDidChange = Notification.Name("hiMarkdownSelectionStatsDidChange")
    static let showHiMarkdownQuickOpen = Notification.Name("showHiMarkdownQuickOpen")
    static let showHiMarkdownFindInFolder = Notification.Name("showHiMarkdownFindInFolder")
    static let consumeHiMarkdownPendingReveal = Notification.Name("consumeHiMarkdownPendingReveal")
    static let saveHiMarkdownDocument = Notification.Name("saveHiMarkdownDocument")
    static let saveHiMarkdownDocumentAs = Notification.Name("saveHiMarkdownDocumentAs")
    static let saveAllHiMarkdownDocuments = Notification.Name("saveAllHiMarkdownDocuments")
    static let revertHiMarkdownDocument = Notification.Name("revertHiMarkdownDocument")
    /// Posted by the window title bar's click-to-rename accessory with the
    /// committed new name as `object` (a `String`). The posting window is
    /// carried in `userInfo` under `RenameNotificationKey.window` so only that
    /// window's `ContentView` acts on it.
    static let renameHiMarkdownDocument = Notification.Name("renameHiMarkdownDocument")
    /// A spelling or substitution option changed; every editor applies it.
    static let hiMarkdownTextCheckingChanged = Notification.Name("hiMarkdownTextCheckingChanged")
    static let printHiMarkdownDocument = Notification.Name("printHiMarkdownDocument")
    static let applyHiMarkdownBlockquote = Notification.Name("applyHiMarkdownBlockquote")
    /// Toggles an alert callout; the object carries the alert
    /// kind's raw value ("note", "tip", "important", "warning", "caution").
    static let applyHiMarkdownAlert = Notification.Name("applyHiMarkdownAlert")
    static let applyHiMarkdownCode = Notification.Name("applyHiMarkdownCode")
    static let applyHiMarkdownCodeBlock = Notification.Name("applyHiMarkdownCodeBlock")
    static let applyHiMarkdownInlineMath = Notification.Name("applyHiMarkdownInlineMath")
    static let applyHiMarkdownMathBlock = Notification.Name("applyHiMarkdownMathBlock")
    static let refreshHiMarkdownRenderedPreviews = Notification.Name("refreshHiMarkdownRenderedPreviews")
    static let applyHiMarkdownHeading = Notification.Name("applyHiMarkdownHeading")
    static let promoteHiMarkdownHeading = Notification.Name("promoteHiMarkdownHeading")
    static let demoteHiMarkdownHeading = Notification.Name("demoteHiMarkdownHeading")
    static let applyHiMarkdownImage = Notification.Name("applyHiMarkdownImage")
    static let insertHiMarkdownImageFile = Notification.Name("insertHiMarkdownImageFile")
    static let applyHiMarkdownLink = Notification.Name("applyHiMarkdownLink")
    static let applyHiMarkdownWikilink = Notification.Name("applyHiMarkdownWikilink")
    static let applyHiMarkdownHTMLComment = Notification.Name("applyHiMarkdownHTMLComment")
    static let openHiMarkdownLink = Notification.Name("openHiMarkdownLink")
    static let applyHiMarkdownOrderedList = Notification.Name("applyHiMarkdownOrderedList")
    static let applyHiMarkdownStrong = Notification.Name("applyHiMarkdownStrong")
    /// Posted (synchronously) before close/quit dirty checks and before
    /// opening the find bar: every container commits its open table cell
    /// field so pending cell text reaches the document first.
    static let commitHiMarkdownPendingEditorEdits = Notification.Name("commitHiMarkdownPendingEditorEdits")
    static let hiMarkdownTableCellDirtyStateChanged = Notification.Name("hiMarkdownTableCellDirtyStateChanged")
    static let applyHiMarkdownStrikethrough = Notification.Name("applyHiMarkdownStrikethrough")
    static let applyHiMarkdownUnderline = Notification.Name("applyHiMarkdownUnderline")
    static let applyHiMarkdownHighlight = Notification.Name("applyHiMarkdownHighlight")
    static let applyHiMarkdownEmphasis = Notification.Name("applyHiMarkdownEmphasis")
    static let applyHiMarkdownThematicBreak = Notification.Name("applyHiMarkdownThematicBreak")
    static let applyHiMarkdownHardLineBreak = Notification.Name("applyHiMarkdownHardLineBreak")
    static let applyHiMarkdownFootnote = Notification.Name("applyHiMarkdownFootnote")
    static let applyHiMarkdownTaskList = Notification.Name("applyHiMarkdownTaskList")
    static let applyHiMarkdownUnorderedList = Notification.Name("applyHiMarkdownUnorderedList")
    static let increaseHiMarkdownIndent = Notification.Name("increaseHiMarkdownIndent")
    static let decreaseHiMarkdownIndent = Notification.Name("decreaseHiMarkdownIndent")
    static let insertHiMarkdownTable = Notification.Name("insertHiMarkdownTable")
    static let insertHiMarkdownTableRowAbove = Notification.Name("insertHiMarkdownTableRowAbove")
    static let insertHiMarkdownTableRowBelow = Notification.Name("insertHiMarkdownTableRowBelow")
    static let insertHiMarkdownTableColumnLeft = Notification.Name("insertHiMarkdownTableColumnLeft")
    static let insertHiMarkdownTableColumnRight = Notification.Name("insertHiMarkdownTableColumnRight")
    static let deleteHiMarkdownTableRow = Notification.Name("deleteHiMarkdownTableRow")
    static let deleteHiMarkdownTableColumn = Notification.Name("deleteHiMarkdownTableColumn")
    static let moveHiMarkdownTableRowUp = Notification.Name("moveHiMarkdownTableRowUp")
    static let moveHiMarkdownTableRowDown = Notification.Name("moveHiMarkdownTableRowDown")
    static let moveHiMarkdownTableColumnLeft = Notification.Name("moveHiMarkdownTableColumnLeft")
    static let moveHiMarkdownTableColumnRight = Notification.Name("moveHiMarkdownTableColumnRight")
    static let alignHiMarkdownTableColumnLeft = Notification.Name("alignHiMarkdownTableColumnLeft")
    static let alignHiMarkdownTableColumnCenter = Notification.Name("alignHiMarkdownTableColumnCenter")
    static let alignHiMarkdownTableColumnRight = Notification.Name("alignHiMarkdownTableColumnRight")
    static let clearHiMarkdownTableColumnAlignment = Notification.Name("clearHiMarkdownTableColumnAlignment")
    static let reflowHiMarkdownTable = Notification.Name("reflowHiMarkdownTable")
    static let sortHiMarkdownTableColumnAscending = Notification.Name("sortHiMarkdownTableColumnAscending")
    static let sortHiMarkdownTableColumnDescending = Notification.Name("sortHiMarkdownTableColumnDescending")
    static let clearHiMarkdownFormatting = Notification.Name("clearHiMarkdownFormatting")
    static let toggleHiMarkdownTaskCheckbox = Notification.Name("toggleHiMarkdownTaskCheckbox")
    static let showHiMarkdownDocumentStatistics = Notification.Name("showHiMarkdownDocumentStatistics")
    static let goToHiMarkdownLine = Notification.Name("goToHiMarkdownLine")
    static let zoomInHiMarkdownEditor = Notification.Name("zoomInHiMarkdownEditor")
    static let zoomOutHiMarkdownEditor = Notification.Name("zoomOutHiMarkdownEditor")
    static let resetHiMarkdownEditorZoom = Notification.Name("resetHiMarkdownEditorZoom")
    static let narrowHiMarkdownEditorColumn = Notification.Name("narrowHiMarkdownEditorColumn")
    static let widenHiMarkdownEditorColumn = Notification.Name("widenHiMarkdownEditorColumn")
    static let resetHiMarkdownEditorColumn = Notification.Name("resetHiMarkdownEditorColumn")
    static let scrollToHiMarkdownRange = Notification.Name("scrollToHiMarkdownRange")
    static let moveHiMarkdownSectionUp = Notification.Name("moveHiMarkdownSectionUp")
    static let moveHiMarkdownSectionDown = Notification.Name("moveHiMarkdownSectionDown")
    static let hiMarkdownSelectionDidChange = Notification.Name("hiMarkdownSelectionDidChange")
    static let copyHiMarkdownAsPlainText = Notification.Name("copyHiMarkdownAsPlainText")
    static let copyHiMarkdownAsHTML = Notification.Name("copyHiMarkdownAsHTML")
    static let copyHiMarkdownAsHTMLCode = Notification.Name("copyHiMarkdownAsHTMLCode")
    static let copyHiMarkdownCodeBlock = Notification.Name("copyHiMarkdownCodeBlock")
    static let pasteHiMarkdownAsPlainText = Notification.Name("pasteHiMarkdownAsPlainText")
    static let copyHiMarkdownFilePath = Notification.Name("copyHiMarkdownFilePath")
    static let revealHiMarkdownFileInFinder = Notification.Name("revealHiMarkdownFileInFinder")
    static let shareHiMarkdownDocument = Notification.Name("shareHiMarkdownDocument")
    static let exportHiMarkdownAsHTML = Notification.Name("exportHiMarkdownAsHTML")
    static let exportHiMarkdownAsHTMLNoStyles = Notification.Name("exportHiMarkdownAsHTMLNoStyles")
    static let exportHiMarkdownAsPDF = Notification.Name("exportHiMarkdownAsPDF")
    static let selectHiMarkdownLine = Notification.Name("selectHiMarkdownLine")
    static let selectHiMarkdownWord = Notification.Name("selectHiMarkdownWord")
    static let selectHiMarkdownParagraph = Notification.Name("selectHiMarkdownParagraph")
    static let duplicateHiMarkdownLine = Notification.Name("duplicateHiMarkdownLine")
    static let deleteHiMarkdownLine = Notification.Name("deleteHiMarkdownLine")
    static let moveHiMarkdownLineUp = Notification.Name("moveHiMarkdownLineUp")
    static let moveHiMarkdownLineDown = Notification.Name("moveHiMarkdownLineDown")
    static let sortHiMarkdownLinesAscending = Notification.Name("sortHiMarkdownLinesAscending")
    static let sortHiMarkdownLinesDescending = Notification.Name("sortHiMarkdownLinesDescending")
    static let jumpToPreviousHiMarkdownHeading = Notification.Name("jumpToPreviousHiMarkdownHeading")
    static let jumpToNextHiMarkdownHeading = Notification.Name("jumpToNextHiMarkdownHeading")
    static let exportHiMarkdownAsRTF = Notification.Name("exportHiMarkdownAsRTF")
    static let exportHiMarkdownAsDOCX = Notification.Name("exportHiMarkdownAsDOCX")
    static let exportHiMarkdownAsPNG = Notification.Name("exportHiMarkdownAsPNG")
    static let exportHiMarkdownAsEPUB = Notification.Name("exportHiMarkdownAsEPUB")
    static let showHiMarkdownExportError = Notification.Name("showHiMarkdownExportError")
}

/// userInfo keys for the per-editor selection notifications. The posting
/// text view is the notification object (receivers filter by window); the
/// payload values live here.
enum SelectionNotificationKey {
    static let location = "location"
    static let statistics = "statistics"
}

/// The heading selected in the Outline. The posting window is the
/// notification object so commands reach the matching editor.
enum OutlineMoveNotificationKey {
    static let heading = "heading"
}

/// userInfo keys for the title-bar rename notification. The committed new name
/// is the notification object (a `String`); the posting window lives here so a
/// second open window's `ContentView` ignores a rename meant for another.
enum RenameNotificationKey {
    static let window = "window"
}

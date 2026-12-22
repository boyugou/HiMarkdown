import SwiftUI

private struct HiMarkdownWorkspaceFolderAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

enum MarkdownEditorFocus {
    case document, tableCell, elsewhere
}

private struct HiMarkdownEditorFocusKey: FocusedValueKey {
    typealias Value = MarkdownEditorFocus
}

private struct HiMarkdownDocumentOpenKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownTableContextAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownTaskContextAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownCodeBlockContextAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownFormatAvailabilityKey: FocusedValueKey {
    typealias Value = MarkdownFormatAvailability
}

private struct HiMarkdownDocumentFileAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownRecentlyClosedDocumentAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownCloseableDocumentAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownRevertableDocumentAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownSaveableDocumentsAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

private struct HiMarkdownMultipleDocumentsAvailableKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var hiMarkdownDocumentOpen: Bool? {
        get { self[HiMarkdownDocumentOpenKey.self] }
        set { self[HiMarkdownDocumentOpenKey.self] = newValue }
    }

    var hiMarkdownWorkspaceFolderAvailable: Bool? {
        get { self[HiMarkdownWorkspaceFolderAvailableKey.self] }
        set { self[HiMarkdownWorkspaceFolderAvailableKey.self] = newValue }
    }

    var hiMarkdownEditorFocus: MarkdownEditorFocus? {
        get { self[HiMarkdownEditorFocusKey.self] }
        set { self[HiMarkdownEditorFocusKey.self] = newValue }
    }

    var hiMarkdownTableContextAvailable: Bool? {
        get { self[HiMarkdownTableContextAvailableKey.self] }
        set { self[HiMarkdownTableContextAvailableKey.self] = newValue }
    }

    var hiMarkdownTaskContextAvailable: Bool? {
        get { self[HiMarkdownTaskContextAvailableKey.self] }
        set { self[HiMarkdownTaskContextAvailableKey.self] = newValue }
    }

    var hiMarkdownCodeBlockContextAvailable: Bool? {
        get { self[HiMarkdownCodeBlockContextAvailableKey.self] }
        set { self[HiMarkdownCodeBlockContextAvailableKey.self] = newValue }
    }

    var hiMarkdownFormatAvailability: MarkdownFormatAvailability? {
        get { self[HiMarkdownFormatAvailabilityKey.self] }
        set { self[HiMarkdownFormatAvailabilityKey.self] = newValue }
    }

    var hiMarkdownDocumentFileAvailable: Bool? {
        get { self[HiMarkdownDocumentFileAvailableKey.self] }
        set { self[HiMarkdownDocumentFileAvailableKey.self] = newValue }
    }

    var hiMarkdownRecentlyClosedDocumentAvailable: Bool? {
        get { self[HiMarkdownRecentlyClosedDocumentAvailableKey.self] }
        set { self[HiMarkdownRecentlyClosedDocumentAvailableKey.self] = newValue }
    }

    var hiMarkdownCloseableDocumentAvailable: Bool? {
        get { self[HiMarkdownCloseableDocumentAvailableKey.self] }
        set { self[HiMarkdownCloseableDocumentAvailableKey.self] = newValue }
    }

    var hiMarkdownRevertableDocumentAvailable: Bool? {
        get { self[HiMarkdownRevertableDocumentAvailableKey.self] }
        set { self[HiMarkdownRevertableDocumentAvailableKey.self] = newValue }
    }

    var hiMarkdownSaveableDocumentsAvailable: Bool? {
        get { self[HiMarkdownSaveableDocumentsAvailableKey.self] }
        set { self[HiMarkdownSaveableDocumentsAvailableKey.self] = newValue }
    }

    var hiMarkdownMultipleDocumentsAvailable: Bool? {
        get { self[HiMarkdownMultipleDocumentsAvailableKey.self] }
        set { self[HiMarkdownMultipleDocumentsAvailableKey.self] = newValue }
    }
}

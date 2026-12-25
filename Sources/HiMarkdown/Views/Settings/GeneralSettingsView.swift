import AppKit
import EditorKit
import PlatformKit
import SwiftUI

/// General preferences: editor layout defaults, untitled-save default, and
/// restore-last-document toggle. Bound to `EditorPreferences` keys.
struct GeneralSettingsView: View {
    @AppStorage(EditorPreferences.editorWidthKey)
    private var editorWidth = EditorPreferences.defaultEditorWidth
    @AppStorage(EditorPreferences.centerEditorKey)
    private var centerEditor = EditorPreferences.defaultCenterEditor
    @AppStorage(EditorPreferences.fullWidthEditorKey)
    private var fullWidthEditor = EditorPreferences.defaultFullWidthEditor
    @AppStorage(EditorPreferences.outlineVisibleKey)
    private var outlineVisible = EditorPreferences.defaultOutlineVisible
    @AppStorage(EditorPreferences.saveUntitledByDefaultKey)
    private var saveUntitledByDefault = EditorPreferences.defaultSaveUntitledByDefault
    @AppStorage(EditorPreferences.newFileDefaultFolderPathKey)
    private var newFileDefaultFolderPath = EditorPreferences.defaultNewFileDefaultFolderPath
    @AppStorage(EditorPreferences.restoreLastDocumentKey)
    private var restoreLastDocument = EditorPreferences.defaultRestoreLastDocument
    @AppStorage(EditorPreferences.quitWhenLastWindowClosedKey)
    private var quitWhenLastWindowClosed = EditorPreferences.defaultQuitWhenLastWindowClosed
    @AppStorage(EditorPreferences.movedLinksPolicyKey)
    private var movedLinksPolicy = EditorPreferences.defaultMovedLinksPolicy
    @AppStorage(EditorPreferences.imageAssetsFolderNameKey)
    private var imageAssetsFolderName = EditorPreferences.defaultImageAssetsFolderName
    @AppStorage(EditorPreferences.imageInsertBehaviorKey)
    private var imageInsertBehavior = EditorPreferences.defaultImageInsertBehavior
    @AppStorage(EditorPreferences.loadRemoteImagesKey)
    private var loadRemoteImages = EditorPreferences.defaultLoadRemoteImages

    var body: some View {
        Form {
            Section(L("Layout")) {
                LabeledContent(L("Editor Width")) {
                    HStack {
                        Slider(value: $editorWidth, in: EditorPreferences.editorWidthRange, step: 10)
                            .frame(width: 220)
                        Text(EditorPreferences.displayEditorWidth(editorWidth))
                            .monospacedDigit()
                            .frame(minWidth: 64, alignment: .trailing)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .disabled(fullWidthEditor)

                Toggle(L("Center editor column"), isOn: $centerEditor)
                    .disabled(fullWidthEditor)
                Toggle(L("Use full editor width"), isOn: $fullWidthEditor)
                Toggle(L("Show outline sidebar"), isOn: $outlineVisible)
            }

            Section(L("Documents")) {
                Toggle(L("Save untitled documents automatically"), isOn: $saveUntitledByDefault)
                LabeledContent(L("Default folder for new files")) {
                    HStack(spacing: Spacing.medium) {
                        Text(newFileDefaultFolderDisplayName)
                            .foregroundStyle(newFileDefaultFolderPath.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(L("Choose…")) { chooseNewFileDefaultFolder() }
                        if !newFileDefaultFolderPath.isEmpty {
                            Button(L("Use Default")) { clearNewFileDefaultFolder() }
                        }
                    }
                }
                Text(
                    L(
                        "New documents are first saved here. Leave it on Automatic to keep them in the app's managed location until you save them yourself."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Picker(L("When a linked file is renamed or moved"), selection: $movedLinksPolicy) {
                    ForEach(MovedLinksPolicy.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle(L("Reopen windows and documents on launch"), isOn: $restoreLastDocument)
                Toggle(L("Quit when the last window is closed"), isOn: $quitWhenLastWindowClosed)
            }

            Section(L("Images")) {
                Picker(L("When inserting an image"), selection: $imageInsertBehavior) {
                    ForEach(ImageInsertBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }
                LabeledContent(L("Image folder name")) {
                    TextField(
                        "",
                        text: $imageAssetsFolderName,
                        prompt: Text(verbatim: EditorPreferences.defaultImageAssetsFolderName)
                    )
                    .frame(width: 160)
                    .accessibilityLabel(L("Image folder name"))
                }
                .disabled(imageInsertBehavior != .copyToAssetsFolder)
                Toggle(L("Load remote images"), isOn: $loadRemoteImages)
                Text(
                    L(
                        "Fetches images at http and https addresses so they display inline. Each fetch contacts the image's host, which can reveal your IP address and that you opened the document."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            SettingsResetSection(
                confirmationTitle: "Reset General settings to their defaults?"
            ) {
                // Forget the new-file folder's security-scoped bookmark BEFORE
                // resetKeys clears the stored path: resetKeys removes the path key,
                // and the forget is gated on a non-empty path, so doing it after
                // would silently skip and orphan the bookmark.
                if !newFileDefaultFolderPath.isEmpty {
                    SecurityScopedBookmarkStore().forget(URL(
                        fileURLWithPath: newFileDefaultFolderPath,
                        isDirectory: true
                    ))
                }
                EditorPreferences.resetKeys(EditorPreferences.generalResetKeys)
                editorWidth = EditorPreferences.defaultEditorWidth
                centerEditor = EditorPreferences.defaultCenterEditor
                fullWidthEditor = EditorPreferences.defaultFullWidthEditor
                outlineVisible = EditorPreferences.defaultOutlineVisible
                saveUntitledByDefault = EditorPreferences.defaultSaveUntitledByDefault
                newFileDefaultFolderPath = EditorPreferences.defaultNewFileDefaultFolderPath
                restoreLastDocument = EditorPreferences.defaultRestoreLastDocument
                quitWhenLastWindowClosed = EditorPreferences.defaultQuitWhenLastWindowClosed
                movedLinksPolicy = EditorPreferences.defaultMovedLinksPolicy
                imageAssetsFolderName = EditorPreferences.defaultImageAssetsFolderName
                imageInsertBehavior = EditorPreferences.defaultImageInsertBehavior
                loadRemoteImages = EditorPreferences.defaultLoadRemoteImages
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480)
        .padding()
    }

    private var newFileDefaultFolderDisplayName: String {
        guard !newFileDefaultFolderPath.isEmpty else { return L("Automatic") }
        return (newFileDefaultFolderPath as NSString).abbreviatingWithTildeInPath
    }

    /// Presents a directory-only open panel, persists the picked folder's
    /// security-scoped bookmark via `SecurityScopedBookmarkStore`, and records
    /// its path so new untitled documents save there. The path alone never
    /// grants sandbox access; the bookmark resolved at save time does.
    private func chooseNewFileDefaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.title = L("Choose a folder for new files")
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let newPath = url.standardizedFileURL.path
        let previousPath = newFileDefaultFolderPath
        do {
            try SecurityScopedBookmarkStore().remember(url)
            newFileDefaultFolderPath = newPath
            // Once the path moves to a different folder, the previous folder's
            // bookmark is no longer the new-file default; forget it so repeatedly
            // changing the folder doesn't accumulate orphaned security-scoped
            // bookmarks (the reset and clear paths forget it for the same reason).
            if !previousPath.isEmpty, previousPath != newPath {
                SecurityScopedBookmarkStore().forget(URL(fileURLWithPath: previousPath, isDirectory: true))
            }
        } catch {
            AlertPresenter.presentError(error, messageOverride: L("Could not use that folder"))
        }
    }

    private func clearNewFileDefaultFolder() {
        if !newFileDefaultFolderPath.isEmpty {
            SecurityScopedBookmarkStore().forget(URL(fileURLWithPath: newFileDefaultFolderPath, isDirectory: true))
        }
        newFileDefaultFolderPath = EditorPreferences.defaultNewFileDefaultFolderPath
    }
}

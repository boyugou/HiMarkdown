import EditorKit
import MarkdownCore
import PlatformKit
import UIKit

/// The name of the open document. A new note is called "Untitled" until it has a title,
/// then the file follows the title for as long as the note stays open or until the
/// person names it. Tapping the title in the bar renames any document.
extension EditorViewController {
    /// How long the title rests before the file takes it as its name.
    static let namingDelay = Duration.seconds(2)

    /// Called when the document opens. Only a note that nobody named follows its title.
    func startFollowingTitle() {
        followsTitle = Self.isUntitled(document.fileURL) && canRename
        showName()
    }

    /// An outside file that was opened by itself comes without access to its folder, so
    /// the app cannot give it another name.
    var canRename: Bool {
        isDocumentReady && locations.file(at: document.fileURL) == nil
    }

    func showName() {
        let name = document.fileURL.deletingPathExtension().lastPathComponent
        navigationItem.title = followsTitle ? Self.name(fromTitleOf: document.source) ?? name : name
        navigationItem.renameDelegate = canRename ? self : nil
        // The system puts Rename into this menu.
        navigationItem.titleMenuProvider = canRename ? { UIMenu(children: $0) } : nil
    }

    func titleMayHaveChanged() {
        guard followsTitle else { return }
        let old = navigationItem.title
        showName()
        guard navigationItem.title != old else { return }
        namingDelay?.cancel()
        namingDelay = Task { [weak self] in
            try? await Task.sleep(for: Self.namingDelay)
            guard !Task.isCancelled else { return }
            await self?.takeNameFromTitle()
        }
    }

    /// Gives the file the title of the note. The note keeps its present name when it has
    /// no title or when the move fails; its text is not affected either way.
    func takeNameFromTitle() async {
        namingDelay?.cancel()
        guard nameFromTitle != nil else { return }
        _ = await rename(isUnique: false) { self.nameFromTitle }
    }

    /// What the title calls the file, unless that is its name already.
    private var nameFromTitle: String? {
        guard followsTitle, let name = Self.name(fromTitleOf: document.source) else { return nil }
        let current = document.fileURL.deletingPathExtension().lastPathComponent
        return Self.base(of: current, comesFrom: name) ? nil : name
    }

    /// Renames the open file in its folder once nothing else moves, and asks for the name only
    /// then, because an earlier rename can have given it. With `isUnique` false a number is added
    /// when the name is taken; otherwise a taken name is an error.
    private func rename(isUnique: Bool, to name: @escaping @MainActor () -> String?) async -> (any Error)? {
        let renaming = Task {
            await FileMoves.shared.inTurn { () -> (any Error)? in
                guard !self.closesWithItsName, let name = name() else { return nil }
                return await self.moveInTurn(toName: name, isUnique: isUnique)
            }
        }
        self.renaming = renaming
        return await renaming.value
    }

    private func moveInTurn(toName name: String, isUnique: Bool) async -> (any Error)? {
        let file = document.fileURL
        let folder = file.deletingLastPathComponent()
        let target = isUnique
            ? folder.appendingPathComponent(name).appendingPathExtension(file.pathExtension)
            : MyFilesStore().uniqueURL(forBaseName: name, extension: file.pathExtension, in: folder)
        guard target.lastPathComponent != file.lastPathComponent else { return nil }
        let error = await withCheckedContinuation { done in
            document.move(to: target) { done.resume(returning: $0) }
        }
        if error == nil {
            updateLocation()
            updateLinksToItself(from: file, to: target)
            onRename?(file, target)
        }
        return error
    }

    private func updateLinksToItself(from old: URL, to new: URL) {
        var source = isDocumentReady ? controller.source : document.source
        var text = MyFilesStore.text(source, ofNoteRenamedFrom: old, to: new)
        // Another change of the text would end the input of a Chinese or Japanese word.
        guard !text.isLiterallyEqual(to: source), controller.textView.markedTextRange == nil else { return }
        if isDocumentReady {
            // A table cell in which somebody writes keeps its text to itself until it closes, and
            // drops it when the document has changed before.
            controller.commitActiveCellEditor()
            source = controller.source
            text = MyFilesStore.text(source, ofNoteRenamedFrom: old, to: new)
        }
        document.source = text
        document.updateChangeCount(.done)
        takeIn(text)
    }

    static func isUntitled(_ file: URL) -> Bool {
        base(of: file.deletingPathExtension().lastPathComponent, comesFrom: NSLocalizedString("Untitled", comment: ""))
    }

    /// Whether `name` is `base`, or `base` with the number that makes it unique.
    private static func base(of name: String, comesFrom base: String) -> Bool {
        guard name.hasPrefix(base) else { return false }
        let rest = name.dropFirst(base.count)
        return rest.isEmpty || (rest.first == " " && Int(rest.dropFirst()) != nil)
    }

    /// The first line with words, as it reads without Markdown, in the form of a file name.
    static func name(fromTitleOf source: String) -> String? {
        for line in source.split(whereSeparator: \.isNewline).prefix(20) {
            let text = line.drop { $0.isWhitespace || "#>-*+".contains($0) }
            let visible = MarkdownInlineText.visible(in: String(text))
            guard visible.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { continue }
            let name = MarkdownFileNameSanitizer.component(visible)
            guard !name.isEmpty else { continue }
            return shortened(name)
        }
        return nil
    }

    /// Whole words up to a length that reads well in a list and that every file system takes.
    private static func shortened(_ name: String) -> String {
        let limit = 60
        guard name.count > limit else { return name }
        let start = name.prefix(limit)
        let words = name.dropFirst(limit).first == " " ? start : start[..<(start.lastIndex(of: " ") ?? start.endIndex)]
        return words.trimmingCharacters(in: .whitespaces)
    }
}

extension EditorViewController: UINavigationItemRenameDelegate {
    func navigationItemShouldBeginRenaming(_ navigationItem: UINavigationItem) -> Bool { canRename }

    func navigationItem(_ navigationItem: UINavigationItem, didEndRenamingWith title: String) {
        let name = MarkdownFileNameSanitizer.component(title)
        guard !name.isEmpty, canRename else { showName(); return }
        followsTitle = false
        namingDelay?.cancel()
        Task {
            let error = await rename(isUnique: true) { name }
            showName()
            guard let error else { return }
            let alert = UIAlertController(
                title: NSLocalizedString("Couldn\u{2019}t rename the document", comment: ""),
                message: error.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
            present(alert, animated: true)
        }
    }
}

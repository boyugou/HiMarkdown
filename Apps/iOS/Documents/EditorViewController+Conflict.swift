import MarkdownCore
import PlatformKit
import UIKit

/// The same lines can change here and somewhere else: in another window, in another app,
/// or on two devices before a sync service brings them together. The person decides what
/// happens to the versions; nothing is thrown away before.
extension EditorViewController {
    enum VersionChoice { case both, this, other }

    func askAboutVersionsIfNeeded() {
        let isWaiting = document.hasForeignContents
            || (document.documentState.contains(.inConflict) && !hasPostponedConflict)
        guard isDocumentReady, isWaiting, !isLookingAtVersions else { return }
        isLookingAtVersions = true
        Task {
            let versions = await document.otherVersions()
            isLookingAtVersions = false
            // Without every version at hand there is nothing to choose from yet.
            guard let versions, !versions.isEmpty, isDocumentReady,
                  presentedViewController == nil, viewIfLoaded?.window != nil else { return }
            ask(about: versions)
        }
    }

    private func ask(about versions: [OtherDocumentVersion]) {
        let alert = UIAlertController(
            title: NSLocalizedString("This document has two versions", comment: ""),
            message: Self.message(about: versions[0]), preferredStyle: .alert
        )
        func add(_ title: String, _ choice: VersionChoice) {
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                Task { await self?.carryOut(choice, versions) }
            })
        }
        add(NSLocalizedString("Keep Both", comment: "Keep both versions of a document"), .both)
        alert.preferredAction = alert.actions.first
        add(NSLocalizedString("Keep Only This Version", comment: ""), .this)
        if versions.count == 1 { add(NSLocalizedString("Keep Only the Other Version", comment: ""), .other) }
        // A sync service keeps its versions for later. The text in the file cannot wait,
        // because nothing is saved until it is settled.
        if versions.allSatisfy({ $0.storage != nil }) {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Decide Later", comment: ""), style: .cancel) {
                [weak self] _ in self?.hasPostponedConflict = true
            })
        }
        versionQuestion = alert
        present(alert, animated: true)
    }

    private static func message(about version: OtherDocumentVersion) -> String {
        guard version.storage != nil else {
            return NSLocalizedString("The same lines were changed here and somewhere else.", comment: "")
        }
        let when = version.date.map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) }
        switch (version.device, when) {
        case let (device?, when?):
            return String(
                format: NSLocalizedString("It was also changed on \u{201C}%1$@\u{201D} on %2$@.", comment: ""),
                device,
                when
            )
        case let (nil, when?):
            return String(format: NSLocalizedString("It was also changed on another device on %@.", comment: ""), when)
        case let (device?, nil):
            return String(format: NSLocalizedString("It was also changed on \u{201C}%@\u{201D}.", comment: ""), device)
        case (nil, nil):
            return NSLocalizedString("It was also changed on another device.", comment: "")
        }
    }

    private func carryOut(_ choice: VersionChoice, _ versions: [OtherDocumentVersion]) async {
        let title: String, message: String
        do {
            guard let elsewhere = try await settle(choice, versions) else { return }
            title = NSLocalizedString("Both versions were kept", comment: "")
            message = String(
                format: NSLocalizedString("The other one is in My Files as \u{201C}%@\u{201D}.", comment: ""),
                elsewhere.lastPathComponent
            )
        } catch {
            title = NSLocalizedString("Couldn't settle the versions", comment: "")
            message = error.localizedDescription
        }
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }

    /// Carries out the decision. The versions go away only once the text that stays is in
    /// the file. Returns a copy that had to go to My Files instead of beside the document.
    @discardableResult
    func settle(_ choice: VersionChoice, _ versions: [OtherDocumentVersion]) async throws -> URL? {
        if isDocumentReady { controller.commitPendingInput() }
        var elsewhere: URL?
        switch choice {
        case .this: break
        case .both: elsewhere = try await writeCopies(of: versions)
        case .other: try takeText(of: versions[0])
        }
        document.allowReplacing(versions)
        document.updateChangeCount(.done)
        guard await saveNow() else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: document.fileURL])
        }
        await document.forget(versions)
        return elsewhere
    }

    /// Writes each version into a document of its own, beside this one when the app may
    /// write there and in My Files otherwise.
    private func writeCopies(of versions: [OtherDocumentVersion]) async throws -> URL? {
        let file = document.fileURL
        return try await Task.detached(priority: .userInitiated) {
            let store = MyFilesStore()
            let base = file.deletingPathExtension().lastPathComponent
            var elsewhere: URL?
            for version in versions {
                let device = version.device.map(MarkdownFileNameSanitizer.component) ?? ""
                let name = device.isEmpty ? base : "\(base) (\(device))"
                func write(into folder: URL) throws -> URL {
                    try store.createFile(version.contents, named: name, extension: file.pathExtension, in: folder)
                }
                do {
                    _ = try write(into: file.deletingLastPathComponent())
                } catch {
                    elsewhere = try write(into: MyFilesStore.documentsRoot)
                }
            }
            return elsewhere
        }.value
    }

    /// Continues with the other version's text. Undo brings this one back.
    private func takeText(of version: OtherDocumentVersion) throws {
        guard let decoded = MarkdownFileEncoding.decode(version.contents) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        controller.apply(
            replacementRange: NSRange(location: 0, length: (controller.source as NSString).length),
            replacementString: LineEnding.lf.normalizedTextForSaving(decoded.text),
            selectedAfter: NSRange(location: 0, length: 0)
        )
    }
}

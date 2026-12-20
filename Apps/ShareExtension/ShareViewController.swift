import ImageIO
import notify
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private let markdownTypeIdentifier = "net.daringfireball.markdown"
private let markdownFileExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]
private let imageFileExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "tiff", "bmp"]

/// The system presents this controller inside the host's share sheet. Keep the
/// filename field and its keyboard in that presentation's responder chain.
final class ShareViewController: UIViewController {
    private lazy var model = ShareSheetModel(accent: SharedAccentColor.resolved())

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        model.onSave = { [weak self] in self?.save() }
        model.onCancel = { [weak self] in self?.cancel() }
        let host = UIHostingController(rootView: ShareSheetView(model: model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        preferredContentSize = CGSize(width: 480, height: 440)
        extractDraft()
    }

    private func complete() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    private func cancel() {
        guard model.phase != .saving, model.phase != .saved else { return }
        extensionContext?.cancelRequest(withError: NSError(domain: "HiMarkdownShare", code: NSUserCancelledError))
    }

    // MARK: - Content extraction

    private func extractDraft() {
        guard let items = extensionContext?.inputItems, items.count == 1, let item = items.first as? NSExtensionItem,
              let providers = item.attachments, providers.count == 1, let provider = providers.first else {
            model.markUnsupportedIfLoading()
            return
        }
        resolveDraft(from: provider, contributedTitle: item.attributedContentText?.string)
    }

    /// Prefer the original file or image when a provider offers multiple representations.
    private func resolveDraft(from provider: NSItemProvider, contributedTitle: String?) {
        if provider.hasItemConformingToTypeIdentifier(markdownTypeIdentifier) {
            let name = provider.suggestedName
            let fallback: @MainActor @Sendable () -> Void = { [weak self] in
                self?.loadText(provider, typeIdentifier: markdownTypeIdentifier, markdownName: name)
            }
            provider.loadDataRepresentation(forTypeIdentifier: markdownTypeIdentifier) { [weak self] data, _ in
                if let data {
                    let draft = ShareDraft.markdownFile(data, fileName: name)
                    DispatchQueue.main.async { self?.deliver(draft) }
                } else {
                    DispatchQueue.main.async(execute: fallback)
                }
            }
            return
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            loadImage(provider, suggestedTitle: provider.suggestedName ?? contributedTitle)
            return
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            loadURL(provider, contributedTitle: contributedTitle)
            return
        }
        for type in [UTType.plainText.identifier, UTType.text.identifier]
            where provider.hasItemConformingToTypeIdentifier(type) {
            loadText(provider, typeIdentifier: type)
            return
        }
        deliver(nil)
    }

    private func deliver(_ draft: ShareDraft?, thumbnail: CGImage? = nil) {
        guard let draft else { model.markUnsupportedIfLoading(); return }
        model.present(draft, thumbnail: thumbnail.map { UIImage(cgImage: $0) })
    }

    // MARK: - Loaders

    private func loadText(_ provider: NSItemProvider, typeIdentifier: String, markdownName: String? = nil) {
        provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { [weak self] coding, _ in
            let data: Data?
            switch coding {
            case let string as String: data = Data(string.utf8)
            case let url as URL: data = url.isFileURL ? readFile(url) : Data(url.absoluteString.utf8)
            case let bytes as Data: data = bytes
            case let attributed as NSAttributedString: data = Data(attributed.string.utf8)
            default: data = nil
            }
            let draft = data.flatMap { bytes in
                typeIdentifier == markdownTypeIdentifier
                    ? ShareDraft.markdownFile(bytes, fileName: markdownName)
                    : MarkdownFileEncoding.decode(bytes).map { ShareDraft.text($0.text) }
            }
            DispatchQueue.main.async { self?.deliver(draft) }
        }
    }

    private func loadImage(_ provider: NSItemProvider, suggestedTitle: String?) {
        provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, _ in
            let draft: ShareDraft?
            if let url, let data = readFile(url) {
                let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
                draft = .image(data, fileExtension: ext, suggestedTitle: suggestedTitle)
            } else {
                draft = nil
            }
            let thumbnail = draft.flatMap(imageThumbnail)
            DispatchQueue.main.async { self?.deliver(draft, thumbnail: thumbnail) }
        }
    }

    private func loadURL(_ provider: NSItemProvider, contributedTitle: String?) {
        provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] coding, _ in
            let draft: ShareDraft?
            if let url = coding as? URL {
                draft = url.isFileURL ? draftFromFileURL(url) : .url(url.absoluteString, title: contributedTitle)
            } else {
                draft = nil
            }
            let thumbnail = draft.flatMap(imageThumbnail)
            DispatchQueue.main.async { self?.deliver(draft, thumbnail: thumbnail) }
        }
    }

    // MARK: - Save

    private func save() {
        guard model.canSave, let draft = model.draft else { return }
        let base = ShareDraft.sanitizeFileNameComponent(model.fileName)
        let title = base.isEmpty ? nil : base
        model.phase = .saving
        isModalInPresentation = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                guard let inbox = ShareInboxContainer.inboxDirectory() else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try ShareInboxWriter.write(
                    kind: draft.kind,
                    payload: draft.payload,
                    payloadFileExtension: draft.payloadFileExtension,
                    urlString: draft.urlString,
                    linkTitle: draft.kind == .url ? draft.suggestedBaseName : nil,
                    suggestedTitle: title,
                    sourceApp: nil,
                    createdAt: Date(),
                    into: inbox
                )
                notify_post(ShareInboxContainer.itemReadyNotification)
                DispatchQueue.main.async { self?.didSave() }
            } catch {
                DispatchQueue.main.async {
                    self?.isModalInPresentation = false
                    self?.model.phase = .failed
                }
            }
        }
    }

    private func didSave() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        model.phase = .saved
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.complete()
        }
    }
}

/// A shared file URL not already caught by the Markdown/image priority (e.g. a
/// `.txt`): read its bytes and classify by extension. A `nonisolated` free
/// function so it can run inside a loader's `@Sendable` completion; it only reads
/// the file.
private func draftFromFileURL(_ url: URL) -> ShareDraft? {
    let ext = url.pathExtension.lowercased()
    guard let data = readFile(url) else { return nil }
    if imageFileExtensions.contains(ext) {
        return .image(data, fileExtension: ext, suggestedTitle: url.deletingPathExtension().lastPathComponent)
    }
    if markdownFileExtensions.contains(ext) { return .markdownFile(data, fileName: url.lastPathComponent) }
    return MarkdownFileEncoding.decode(data).map { .text($0.text) }
}

private func readFile(_ url: URL) -> Data? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try? Data(contentsOf: url, options: .mappedIfSafe)
}

/// Decode only enough pixels for the 180-point share-sheet preview at 3x.
private func imageThumbnail(_ draft: ShareDraft) -> CGImage? {
    guard draft.kind == .image, let data = draft.payload,
          let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: 540
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

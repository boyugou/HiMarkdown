import PlatformKit
import SwiftUI
import UIKit

/// Drives the share sheet's phases and the editable filename. Owned by
/// `ShareViewController`, which fills it once the shared content is loaded and
/// runs the save / cancel it reports back through the two callbacks.
@MainActor
final class ShareSheetModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case editing
        case saving
        case saved
        case failed
        case unsupported
    }

    @Published var phase: Phase = .loading
    @Published var fileName: String = ""
    @Published private(set) var draft: ShareDraft?
    @Published private(set) var imageThumbnail: UIImage?

    let accent: UIColor
    var onSave: () -> Void = {}
    var onCancel: () -> Void = {}

    init(accent: UIColor) { self.accent = accent }

    /// Fills the sheet with resolved content and moves it to the editing phase.
    func present(_ draft: ShareDraft, thumbnail: UIImage?) {
        self.draft = draft
        self.imageThumbnail = thumbnail
        self.fileName = draft.suggestedBaseName
        self.phase = .editing
    }

    /// Moves to the unsupported phase only while still loading, so a late
    /// extraction failure can't clobber content that already resolved.
    func markUnsupportedIfLoading() {
        if phase == .loading { phase = .unsupported }
    }

    var canSave: Bool { phase == .editing || phase == .failed }
}

/// A compact card the share extension presents over the host app: the app
/// identity, a preview of the shared content, an editable filename, and a filled
/// accent Save button. Copy names only "Hi Markdown" / "My Files" — never the
/// app the content was shared from.
struct ShareSheetView: View {
    @ObservedObject var model: ShareSheetModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Color(uiColor: model.accent) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.top, Spacing.xLarge)
            footer
        }
        .background(Color(uiColor: .systemBackground))
        .tint(accent)
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: Spacing.large) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 40, height: 40)
                .background(
                    accent.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
                )
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(verbatim: "Hi Markdown")
                    .font(.headline)
                Text(NSLocalizedString("Save to My Files", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.xLarge)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            centered { ProgressView() }
        case .unsupported:
            centered {
                statusMessage(
                    systemImage: "doc.questionmark",
                    tint: .secondary,
                    text: NSLocalizedString("This kind of content can't be saved as Markdown.", comment: "")
                )
            }
        case .saving:
            centered { ProgressView() }
        case .saved:
            centered { savedConfirmation }
        case .editing, .failed:
            ScrollView {
                editingContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Spacing.large)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var editingContent: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(NSLocalizedString("File Name", comment: ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: Spacing.xxSmall) {
                    TextField(NSLocalizedString("File Name", comment: ""), text: $model.fileName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                    Text(verbatim: ".md").foregroundStyle(.secondary)
                }
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.large)
                .background(
                    Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
                )
            }
            preview
            if model.phase == .failed {
                statusMessage(
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    text: NSLocalizedString("Couldn't save the document", comment: "")
                )
                .font(.footnote)
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let thumbnail = model.imageThumbnail {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: 180)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
        } else if let draft = model.draft, !draft.preview.isEmpty {
            Text(draft.preview)
                .font(draft.kind == .url ? .callout.monospaced() : .callout)
                .foregroundStyle(draft.kind == .url ? AnyShapeStyle(accent) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(Spacing.large)
                .background(
                    Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous)
                )
        }
    }

    private var savedConfirmation: some View {
        VStack(spacing: Spacing.large) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(accent)
                .scaleEffect(model.phase == .saved ? 1 : 0.5)
                .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.62), value: model.phase)
            Text(NSLocalizedString("Saved to My Files", comment: ""))
                .font(.headline)
        }
    }

    @ViewBuilder private var footer: some View {
        if model.phase != .saved {
            HStack(spacing: Spacing.large) {
                if model.phase == .unsupported {
                    Button { model.onCancel() } label: {
                        Text(NSLocalizedString("Done", comment: "")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button { model.onCancel() } label: {
                        Text(NSLocalizedString("Cancel", comment: "")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.phase == .saving)
                    Button { model.onSave() } label: {
                        Text(NSLocalizedString("Save", comment: "")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canSave)
                }
            }
            .controlSize(.large)
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.large)
        }
    }

    // MARK: - Small builders

    private func centered<V: View>(@ViewBuilder _ inner: () -> V) -> some View {
        VStack { Spacer(); inner(); Spacer() }
            .frame(maxWidth: .infinity)
    }

    private func statusMessage(systemImage: String, tint: Color, text: String) -> some View {
        Label {
            Text(text).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(tint)
        }
        .multilineTextAlignment(.leading)
    }
}

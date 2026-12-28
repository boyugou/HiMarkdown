import PlatformKit
import SwiftUI

/// The code-block language picker: a search field over the supported syntax
/// languages, shown in a popover anchored to a fenced block's bottom-right
/// label. Type to filter, ↑/↓ move the selection, Return applies the selected
/// language, clicking a row applies it, and Escape dismisses. The picker opens
/// on the block's own language, so Return without a choice changes nothing.
/// Choosing a language rewrites the fence info string in place — the raw fence
/// is never revealed.
struct CodeLanguagePickerView: View {
    let allLanguages: [String]
    let popularLanguages: [String]
    let currentLanguage: String?
    let onSelect: (String) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    /// The row the person moved to; nil until then, and again after each
    /// change of the query.
    @State private var movedIndex: Int?
    @FocusState private var fieldFocused: Bool

    private var candidates: [CodeLanguageFilter.Candidate] {
        CodeLanguageFilter.candidates(
            query: query,
            all: CodeLanguageFilter.languages(allLanguages, including: currentLanguage),
            popular: popularLanguages,
            plainTitle: L("Plain (no language)")
        )
    }

    private var selection: Int {
        movedIndex ?? CodeLanguageFilter.initialSelection(in: candidates, query: query, current: currentLanguage)
    }

    var body: some View {
        let candidates = candidates
        let selection = selection
        return VStack(spacing: 0) {
            TextField(L("Language"), text: $query)
                .textFieldStyle(.plain)
                .font(.body)
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.medium)
                .focused($fieldFocused)
                .onSubmit(commitSelected)

            Divider()

            if candidates.isEmpty {
                Text(L("No matches."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: Spacing.xxSmall) {
                            ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                                row(candidate, isSelected: index == selection)
                                    .id(candidate.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { onSelect(candidate.language) }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(index == selection ? [.isButton, .isSelected] : .isButton)
                            }
                        }
                        .padding(.vertical, Spacing.xSmall)
                        .padding(.horizontal, Spacing.xSmall)
                    }
                    .onAppear { scrollToSelection(proxy, anchor: .center) }
                    .onChange(of: query) { _, _ in scrollToSelection(proxy, anchor: .center) }
                    .onChange(of: movedIndex) { _, _ in scrollToSelection(proxy) }
                }
            }
        }
        .frame(width: 232, height: 296)
        .onAppear { fieldFocused = true }
        .onChange(of: query) { _, _ in movedIndex = nil }
        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onExitCommand(perform: onCancel)
    }

    private func moveSelection(_ delta: Int) {
        guard !candidates.isEmpty else { return }
        movedIndex = min(max(0, selection + delta), candidates.count - 1)
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy, anchor: UnitPoint? = nil) {
        guard candidates.indices.contains(selection) else { return }
        proxy.scrollTo(candidates[selection].id, anchor: anchor)
    }

    private func commitSelected() {
        guard candidates.indices.contains(selection) else { return }
        onSelect(candidates[selection].language)
    }

    private func row(_ candidate: CodeLanguageFilter.Candidate, isSelected: Bool) -> some View {
        HStack(spacing: Spacing.medium) {
            Text(candidate.title)
                .foregroundStyle(candidate.isPlain ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if CodeLanguageFilter.isCurrent(candidate, language: currentLanguage) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Spacing.xSmall)
        .padding(.horizontal, Spacing.medium)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.control)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
    }
}

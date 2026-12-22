import PlatformKit
import SwiftUI

/// The code-block language picker: a search field over the supported syntax
/// languages, shown in a popover anchored to a fenced block's bottom-right
/// label. Type to filter, ↑/↓ move the selection, Return applies the selected
/// language, clicking a row applies it, and Escape dismisses. Choosing a
/// language rewrites the fence info string in place — the raw fence is never
/// revealed.
struct CodeLanguagePickerView: View {
    let allLanguages: [String]
    let popularLanguages: [String]
    let currentLanguage: String?
    let onSelect: (String) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var fieldFocused: Bool

    private var candidates: [CodeLanguageFilter.Candidate] {
        CodeLanguageFilter.candidates(
            query: query,
            all: allLanguages,
            popular: popularLanguages,
            plainTitle: L("Plain (no language)")
        )
    }

    /// `selectedIndex` clamped to the current results, which shrink as the query
    /// narrows, so the highlight and Return always target a valid row.
    private var selection: Int {
        candidates.isEmpty ? 0 : min(max(0, selectedIndex), candidates.count - 1)
    }

    private var currentKey: String? {
        currentLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var body: some View {
        VStack(spacing: 0) {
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
                            }
                        }
                        .padding(.vertical, Spacing.xSmall)
                        .padding(.horizontal, Spacing.xSmall)
                    }
                    .onChange(of: selection) { _, sel in
                        if candidates.indices.contains(sel) { proxy.scrollTo(candidates[sel].id) }
                    }
                }
            }
        }
        .frame(width: 232, height: 296)
        .onAppear { fieldFocused = true }
        .onChange(of: query) { _, _ in selectedIndex = 0 }
        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onExitCommand(perform: onCancel)
    }

    private func moveSelection(_ delta: Int) {
        guard !candidates.isEmpty else { return }
        selectedIndex = min(max(0, selection + delta), candidates.count - 1)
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
            if isCurrent(candidate) {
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

    private func isCurrent(_ candidate: CodeLanguageFilter.Candidate) -> Bool {
        if candidate.isPlain {
            return (currentKey?.isEmpty ?? true) || currentKey == CodeFenceLanguageCompletion.explicitPlainTextLanguage
        }
        return candidate.language.lowercased() == currentKey
    }
}

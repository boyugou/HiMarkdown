import Observation
import PlatformKit
import SwiftUI
import UIKit

/// The style at the caret, observed by the panel while the caret moves.
@Observable
final class TextStylePanelModel {
    var state = EditingState()
}

/// Named text styles in place of the keyboard: what the line is, how its words
/// look, and which of them apply at the caret.
struct TextStylePanel: View {
    let model: TextStylePanelModel
    let perform: (EditingAction) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var size = CGSize.zero

    /// An iPhone on its side has little height and room for the four names in one row.
    private var isWide: Bool { size.width >= 560 && !typeSize.isAccessibilitySize }

    /// The rows share the keyboard's height.
    private var rowHeight: CGFloat {
        let rows: CGFloat = isWide ? 3 : 4
        return min(max((size.height - (rows + 1) * Spacing.medium) / rows, 44), 60)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.medium) {
                grid(EditingAction.textStyles, columns: typeSize.isAccessibilitySize ? 1 : isWide ? 4 : 2) {
                    StyleName(action: $0)
                }
                grid(EditingAction.inlineStyles, columns: typeSize.isAccessibilitySize ? 3 : 6) {
                    Image(systemName: $0.symbol).font(.title3)
                }
                grid(EditingAction.blockStyles, columns: typeSize.isAccessibilitySize ? 1 : 2) {
                    Label($0.title, systemImage: $0.symbol).font(.body)
                }
            }
            .padding(Spacing.medium)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
    }

    private func grid(
        _ actions: [EditingAction], columns: Int, @ViewBuilder label: @escaping (EditingAction) -> some View
    ) -> some View {
        let column = GridItem(.flexible(), spacing: Spacing.medium)
        return LazyVGrid(columns: Array(repeating: column, count: columns), spacing: Spacing.medium) {
            ForEach(actions, id: \.self) { action in
                let isActive = model.state.isActive(action)
                Button { perform(action) } label: { label(action) }
                    .buttonStyle(StyleKey(isActive: isActive, height: rowHeight))
                    .disabled(!model.state.allows(action))
                    .accessibilityLabel(action.title)
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer {
                        Label(action.title, systemImage: action.symbol)
                    }
            }
        }
    }
}

/// The name of a text style in that style.
private struct StyleName: View {
    let action: EditingAction

    var body: some View {
        Text(action.title).font(font).minimumScaleFactor(0.6)
    }

    private var font: Font {
        switch action {
        case .heading(1): .title.bold()
        case .heading(2): .title2.bold()
        case .heading(3): .title3.weight(.semibold)
        default: .body
        }
    }
}

private struct StyleKey: ButtonStyle {
    let isActive: Bool
    let height: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .opacity(isEnabled ? 1 : 0.35)
            .padding(.horizontal, Spacing.small)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                RoundedRectangle(cornerRadius: CornerRadius.card)
                    .fill(isActive ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(Color(.tertiarySystemFill)))
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect(cornerRadius: CornerRadius.card))
    }
}

/// Holds the panel where the keyboard was, at the keyboard's height, so the
/// document and the bar stay where they are.
final class TextStyleInputView: UIInputView {
    private let host: UIHostingController<TextStylePanel>
    private let height: NSLayoutConstraint

    init(model: TextStylePanelModel, height: CGFloat, perform: @escaping (EditingAction) -> Void) {
        host = UIHostingController(rootView: TextStylePanel(model: model, perform: perform))
        let view: UIView = host.view
        self.height = view.heightAnchor.constraint(equalToConstant: height)
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        view.backgroundColor = .clear
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            self.height
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setHeight(_ value: CGFloat) { height.constant = value }
}

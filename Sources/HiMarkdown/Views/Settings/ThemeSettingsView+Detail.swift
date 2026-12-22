import PlatformKit
import SwiftUI

struct ThemeBuiltInDetail: View {
    let theme: EditorTheme
    let duplicate: () -> Void
    let export: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text(theme.displayName(localize: L)).font(.title3.bold())
            Text(L("Built-in themes are read-only. Duplicate this theme to create an editable copy."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(L("Duplicate to Customize"), action: duplicate)
                Button(L("Export…"), action: export)
            }
            Spacer()
        }
        .padding(Spacing.xLarge)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ThemeEditableDetail: View {
    let theme: EditorTheme
    let name: Binding<String>
    let appearance: Binding<Int?>
    let color: (ThemeColorToken) -> Binding<Color>
    let duplicate: () -> Void
    let export: () -> Void
    let delete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                TextField(L("Theme name"), text: name)
                    .textFieldStyle(.roundedBorder)

                Picker(L("Appearance"), selection: appearance) {
                    Text(L("Follow System")).tag(Int?.none)
                    Text(L("Light")).tag(Int?.some(0))
                    Text(L("Dark")).tag(Int?.some(1))
                }
                .pickerStyle(.segmented)
                .help(
                    L(
                        "Light/Dark re-skin the whole window to match this theme and let unset colors resolve correctly. Choose the side your background was designed for."
                    )
                )

                ForEach(ThemeColorToken.allCases, id: \.self) { token in
                    ColorPicker(L(label(token)), selection: color(token), supportsOpacity: false)
                }

                HStack {
                    Button(L("Duplicate"), action: duplicate)
                    Button(L("Export…"), action: export)
                    Spacer()
                    Button(role: .destructive, action: delete) {
                        Text(L("Delete Theme"))
                    }
                }
                .padding(.top, Spacing.xSmall)
            }
            .padding(Spacing.xLarge)
        }
    }

    private func label(_ token: ThemeColorToken) -> String {
        switch token {
        case .background: return "Background"
        case .text: return "Text"
        case .heading: return "Headings"
        case .secondaryText: return "Secondary text"
        case .accent: return "Accent"
        case .link: return "Links"
        case .codeBackground: return "Code background"
        case .codeText: return "Code text"
        case .mathSource: return "Math source"
        case .highlight: return "Highlight"
        case .syntaxKeyword: return "Code · keyword"
        case .syntaxString: return "Code · string"
        case .syntaxNumber: return "Code · number"
        case .syntaxComment: return "Code · comment"
        case .syntaxType: return "Code · type"
        case .syntaxAttribute: return "Code · attribute"
        }
    }
}

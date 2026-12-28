import PlatformKit
import SwiftUI

/// The open-source libraries inside the app and their licenses, reached from
/// Help → Acknowledgements…
struct AcknowledgementsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                Text(Acknowledgements.bundled.introduction)
                    .foregroundStyle(.secondary)
                ForEach(Acknowledgements.bundled.libraries) { library in
                    Divider()
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Text(library.name)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text(library.notice)
                            .foregroundStyle(.secondary)
                        Text(library.license)
                            .lineSpacing(Spacing.xxSmall)
                            .padding(.top, Spacing.large)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 620, alignment: .leading)
            .padding(Spacing.xxLarge)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 480, idealWidth: 620, minHeight: 360, idealHeight: 560)
    }
}

/// `Acknowledgements.txt`: an introduction, then one part for each library with
/// its name, its copyright notice and its license.
struct Acknowledgements: Equatable {
    struct Library: Equatable, Identifiable {
        let name: String
        let notice: String
        let license: String
        var id: String { name }
    }

    let introduction: String
    let libraries: [Library]

    static let bundled: Acknowledgements = {
        guard let url = VendoredResource.url("Acknowledgements", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return Acknowledgements(L("Acknowledgements are unavailable."))
        }
        return Acknowledgements(text)
    }()

    init(_ text: String) {
        let parts = text.components(separatedBy: String(repeating: "\u{2500}", count: 40))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        introduction = parts[0]
        libraries = parts.dropFirst().map { part in
            let paragraphs = part.components(separatedBy: "\n\n")
            let heading = paragraphs[0].components(separatedBy: "\n")
            return Library(
                name: heading[0],
                notice: heading.dropFirst().joined(separator: "\n"),
                license: paragraphs.dropFirst().joined(separator: "\n\n")
            )
        }
    }
}

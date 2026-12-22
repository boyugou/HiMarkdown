import PlatformKit
import SwiftUI

/// Shows the license text for every bundled open-source library (MathJax,
/// Mermaid), reached from Help → Acknowledgements…
struct AcknowledgementsView: View {
    var body: some View {
        ScrollView {
            Text(Self.licenseText)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.xxLarge)
        }
        .frame(minWidth: 560, idealWidth: 620, minHeight: 420, idealHeight: 560)
    }

    /// Loaded once per launch; the file is a fixed bundled resource, not
    /// user data, so there is nothing to invalidate or re-read.
    private static let licenseText: String = {
        guard let url = VendoredResource.url("Acknowledgements", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return L("Acknowledgements are unavailable.")
        }
        return text
    }()
}

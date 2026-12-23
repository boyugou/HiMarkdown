import MarkdownExport
import SwiftUI

/// The pages of the PDF files that documents are shared as.
struct PDFSettingsSection: View {
    @State private var setup = PDFPageSetup.stored()

    var body: some View {
        Section {
            Picker(L("Paper Size"), selection: $setup.paper) {
                ForEach(PDFPageSetup.Paper.allCases, id: \.self) { Text($0.displayName) }
            }
            Picker(L("Margins"), selection: $setup.margins) {
                ForEach(PDFPageSetup.Margins.allCases, id: \.self) { Text($0.displayName) }
            }
            Toggle(L("Page Numbers"), isOn: $setup.numbersPages)
            Toggle(L("New Page Before Each Heading 1"), isOn: $setup.startsHeadingsOnNewPage)
        } header: {
            Text(verbatim: "PDF")
        } footer: {
            Text(L("For documents that you share as PDF. A document of one page has no page number."))
        }
        .onChange(of: setup) { _, setup in setup.store() }
    }
}

private extension PDFPageSetup.Paper {
    var displayName: String {
        switch self {
        case .a4: "A4"
        case .usLetter: L("US Letter")
        case .a5: "A5"
        case .usLegal: L("US Legal")
        }
    }
}

private extension PDFPageSetup.Margins {
    var displayName: String {
        switch self {
        case .narrow: L("Narrow")
        case .normal: L("Normal")
        case .wide: L("Wide")
        }
    }
}

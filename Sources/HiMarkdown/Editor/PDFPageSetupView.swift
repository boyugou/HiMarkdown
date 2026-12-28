import MarkdownExport
import SwiftUI

/// The pages of a PDF file, chosen next to its name in the save panel.
struct PDFPageSetupView: View {
    @Bindable var model: PDFPageSetupModel

    var body: some View {
        Form {
            Picker(L("Paper size:"), selection: $model.setup.paper) {
                ForEach(PDFPageSetup.Paper.allCases, id: \.self) { Text($0.displayName) }
            }
            Picker(L("Margins:"), selection: $model.setup.margins) {
                ForEach(PDFPageSetup.Margins.allCases, id: \.self) { Text($0.displayName) }
            }
            Toggle(L("Number the pages"), isOn: $model.setup.numbersPages)
            Toggle(L("Start each Heading 1 on a new page"), isOn: $model.setup.startsHeadingsOnNewPage)
        }
        .formStyle(.columns)
        .fixedSize()
        .padding()
    }
}

@MainActor
@Observable
final class PDFPageSetupModel {
    var setup: PDFPageSetup

    init(setup: PDFPageSetup) {
        self.setup = setup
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

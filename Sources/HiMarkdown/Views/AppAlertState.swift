import Foundation

struct AppAlertState: Equatable {
    private(set) var presentation: AppAlertPresentation?

    var isPresented: Bool {
        presentation != nil
    }

    var title: String {
        presentation?.title ?? L("Document Error")
    }

    var message: String {
        presentation?.message ?? ""
    }

    mutating func present(_ presentation: AppAlertPresentation?) {
        self.presentation = presentation
    }

    mutating func presentIfNotNil(_ presentation: AppAlertPresentation?) {
        guard let presentation else { return }
        self.presentation = presentation
    }

    mutating func updatePresentation(isPresented: Bool) {
        if !isPresented {
            presentation = nil
        }
    }
}

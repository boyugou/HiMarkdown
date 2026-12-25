import EditorKit

extension MovedLinksPolicy {
    var displayName: String {
        switch self {
        case .ask: L("Ask")
        case .update: L("Update links")
        case .leave: L("Leave links unchanged")
        }
    }
}

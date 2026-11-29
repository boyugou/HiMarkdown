import Foundation

extension WorkspaceFileMutation.MutationError: LocalizedError {
    /// A user-facing sentence for the alert's informative text. Without this the
    /// error presenter would fall back to Swift's opaque default enum
    /// description; these name the concrete problem (a taken name, an illegal
    /// name) so the user knows how to correct it.
    var errorDescription: String? {
        switch self {
        case .destinationExists(let url):
            return String(format: L("A file named “%@” already exists."), url.lastPathComponent)
        case .invalidName:
            return L("The name can’t be empty or contain a slash.")
        }
    }
}

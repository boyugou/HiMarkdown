import OSLog

struct AppDiagnostics {
    enum Event: String {
        case launched
        case openedExternalDocument
        case terminationCancelledForUnsavedWindow
        case terminationAllowed
    }

    private let recordEventName: (String) -> Void

    init(record: @escaping (String) -> Void = AppDiagnostics.defaultRecord) {
        self.recordEventName = record
    }

    func record(_ event: Event) {
        recordEventName(event.rawValue)
    }

    private static func defaultRecord(_ eventName: String) {
        logger.info("lifecycle event: \(eventName, privacy: .public)")
    }

    private static let logger = Logger(subsystem: "com.boyugou.himarkdown", category: "AppLifecycle")
}

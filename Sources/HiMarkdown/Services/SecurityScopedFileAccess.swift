import Foundation
import PlatformKit

struct SecurityScopedFileAccess {
    typealias CoordinateAccess = (URL, (URL) throws -> Void) throws -> Void

    private let startAccessing: (URL) -> Bool
    private let stopAccessing: (URL) -> Void
    private let coordinateReading: CoordinateAccess
    private let coordinateWriting: CoordinateAccess

    init(
        startAccessing: @escaping (URL) -> Bool = { $0.startAccessingSecurityScopedResource() },
        stopAccessing: @escaping (URL) -> Void = { $0.stopAccessingSecurityScopedResource() },
        coordinateReading: @escaping CoordinateAccess = SecurityScopedFileAccess.coordinateRead,
        coordinateWriting: @escaping CoordinateAccess = SecurityScopedFileAccess.coordinateWrite
    ) {
        self.startAccessing = startAccessing
        self.stopAccessing = stopAccessing
        self.coordinateReading = coordinateReading
        self.coordinateWriting = coordinateWriting
    }

    func withAccess<T>(to url: URL, _ operation: () throws -> T) rethrows -> T {
        let didStartAccessing = startAccessing(url)
        defer {
            if didStartAccessing {
                stopAccessing(url)
            }
        }

        return try operation()
    }

    func withAccess<T>(to urls: [URL], _ operation: () throws -> T) rethrows -> T {
        let active = urls.filter(startAccessing)
        defer { for url in active.reversed() { stopAccessing(url) } }
        return try operation()
    }

    func withReadAccess<T>(to url: URL, _ operation: (URL) throws -> T) throws -> T {
        try withCoordinatedAccess(to: url, coordinate: coordinateReading, failure: .fileReadUnknown, operation)
    }

    func withWriteAccess<T>(to url: URL, _ operation: (URL) throws -> T) throws -> T {
        try withCoordinatedAccess(to: url, coordinate: coordinateWriting, failure: .fileWriteUnknown, operation)
    }

    private func withCoordinatedAccess<T>(
        to url: URL,
        coordinate: CoordinateAccess,
        failure: CocoaError.Code,
        _ operation: (URL) throws -> T
    ) throws -> T {
        try withoutActuallyEscaping(operation) { escapingOperation in
            try withAccess(to: url) {
                guard !url.isKnownNonregularFile else {
                    throw CocoaError(failure, userInfo: [NSURLErrorKey: url])
                }
                var result: Result<T, Error>?

                try coordinate(url) { coordinatedURL in
                    result = Result {
                        try escapingOperation(coordinatedURL)
                    }
                }

                return try result.requireValue().requireValue()
            }
        }
    }

    private static func coordinateRead(url: URL, operation: (URL) throws -> Void) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinatorError: NSError?
        var operationError: Error?

        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                try operation(coordinatedURL)
            } catch {
                operationError = error
            }
        }

        try throwCoordinatedAccessErrors(operationError: operationError, coordinatorError: coordinatorError)
    }

    private static func coordinateWrite(url: URL, operation: (URL) throws -> Void) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinatorError: NSError?
        var operationError: Error?

        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
            do {
                try operation(coordinatedURL)
            } catch {
                operationError = error
            }
        }

        try throwCoordinatedAccessErrors(operationError: operationError, coordinatorError: coordinatorError)
    }

    private static func throwCoordinatedAccessErrors(operationError: Error?, coordinatorError: NSError?) throws {
        if let operationError {
            throw operationError
        }

        if let coordinatorError {
            throw coordinatorError
        }
    }
}

private extension Result {
    func requireValue() throws -> Success {
        switch self {
        case .success(let value):
            return value
        case .failure(let error):
            throw error
        }
    }
}

private extension Optional {
    func requireValue() throws -> Wrapped {
        guard let value = self else {
            throw CocoaError(.fileReadUnknown)
        }

        return value
    }
}

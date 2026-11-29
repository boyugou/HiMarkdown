import XCTest

/// Benchmark numbers only mean something for the shipping configuration: a
/// debug build is an order of magnitude slower in collection-heavy Swift, so
/// the runner builds in release unless asked otherwise.
final class BenchmarkRunnerConfigurationTests: XCTestCase {
    private func dryRun(_ extraArguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.currentDirectoryURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        process.arguments = ["script/run_benchmarks.sh", "--size", "1 MB", "--operation", "Parse", "--dry-run"]
            + extraArguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return String(decoding: data, as: UTF8.self)
    }

    func testRunnerBuildsInReleaseByDefault() throws {
        let command = try dryRun([])

        XCTAssertTrue(command.contains("-c release"), command)
        XCTAssertTrue(command.contains("-enable-testing"), "release test builds need testing enabled: \(command)")
    }

    func testRunnerCanOptIntoADebugBuild() throws {
        let command = try dryRun(["--debug"])

        XCTAssertTrue(command.contains("-c debug"), command)
        XCTAssertFalse(command.contains("-enable-testing"), command)
    }
}

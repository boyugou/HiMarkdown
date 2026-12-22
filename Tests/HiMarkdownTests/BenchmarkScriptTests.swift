import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Runs the benchmark scripts without starting a benchmark.
final class BenchmarkScriptTests: XCTestCase {
    func testBenchmarkCaptureDryRunForwardsSizeAndOperationFilters() throws {
        let resultsDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownBenchmarkCaptureTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let output = try runScript(
            [
                "script/capture_benchmarks.sh",
                "--size", "5 MB",
                "--operation", "Input Render",
                "--dry-run"
            ],
            environment: ["HIMARKDOWN_BENCHMARK_RESULTS_DIR": resultsDirectory.path]
        )

        XCTAssertContains(output, "dry_run=1")
        XCTAssertContains(output, "git_commit=")
        XCTAssertContains(output, "git_worktree=")
        XCTAssertContains(output, "swift=Apple Swift")
        XCTAssertContains(output, "os_version=macOS")
        XCTAssertContains(output, "machine=")
        XCTAssertContains(output, "benchmark_size=5 MB")
        XCTAssertContains(output, "benchmark_operation=Input Render")
        XCTAssertContains(output, "MarkdownPerformanceBenchmarks/testInputRenderFiveMegabyteBenchmark")
        XCTAssertContains(output, "Benchmark dry run saved to")

        let logs = try FileManager.default.contentsOfDirectory(atPath: resultsDirectory.path)
        XCTAssertEqual(logs.count, 1)
        let logURL = resultsDirectory.appendingPathComponent(try XCTUnwrap(logs.first))
        let log = try String(contentsOf: logURL, encoding: .utf8)
        XCTAssertContains(log, "git_commit=")
        XCTAssertContains(log, "git_worktree=")
        XCTAssertContains(log, "swift=Apple Swift")
        XCTAssertContains(log, "os_version=macOS")
        XCTAssertContains(log, "machine=")
        XCTAssertContains(log, "benchmark_size=5 MB")
        XCTAssertContains(log, "benchmark_operation=Input Render")
        XCTAssertContains(log, "MarkdownPerformanceBenchmarks/testInputRenderFiveMegabyteBenchmark")
    }

    func testBenchmarkRunnerListsTheSwiftPlan() throws {
        let output = try runScript(["script/run_benchmarks.sh", "--list-plan"])
        let expectedLines = [
            ["Hi Markdown benchmark plan", "", "Document sizes:"],
            MarkdownPerformanceBenchmarkPlan.documentSizes.map { "  - \($0.name)" },
            ["", "Operations:"],
            MarkdownPerformanceBenchmarkPlan.operations.map { "  - \($0.name)" }
        ].flatMap { $0 }

        var actualLines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if actualLines.last == "" {
            actualLines.removeLast()
        }
        XCTAssertEqual(actualLines, expectedLines)
    }

    func testBenchmarkRunnerCanDryRunSingleSizeAndOperationFilter() throws {
        let output = try runScript([
            "script/run_benchmarks.sh",
            "--size", "5 MB",
            "--operation", "Input Render",
            "--dry-run"
        ])

        XCTAssertContains(output, "HIMARKDOWN_RUN_BENCHMARKS=1")
        XCTAssertContains(output, "--filter")
        XCTAssertContains(output, "MarkdownPerformanceBenchmarks/testInputRenderFiveMegabyteBenchmark")
        XCTAssertFalse(output.contains("testInputRenderOneMegabyteBenchmark"))
        XCTAssertFalse(output.contains("testInputRenderTenMegabyteBenchmark"))
    }

    func testBenchmarkRunnerRejectsUnknownSizeAndOperationFilters() throws {
        let unknownSize = try runScriptResult([
            "script/run_benchmarks.sh",
            "--size", "2 MB",
            "--dry-run"
        ])
        XCTAssertNotEqual(unknownSize.status, 0)
        XCTAssertContains(unknownSize.stderr, "Unknown benchmark size: 2 MB")

        let unknownOperation = try runScriptResult([
            "script/run_benchmarks.sh",
            "--operation", "Layout",
            "--dry-run"
        ])
        XCTAssertNotEqual(unknownOperation.status, 0)
        XCTAssertContains(unknownOperation.stderr, "Unknown benchmark operation: Layout")
    }

    private func runScript(_ arguments: [String], environment: [String: String] = [:]) throws -> String {
        let result = try runScriptResult(arguments, environment: environment)
        XCTAssertEqual(result.status, 0, result.stderr)
        return result.stdout
    }

    private func runScriptResult(
        _ arguments: [String],
        environment: [String: String] = [:]
    ) throws -> (status: Int32, stdout: String, stderr: String) {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let process = Process()
        process.currentDirectoryURL = packageRoot
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, override in override }

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        // Read both pipes while the process runs. A full pipe would block it,
        // and waiting for it first would then never end. Each `wait()` below
        // follows its `signal()`, so the reads cannot race the writes.
        nonisolated(unsafe) var stdoutData = Data()
        nonisolated(unsafe) var stderrData = Data()
        let stdoutDone = DispatchSemaphore(value: 0)
        let stderrDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            stdoutData = outputPipe.fileHandleForReading.readDataToEndOfFile()
            stdoutDone.signal()
        }
        DispatchQueue.global().async {
            stderrData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            stderrDone.signal()
        }

        try process.run()
        process.waitUntilExit()
        stdoutDone.wait()
        stderrDone.wait()

        let output = String(data: stdoutData, encoding: .utf8) ?? ""
        let errorOutput = String(data: stderrData, encoding: .utf8) ?? ""
        return (process.terminationStatus, output, errorOutput)
    }

    private func XCTAssertContains(
        _ text: String,
        _ expectedSubstring: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            text.contains(expectedSubstring),
            "Expected \(expectedSubstring) in the output",
            file: file,
            line: line
        )
    }
}

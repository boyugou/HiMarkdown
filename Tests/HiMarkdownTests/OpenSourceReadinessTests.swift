import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class OpenSourceReadinessTests: XCTestCase {
    func testRepositoryHasContributionGuide() throws {
        let contributing = try readTextFile("CONTRIBUTING.md")

        XCTAssertContains(contributing, "## Development Workflow")
        XCTAssertContains(contributing, "## Testing")
        XCTAssertContains(contributing, "## Hotspot Policy")
        XCTAssertContains(contributing, "## Architecture Boundaries")
        XCTAssertContains(contributing, "## Pull Request Checklist")
    }

    func testReadmeLinksContributionGuide() throws {
        let readme = try readTextFile("README.md")

        XCTAssertContains(readme, "CONTRIBUTING.md")
    }

    func testReadmeDocumentsPlatformScope() throws {
        let readme = try readTextFile("README.md")

        XCTAssertContains(readme, "iPadOS and iOS, a full second surface")
        XCTAssertContains(readme, "The dedicated touch app lives in `Apps/iOS`")
    }

    func testPlatformScopeExcludesWatchOSCarPlayAndTVOS() throws {
        // The product is a WYSIWYG Markdown editor for macOS, iPadOS, and iOS.
        // watchOS, CarPlay, and tvOS are not editing surfaces (a watch is too
        // small for long-form WYSIWYG; CarPlay admits no text-editor template and
        // editing while driving is disallowed; a TV has no text-entry use), so
        // they are permanent non-goals. This guard fails if a target or framework
        // for any of them is ever added, keeping the scope from quietly widening.
        let projectConfig = try readTextFile("project.yml").lowercased()
        for platformToken in ["watchos", "tvos"] {
            XCTAssertFalse(
                projectConfig.contains(platformToken),
                "project.yml must declare no \(platformToken) target — it is a non-goal"
            )
        }

        let readme = try readTextFile("README.md")
        XCTAssertContains(readme, "No watchOS, CarPlay, or tvOS app")

        let forbiddenFrameworks = ["WatchKit", "ClockKit", "CarPlay", "TVUIKit", "TVMLKit"]
        let productionSwift = try gitTrackedFiles().filter {
            $0.hasSuffix(".swift") && ($0.hasPrefix("Sources/") || $0.hasPrefix("Apps/"))
        }
        for path in productionSwift {
            let contents = try readTextFile(path)
            for framework in forbiddenFrameworks {
                XCTAssertFalse(
                    contents.contains("import \(framework)"),
                    "\(path) imports \(framework); watchOS/CarPlay/tvOS are non-goals"
                )
            }
        }
    }

    func testIOSDocumentStorageExposesAnAppOwnedLocalStore() throws {
        // The "My Files" local store is delivered by Info.plist keys, not app
        // code: the document browser plus an app-owned, Files-visible Documents
        // folder. This guards that foundation so a project.yml edit can't quietly
        // drop the on-device store (the iCloud half is added with a provisioned
        // container; see docs/ios-my-files.md).
        let projectConfig = try readTextFile("project.yml")
        for key in ["UISupportsDocumentBrowser", "LSSupportsOpeningDocumentsInPlace", "UIFileSharingEnabled"] {
            XCTAssertContains(projectConfig, key)
        }
    }

    func testSwiftFilesStayBelowHotspotSizeBudget() throws {
        let contributing = try readTextFile("CONTRIBUTING.md")
        let trackedSwiftFiles = try gitTrackedFiles().filter { $0.hasSuffix(".swift") }
        var oversizedProductionFiles: [String] = []
        var oversizedTestFiles: [String] = []

        XCTAssertContains(contributing, "split new logic into colocated focused files")
        XCTAssertContains(contributing, "line-count ceilings")

        for path in trackedSwiftFiles {
            let lineCount = try readTextFile(path).components(separatedBy: .newlines).count
            if path.hasPrefix("Sources/"), lineCount > 700 {
                oversizedProductionFiles.append("\(path): \(lineCount) lines")
            } else if path.hasPrefix("Tests/"), lineCount > 2_600 {
                oversizedTestFiles.append("\(path): \(lineCount) lines")
            }
        }

        XCTAssertTrue(
            oversizedProductionFiles.isEmpty,
            "Split or refactor production Swift hotspots before they exceed 700 lines: \(oversizedProductionFiles.joined(separator: "\n"))"
        )
        XCTAssertTrue(
            oversizedTestFiles.isEmpty,
            "Split oversized test files before they become review bottlenecks: \(oversizedTestFiles.joined(separator: "\n"))"
        )
    }

    func testScreenshotReadinessDocsAvoidPlaceholderMarketingAssets() throws {
        let readme = try readTextFile("README.md")
        let appStoreMetadata = try readTextFile("Packaging/AppStoreMetadata.md")

        // The repository ships no standalone screenshots directory: real capture
        // standards live with the App Store metadata draft, and the README points
        // readers at real sample documents rather than a placeholder assets folder.
        XCTAssertFalse(readme.localizedCaseInsensitiveContains("placeholder location"))
        XCTAssertFalse(readme.localizedCaseInsensitiveContains("empty or missing"))
        XCTAssertContains(appStoreMetadata, "## Screenshot Plan")
        XCTAssertContains(appStoreMetadata, "Real app UI")
        XCTAssertContains(appStoreMetadata, "realistic Markdown document")
        XCTAssertContains(appStoreMetadata, "no placeholder or lorem ipsum")
    }

    func testEditorPlaceholderCopyUsesLocalizationHelper() throws {
        let configuration = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Configuration.swift")
        let navigation = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+NavigationCommands.swift")

        XCTAssertContains(configuration, #"placeholderText = L("Start writing in Markdown…")"#)
        XCTAssertContains(navigation, #"placeholderString = L("Line number")"#)
    }

    func testDocumentationUsesNativeEllipsisForMenuLabels() throws {
        let documentedMenuPaths = try gitTrackedFiles().filter {
            $0 == "README.md" || $0 == "CONTRIBUTING.md" || ($0.hasPrefix("docs/") && $0.hasSuffix(".md"))
        }
        var staleMenuReferences: [String] = []
        let menuLabelPattern = try NSRegularExpression(
            pattern: #"(?:`(?:File|Export|Edit|Format|Paragraph|View|Theme|Window)[^`\n]*\.\.\.[^`\n]*`|→\s*`[^`\n]*\.\.\.[^`\n]*`)"#
        )

        for path in documentedMenuPaths {
            let text = try readTextFile(path)
            for (index, line) in text.components(separatedBy: .newlines).enumerated() {
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                if menuLabelPattern.firstMatch(in: line, range: range) != nil {
                    staleMenuReferences.append("\(path):\(index + 1): \(line)")
                }
            }
        }

        XCTAssertTrue(
            staleMenuReferences.isEmpty,
            "Use the native macOS ellipsis glyph in documented menu labels: \(staleMenuReferences.joined(separator: "\n"))"
        )
    }

    func testBenchmarkCaptureWorkflowIsDocumentedAndIgnored() throws {
        let readme = try readTextFile("README.md")
        let contributing = try readTextFile("CONTRIBUTING.md")
        let gitignore = try readTextFile(".gitignore")

        XCTAssertFileExists("script/run_benchmarks.sh")
        XCTAssertFileExists("script/capture_benchmarks.sh")
        XCTAssertContains(readme, "./script/run_benchmarks.sh --list-plan")
        XCTAssertContains(readme, "./script/capture_benchmarks.sh")
        XCTAssertContains(readme, "./script/capture_benchmarks.sh --dry-run")
        XCTAssertContains(readme, "./script/capture_benchmarks.sh --size \"5 MB\" --operation \"Input Render\"")
        XCTAssertContains(readme, "Git commit")
        XCTAssertContains(readme, "working tree was clean")
        XCTAssertContains(contributing, "./script/capture_benchmarks.sh")
        XCTAssertContains(contributing, "./script/capture_benchmarks.sh --dry-run")
        XCTAssertContains(contributing, "./script/capture_benchmarks.sh --size \"5 MB\" --operation \"Input Render\"")
        XCTAssertContains(contributing, "Git commit")
        XCTAssertContains(contributing, "working-tree state")
        XCTAssertContains(gitignore, "/BenchmarkResults/")
    }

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

    func testBenchmarkRunnerListsCurrentPlanWithoutRunningHeavySuite() throws {
        let output = try runScript(["script/run_benchmarks.sh", "--list-plan"])

        XCTAssertContains(output, "Hi Markdown benchmark plan")
        for size in MarkdownPerformanceBenchmarkPlan.documentSizes.map(\.name) {
            XCTAssertContains(output, size)
        }
        for operation in MarkdownPerformanceBenchmarkPlan.operations.map(\.name) {
            XCTAssertContains(output, operation)
        }
    }

    func testBenchmarkRunnerListPlanUsesSwiftBenchmarkPlanAsSourceOfTruth() throws {
        let script = try readTextFile("script/run_benchmarks.sh")

        XCTAssertFalse(script.contains("SIZES=("))
        XCTAssertFalse(script.contains("OPERATIONS=("))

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

    func testLongDocumentBenchmarksDoNotSwallowFileIOErrors() throws {
        let benchmarks = try readTextFile("Tests/HiMarkdownTests/MarkdownPerformanceBenchmarks.swift")

        XCTAssertFalse(benchmarks.contains("try? service.load"))
        XCTAssertFalse(benchmarks.contains("try? service.save"))
        XCTAssertContains(benchmarks, "throw capturedError")
    }

    func testSpellCheckExclusionsStayInRenderedStorageNotLayoutManagerTemporaryAttributes() throws {
        let rendererSpellCheck = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+SpellCheck.swift")
        let renderingApplication = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderingApplication.swift")

        XCTAssertContains(rendererSpellCheck, "addAttribute(.spellingState")
        XCTAssertFalse(rendererSpellCheck.contains("removeTemporaryAttribute"))
        XCTAssertFalse(rendererSpellCheck.contains("addTemporaryAttribute"))
        XCTAssertFalse(renderingApplication.contains("removeTemporaryAttribute"))
        XCTAssertFalse(renderingApplication.contains("addTemporaryAttribute"))
    }

    func testRenderingApplicationKeepsExpansionPolicySplitOut() throws {
        let renderingApplication = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderingApplication.swift")
        let expansionPolicy = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderExpansion.swift")
        let renderWindows = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderWindows.swift")

        XCTAssertContains(renderWindows, "renderExpansionRange")
        XCTAssertFalse(renderingApplication.contains("func renderedTableRange"))
        XCTAssertFalse(renderingApplication.contains("var isRenderedTableRow"))
        XCTAssertContains(expansionPolicy, "func renderExpansionRange")
        XCTAssertContains(expansionPolicy, "func renderedTableRange")
        XCTAssertContains(expansionPolicy, "var isRenderedTableRow")
        XCTAssertLessThanOrEqual(renderingApplication.split(separator: "\n").count, 280)
    }

    func testHTMLExporterKeepsSupportCodeSplitOut() throws {
        let exporter = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter.swift")
        let document = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter+Document.swift")
        let support = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter+Support.swift")

        XCTAssertContains(document, "defaultCSS")
        XCTAssertFalse(exporter.contains("func escapeHTML"))
        XCTAssertFalse(exporter.contains("let defaultCSS ="))
        XCTAssertContains(support, "func escapeHTML")
        XCTAssertContains(support, "func escapeAttribute")
        XCTAssertContains(support, "let defaultCSS")
        XCTAssertLessThanOrEqual(exporter.split(separator: "\n").count, 380)
    }

    func testHTMLExporterKeepsDocumentAssemblySplitOut() throws {
        let exporter = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter.swift")
        let document = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter+Document.swift")

        XCTAssertContains(exporter, "enum MarkdownHTMLExporter")
        XCTAssertContains(exporter, "static func htmlBody")
        XCTAssertFalse(exporter.contains("static func htmlDocument"))
        XCTAssertContains(document, "static func htmlDocument")
        XCTAssertContains(document, "styleBlock")
        XCTAssertContains(document, "mathJaxHead")
        XCTAssertContains(document, "mermaidHead")
        XCTAssertLessThanOrEqual(exporter.split(separator: "\n").count, 290)
    }

    func testHTMLExporterKeepsTableRenderingSplitOut() throws {
        let exporter = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter.swift")
        let tables = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter+Tables.swift")

        XCTAssertContains(exporter, "MarkdownHTMLTableRenderer")
        XCTAssertFalse(exporter.contains("func splitTableRow"))
        XCTAssertFalse(exporter.contains("func padCells"))
        XCTAssertContains(tables, "struct MarkdownHTMLTableRenderer")
        XCTAssertContains(tables, "func renderTable")
        // Row splitting is shared with the DOCX exporter.
        XCTAssertContains(tables, "MarkdownExportTableRowSplitter.splitTableRow")
        XCTAssertLessThanOrEqual(exporter.split(separator: "\n").count, 320)
    }

    func testHTMLExporterKeepsListRunCollectionSplitOut() throws {
        let lists = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter+Lists.swift")
        let listRuns = try readTextFile("Sources/MarkdownExport/MarkdownHTMLExporter+ListRuns.swift")

        XCTAssertContains(lists, "renderNestedList")
        XCTAssertContains(lists, "ListEntry")
        XCTAssertFalse(lists.contains("func collectListRun"))
        XCTAssertFalse(lists.contains("func leadingWhitespace"))
        XCTAssertFalse(lists.contains("func orderedStart"))
        XCTAssertContains(listRuns, "func collectListRun")
        XCTAssertContains(listRuns, "func leadingWhitespace")
        XCTAssertContains(listRuns, "func orderedStart")
        XCTAssertContains(listRuns, "func listMarker")
        XCTAssertLessThanOrEqual(lists.split(separator: "\n").count, 230)
    }

    func testBenchmarkDocumentationMatchesCurrentOperationPlan() throws {
        let readme = try readTextFile("README.md").lowercased()
        let architecture = try readTextFile("docs/architecture.md").lowercased()
        let operationNames = MarkdownPerformanceBenchmarkPlan.operations.map { $0.name.lowercased() }

        for operationName in operationNames {
            XCTAssertContains(readme, operationName)
            XCTAssertContains(architecture, operationName)
        }
    }

    func testArchitectureDocumentsCurrentBenchmarkSizeCoverage() throws {
        let architecture = try readTextFile("docs/architecture.md")

        for size in MarkdownPerformanceBenchmarkPlan.documentSizes.map(\.name) {
            XCTAssertContains(architecture, size)
        }
        XCTAssertContains(
            architecture,
            "parse, render, redundant render, load, save, search, scroll, input, input render, live input render, edit invalidation, render application, delete, statistics, selection render, return key, open, live input render end, and typing sweep"
        )
        XCTAssertFalse(architecture.contains("1 MB parser and renderer workloads"))
    }

    func testRepositoryHasApacheLicense() throws {
        let license = try readTextFile("LICENSE")

        XCTAssertContains(license, "Apache License")
        XCTAssertContains(license, "Version 2.0, January 2004")

        let notice = try readTextFile("NOTICE")
        XCTAssertContains(notice, "Hi Markdown")
        XCTAssertContains(notice, "Apache License, Version 2.0")
    }

    func testRepositoryDoesNotMentionProhibitedExternalBrand() throws {
        // Hard legal rule: no third-party product brand name may appear anywhere
        // in the repository's text. The deny-list is assembled at runtime from
        // fragments so this guard file holds none of the forbidden literals.
        let prohibitedBrands: [String] = [
            "Typ" + "ora",
            "Git" + "Hub",
            "Git" + "Lab",
            "Sol" + "arized",
            "markdown" + "-it",
        ].map { $0.lowercased() }

        // Tokens that legitimately contain a deny-listed substring and are not a
        // product-brand mention. They are removed from each file's text before the
        // brand scan so they cannot trip it:
        //   - Bundled third-party libraries the editor ships (their names, license
        //     headers, and source URLs appear verbatim in the bundle blobs).
        //   - The project's own hosting and continuous-integration paths — a URL
        //     host and a fixed CI directory name, not brand prose.
        let allowedTokens: [String] = [
            "MathJax",
            "Mermaid",
            "github.com",
            "github.io",
            ".github/",
        ].map { $0.lowercased() }

        var offenders: [String] = []
        for relativePath in try gitTrackedFiles() {
            // Binary files (icons, etc.) are not UTF-8 readable — skip them.
            guard let contents = try? readTextFile(relativePath) else { continue }
            // Case-insensitive so lowercase path/identifier forms are caught too.
            var scrubbed = contents.lowercased()
            for allowed in allowedTokens {
                scrubbed = scrubbed.replacingOccurrences(of: allowed, with: " ")
            }
            for brand in prohibitedBrands where scrubbed.contains(brand) {
                offenders.append("\(relativePath) [\(brand)]")
            }
        }
        XCTAssertTrue(
            offenders.isEmpty,
            "No prohibited third-party brand name may appear in the repository. Found in: \(offenders.joined(separator: ", "))"
        )
    }

    func testRepositoryDoesNotTrackPlatformMetadataFiles() throws {
        let trackedFiles = try gitTrackedFiles()
        let metadataNames: Set<String> = [".DS_Store", "Thumbs.db", "desktop.ini"]

        for trackedFile in trackedFiles {
            XCTAssertFalse(
                metadataNames.contains(URL(fileURLWithPath: trackedFile).lastPathComponent),
                "Repository should not track platform metadata file: \(trackedFile)"
            )
        }
    }

    func testReadmeLinksLicense() throws {
        let readme = try readTextFile("README.md")

        XCTAssertContains(readme, "LICENSE")
    }

    func testReadmeCoversPublicReleaseSections() throws {
        let readme = try readTextFile("README.md")

        XCTAssertContains(readme, "## Features")
        XCTAssertContains(readme, "## Continuous Integration")
        XCTAssertContains(readme, "### Syntax and Rendering")
        XCTAssertContains(readme, "### Editing")
        XCTAssertContains(readme, "### Workspace and Views")
        XCTAssertContains(readme, "### File Reliability")
        XCTAssertContains(readme, "### Export")
        XCTAssertContains(readme, "## Non-goals")
        XCTAssertContains(readme, "## Status")
        XCTAssertContains(readme, "swift test")
        XCTAssertContains(readme, "swift run")
        XCTAssertContains(readme, "./script/build_and_run.sh")
        XCTAssertContains(readme, "./script/run_benchmarks.sh")
        XCTAssertContains(readme, ".github/workflows/ci.yml")
        XCTAssertContains(readme, "Apache License 2.0")
    }

    func testBuildAndRunScriptSerializesBundleStaging() throws {
        let script = try readTextFile("script/build_and_run.sh")

        XCTAssertContains(script, #"LOCK_DIR="$DIST_DIR/.build_and_run.lock""#)
        XCTAssertContains(script, "acquire_run_lock")
        XCTAssertContains(script, "mkdir \"$LOCK_DIR\"")
        XCTAssertContains(script, "trap release_run_lock EXIT")
        XCTAssertContains(script, "release_run_lock")
        XCTAssertFalse(
            script.contains("/bin/rm -rf \"$APP_BUNDLE\"\n  /bin/mkdir -p \"$APP_BUNDLE"),
            "Bundle staging must not run without the script-level lock; parallel verification can observe a half-staged app."
        )
    }

    func testRepositoryHasMacOSContinuousIntegrationWorkflow() throws {
        let workflow = try readTextFile(".github/workflows/ci.yml")

        XCTAssertContains(workflow, "name: CI")
        XCTAssertContains(workflow, "pull_request:")
        XCTAssertContains(workflow, "branches:")
        XCTAssertContains(workflow, "main")
        XCTAssertContains(workflow, "runs-on: macos-latest")
        XCTAssertContains(workflow, "timeout-minutes: 30")
        XCTAssertContains(workflow, "actions/checkout@v4")
        XCTAssertContains(workflow, "swift build")
        XCTAssertContains(workflow, "swift test")
        XCTAssertContains(workflow, "./script/app_store_preflight.sh --skip-tests")
    }

    func testContributingCoversPublicReleaseSections() throws {
        let contributing = try readTextFile("CONTRIBUTING.md")

        XCTAssertContains(contributing, "## Architecture Notes")
        XCTAssertContains(contributing, "## Adding new Markdown syntax")
        XCTAssertContains(contributing, "## Hotspot Policy")
        XCTAssertContains(contributing, "## Code Style")
        XCTAssertContains(contributing, "## Commit Messages")
        XCTAssertContains(contributing, "## Repository Layout")
        XCTAssertContains(contributing, "MarkdownSpan.Kind")
        XCTAssertContains(contributing, "MarkdownBlock.Kind")
        XCTAssertContains(contributing, "MarkdownAttributeRenderer.swift")
        XCTAssertContains(contributing, "MarkdownEditorView.swift")
        XCTAssertContains(contributing, "MarkdownInlineEdit.swift")
        XCTAssertContains(contributing, "MarkdownBlockEdit.swift")
        XCTAssertContains(contributing, "MarkdownSyntax.swift")
        XCTAssertContains(contributing, "swift test")
    }

    func testArchitectureDocumentsSourceToPresentationMappingModel() throws {
        let architecture = try readTextFile("docs/architecture.md")

        XCTAssertContains(architecture, "## Source-to-Presentation Mapping")
        XCTAssertContains(architecture, "source string is the storage model")
        XCTAssertContains(architecture, "presentation is derived")
        XCTAssertContains(architecture, "stable source ranges")
        XCTAssertContains(architecture, "visible projection")
        XCTAssertContains(architecture, "editing command must produce a Markdown source edit")
        XCTAssertContains(architecture, "must not persist rendered text")
    }

    func testArchitectureDocumentsCurrentParserCoverageAndMetadataModel() throws {
        let architecture = try readTextFile("docs/architecture.md")

        XCTAssertContains(architecture, "front matter")
        XCTAssertContains(architecture, "HTML comments")
        XCTAssertContains(architecture, "reference definitions")
        XCTAssertContains(architecture, "visually de-emphasized")
        XCTAssertContains(architecture, "inline parsing exclusion zones")
    }

    func testEditorBridgeFileKeepsAppKitTextViewSplitOut() throws {
        let editorBridge = try readTextFile("Sources/HiMarkdown/Editor/MarkdownEditorView.swift")
        let textViewContainer = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer.swift")

        XCTAssertFalse(editorBridge.contains("final class MarkdownTextView: NSTextView"))
        XCTAssertFalse(editorBridge.contains("final class MarkdownTextViewContainer"))
        XCTAssertFalse(editorBridge.contains("NSTextViewDelegate"))
        XCTAssertContains(textViewContainer, "final class MarkdownTextViewContainer")
        XCTAssertContains(textViewContainer, "let contentStorage = NSTextContentStorage()")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownEditorCoordinator.swift")
        XCTAssertLessThanOrEqual(editorBridge.split(separator: "\n").count, 60)
        // Ceiling bumped for the incremental-derived-state splice's new stored
        // properties (lastRenderedMathBlockRanges/CodeExclusionRanges/
        // MathRegionRanges, derivedStateSpliceCount) — Swift extensions cannot
        // declare stored properties, so unlike a logic overflow this cannot be
        // extracted into a colocated file; it must live on the class itself.
        XCTAssertLessThanOrEqual(textViewContainer.split(separator: "\n").count, 330)
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+Drawing.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+CodeBlockDrawing.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+CodeLineNumbers.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+MathPreviewOverlays.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+BlockImageGlyphs.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+InlineImageGlyphs.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+ContextMenu.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Editor/MarkdownTextView+InputEvents.swift")

        let textView = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView.swift")
        let textViewInputEvents = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+InputEvents.swift")
        let textViewDrawing = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+Drawing.swift")
        let textViewCodeBlockDrawing = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+CodeBlockDrawing.swift")
        let textViewCodeLineNumbers = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+CodeLineNumbers.swift")
        let textViewMathPreviewOverlays = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+MathPreviewOverlays.swift")
        let textViewBlockImageGlyphs = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+BlockImageGlyphs.swift")
        let textViewGlyphOverlays = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+GlyphOverlays.swift")
        let textViewInlineImageGlyphs = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+InlineImageGlyphs.swift")
        let textViewContextMenu = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+ContextMenu.swift")
        XCTAssertLessThanOrEqual(textView.split(separator: "\n").count, 200)
        XCTAssertLessThanOrEqual(textViewInputEvents.split(separator: "\n").count, 140)
        XCTAssertContains(textViewInputEvents, "override func insertText")
        XCTAssertContains(textViewInputEvents, "override func scrollWheel")
        XCTAssertFalse(textView.contains("override func insertText"))
        XCTAssertFalse(textView.contains("override func scrollWheel"))
        XCTAssertContains(textViewContextMenu, "appendWritingContextMenuItems")
        XCTAssertContains(textViewContextMenu, "appendTableMenuItems")
        XCTAssertFalse(textViewDrawing.contains("func drawCodeBlockPanels"))
        XCTAssertFalse(textViewDrawing.contains("func drawCodeBlockLineNumbers"))
        XCTAssertFalse(textViewCodeBlockDrawing.contains("func drawCodeBlockLineNumbers"))
        XCTAssertFalse(textViewGlyphOverlays.contains("func drawMathPreviews"))
        XCTAssertFalse(textViewGlyphOverlays.contains("func drawInlineImageGlyphs"))
        XCTAssertFalse(textViewGlyphOverlays.contains("func drawBlockImageGlyphs"))
        XCTAssertContains(textViewCodeLineNumbers, "func drawCodeBlockLineNumbers")
        XCTAssertContains(textViewCodeLineNumbers, "func drawCodeLineNumber")
        XCTAssertContains(textViewCodeBlockDrawing, "func drawCodeBlockPanels")
        XCTAssertContains(textViewCodeBlockDrawing, "renderableGlyphRange(forCharacterRange:")
        XCTAssertContains(textViewMathPreviewOverlays, "func drawMathPreviews")
        XCTAssertContains(textViewMathPreviewOverlays, "func activeMathPreviewLayout")
        XCTAssertContains(textViewBlockImageGlyphs, "func drawBlockImageGlyphs")
        XCTAssertContains(textViewBlockImageGlyphs, "func blockImageGlyphCarrierRange")
        XCTAssertContains(textViewInlineImageGlyphs, "func drawInlineImageGlyphs")
        XCTAssertLessThanOrEqual(textViewDrawing.split(separator: "\n").count, 160)
        XCTAssertLessThanOrEqual(textViewCodeBlockDrawing.split(separator: "\n").count, 235)
        XCTAssertLessThanOrEqual(textViewGlyphOverlays.split(separator: "\n").count, 215)
        XCTAssertLessThanOrEqual(textViewBlockImageGlyphs.split(separator: "\n").count, 90)
        XCTAssertLessThanOrEqual(textViewInlineImageGlyphs.split(separator: "\n").count, 60)
        XCTAssertLessThanOrEqual(textViewMathPreviewOverlays.split(separator: "\n").count, 100)
    }

    func testContentViewKeepsDocumentPanelPresentationSplitOut() throws {
        let contentView = try readTextFile("Sources/HiMarkdown/Views/ContentView.swift")
        let documentCommands = try readTextFile("Sources/HiMarkdown/Views/ContentView+DocumentCommands.swift")
        let openPresenter = try readTextFile("Sources/HiMarkdown/Views/OpenDocumentPanelPresenter.swift")
        let savePresenter = try readTextFile("Sources/HiMarkdown/Views/SaveDocumentPanelPresenter.swift")

        XCTAssertFalse(contentView.contains("NSOpenPanel()"))
        XCTAssertFalse(contentView.contains("NSSavePanel()"))
        XCTAssertContains(contentView, "OpenDocumentPanelPresenter")
        XCTAssertContains(contentView, "SaveDocumentPanelPresenter")
        XCTAssertContains(documentCommands, "func openDocument()")
        XCTAssertContains(documentCommands, "func saveCurrentDocument()")
        let revert = try readTextFile("Sources/HiMarkdown/Views/ContentView+Revert.swift")
        XCTAssertContains(revert, "func revertDocument()")
        XCTAssertContains(openPresenter, "NSOpenPanel()")
        XCTAssertContains(savePresenter, "NSSavePanel()")
        XCTAssertLessThanOrEqual(contentView.split(separator: "\n").count, 210)
        XCTAssertLessThanOrEqual(documentCommands.split(separator: "\n").count, 120)
    }

    func testContentViewKeepsAlertStateSplitOut() throws {
        let contentView = try readTextFile("Sources/HiMarkdown/Views/ContentView.swift")
        let alertState = try readTextFile("Sources/HiMarkdown/Views/AppAlertState.swift")
        let lifecycle = try readTextFile("Sources/HiMarkdown/Views/ContentView+Lifecycle.swift")
        let externalChangeScan = try readTextFile("Sources/HiMarkdown/Views/ContentView+ExternalChangeScan.swift")

        XCTAssertFalse(contentView.contains("@State private var activeAlert"))
        XCTAssertFalse(contentView.contains("AppAlertPresentation?"))
        XCTAssertContains(contentView, "AppAlertState")
        XCTAssertContains(alertState, "struct AppAlertState")
        XCTAssertContains(alertState, "func updatePresentation(isPresented: Bool)")
        // The external-change scan (off-main probe + on-main scanner apply) is
        // its own colocated file, not inline in the general lifecycle grab-bag.
        XCTAssertContains(externalChangeScan, "func checkForExternalFileChanges()")
        XCTAssertContains(lifecycle, "func requestAutoSave(for document: MarkdownDocument)")
        XCTAssertContains(lifecycle, "func restoreStartupDocumentIfAvailable()")
        XCTAssertLessThanOrEqual(contentView.split(separator: "\n").count, 210)
        XCTAssertLessThanOrEqual(lifecycle.split(separator: "\n").count, 145)
        XCTAssertLessThanOrEqual(externalChangeScan.split(separator: "\n").count, 90)
    }

    func testBlockEditingKeepsMarkerParsingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let markerParser = try readTextFile("Sources/EditorKit/MarkdownBlockMarkerParser.swift")

        XCTAssertFalse(blockEditor.contains("NSRegularExpression"))
        XCTAssertContains(blockEditor, "MarkdownBlockMarkerParser")
        XCTAssertContains(markerParser, "enum MarkdownBlockMarkerParser")
        XCTAssertContains(markerParser, "orderedListMarker")
        XCTAssertContains(markerParser, "taskListCheckbox")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 880)
    }

    func testBlockEditingKeepsHardLineBreakEditingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let hardLineBreakEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+HardLineBreak.swift")

        XCTAssertFalse(blockEditor.contains("hardLineBreakContinuationPrefix"))
        XCTAssertFalse(blockEditor.contains("hardBreakSpacesRange"))
        XCTAssertContains(hardLineBreakEditor, "hardLineBreakEdit")
        XCTAssertContains(hardLineBreakEditor, "hardLineBreakBackwardDeletionEdit")
        XCTAssertContains(hardLineBreakEditor, "hardLineBreakContinuationPrefix")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 760)
    }

    func testBlockEditingKeepsIndentationEditingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let indentationEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+Indentation.swift")

        let lineGeometry = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+LineGeometry.swift")
        XCTAssertContains(lineGeometry, "affectedLineRange(in source:")
        XCTAssertContains(lineGeometry, "splitLinesPreservingEndings")
        XCTAssertFalse(blockEditor.contains("func indentationEditedLine"))
        XCTAssertFalse(blockEditor.contains("func indentationSelectionShift"))
        XCTAssertContains(indentationEditor, "static func indentationEdit")
        XCTAssertContains(indentationEditor, "func indentationEditedLine")
        XCTAssertContains(indentationEditor, "func indentationSelectionShift")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 650)
    }

    func testBlockEditingKeepsFencedCodeEditingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let fencedCodeEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+FencedCode.swift")

        XCTAssertContains(blockEditor, "lineEndingBeforeInsertion")
        XCTAssertFalse(blockEditor.contains("static func fencedCodeEdit"))
        XCTAssertFalse(blockEditor.contains("func editByRemovingFencedCodeBlock"))
        XCTAssertFalse(blockEditor.contains("func lineLocationAfterSelection"))
        XCTAssertContains(fencedCodeEditor, "static func fencedCodeEdit")
        XCTAssertContains(fencedCodeEditor, "func editByRemovingFencedCodeBlock")
        XCTAssertContains(fencedCodeEditor, "func lineLocationAfterSelection")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 560)
    }

    func testBlockEditingKeepsReturnContinuationEditingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let returnContinuations = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+ReturnContinuations.swift")

        XCTAssertContains(blockEditor, "continuationReturnEdit")
        XCTAssertFalse(blockEditor.contains("leadingHorizontalWhitespaceLength"))
        XCTAssertFalse(blockEditor.contains("followingHorizontalWhitespaceLengthToConsume"))
        XCTAssertContains(returnContinuations, "static func continuationReturnEdit")
        XCTAssertContains(returnContinuations, "MarkdownBlockMarkerParser.taskListMarker")
        XCTAssertContains(returnContinuations, "MarkdownBlockMarkerParser.blockquoteMarker")
        XCTAssertContains(returnContinuations, "MarkdownListIndentation.edit")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 330)
    }

    func testBlockEditingKeepsMathReturnEditingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let mathReturnEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+MathBlockReturn.swift")

        XCTAssertContains(blockEditor, "mathBlockExitEdit")
        XCTAssertFalse(blockEditor.contains("func unmatchedMathDelimiter"))
        XCTAssertFalse(blockEditor.contains("func nextNonBlankMathLineRange"))
        XCTAssertContains(mathReturnEditor, "static func mathBlockExitEdit")
        XCTAssertContains(mathReturnEditor, "static func isInsideOpenMathBlock")
        XCTAssertContains(mathReturnEditor, "func unmatchedMathDelimiter")
        XCTAssertContains(mathReturnEditor, "func nextNonBlankMathLineRange")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 340)
    }

    func testBlockEditingKeepsListMarkerEditingSplitOut() throws {
        let blockEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit.swift")
        let listMarkerEditor = try readTextFile("Sources/EditorKit/MarkdownBlockEdit+ListMarkers.swift")

        XCTAssertFalse(blockEditor.contains("static func orderedListEdit"))
        XCTAssertFalse(blockEditor.contains("static func unorderedListEdit"))
        XCTAssertFalse(blockEditor.contains("static func blockquoteEdit"))
        XCTAssertFalse(blockEditor.contains("func removeOrderedListPrefix"))
        XCTAssertContains(listMarkerEditor, "static func orderedListEdit")
        XCTAssertContains(listMarkerEditor, "static func unorderedListEdit")
        XCTAssertContains(listMarkerEditor, "static func blockquoteEdit")
        XCTAssertContains(listMarkerEditor, "func removeOrderedListPrefix")
        XCTAssertLessThanOrEqual(blockEditor.split(separator: "\n").count, 430)
    }

    func testInlineEditingKeepsPairedTypingSplitOut() throws {
        let inlineEditor = try readTextFile("Sources/EditorKit/MarkdownInlineEdit.swift")
        let pairedTyping = try readTextFile("Sources/EditorKit/MarkdownPairedDelimiterTyping.swift")

        XCTAssertContains(inlineEditor, "MarkdownPairedDelimiterTyping.edit")
        XCTAssertFalse(inlineEditor.contains("func isWordCharacter"))
        XCTAssertFalse(inlineEditor.contains("pairedTypingDelimiters"))
        XCTAssertContains(pairedTyping, "enum MarkdownPairedDelimiterTyping")
        XCTAssertContains(pairedTyping, "func isWordCharacter")
        XCTAssertLessThanOrEqual(inlineEditor.split(separator: "\n").count, 800)
    }

    func testInlineEditingKeepsEmptyPairDeletionSplitOut() throws {
        let inlineEditor = try readTextFile("Sources/EditorKit/MarkdownInlineEdit.swift")
        let emptyPairDeletion = try readTextFile("Sources/EditorKit/MarkdownEmptyPairDeletion.swift")
        let escaping = try readTextFile("Sources/EditorKit/MarkdownInlineEscaping.swift")

        XCTAssertContains(inlineEditor, "MarkdownEmptyPairDeletion.backwardEdit")
        XCTAssertContains(inlineEditor, "MarkdownEmptyPairDeletion.forwardEdit")
        XCTAssertFalse(inlineEditor.contains("emptyLinkLikeScaffoldDeletionEdit"))
        XCTAssertFalse(inlineEditor.contains("emptyBracketLikePairDeletionEdit"))
        XCTAssertContains(emptyPairDeletion, "enum MarkdownEmptyPairDeletion")
        XCTAssertContains(escaping, "enum MarkdownInlineEscaping")
        XCTAssertLessThanOrEqual(inlineEditor.split(separator: "\n").count, 560)
    }

    func testInlineEditingKeepsLinkEditingSplitOut() throws {
        let inlineEditor = try readTextFile("Sources/EditorKit/MarkdownInlineEdit.swift")
        let linkEditing = try readTextFile("Sources/EditorKit/MarkdownInlineEdit+Links.swift")
        let linkRemoval = try readTextFile("Sources/EditorKit/MarkdownInlineEdit+LinkRemoval.swift")
        let linkScanning = try readTextFile("Sources/EditorKit/MarkdownInlineEdit+LinkScanning.swift")

        XCTAssertFalse(inlineEditor.contains("func markdownLinkLikeEdit"))
        XCTAssertFalse(inlineEditor.contains("func editByRemovingLinkLikeMarkup"))
        XCTAssertFalse(inlineEditor.contains("func closingParenthesisLocation"))
        XCTAssertFalse(linkEditing.contains("func editByRemovingLinkLikeMarkup"))
        XCTAssertFalse(linkEditing.contains("func closingBracketLocation"))
        XCTAssertFalse(linkEditing.contains("func closingParenthesisLocation"))
        XCTAssertContains(linkEditing, "static func linkEdit")
        XCTAssertContains(linkEditing, "static func imageEdit")
        XCTAssertContains(linkEditing, "func markdownLinkLikeEdit")
        XCTAssertContains(linkEditing, "editByRemovingLinkLikeMarkup(")
        XCTAssertContains(linkRemoval, "func editByRemovingLinkLikeMarkup")
        XCTAssertContains(linkRemoval, "func editByRemovingLinkLikeMarkupAroundInsertionPoint")
        XCTAssertContains(linkScanning, "func closingBracketLocation")
        XCTAssertContains(linkScanning, "func closingParenthesisLocation")
        XCTAssertLessThanOrEqual(inlineEditor.split(separator: "\n").count, 340)
        XCTAssertLessThanOrEqual(linkEditing.split(separator: "\n").count, 175)
        XCTAssertLessThanOrEqual(linkRemoval.split(separator: "\n").count, 130)
        XCTAssertLessThanOrEqual(linkScanning.split(separator: "\n").count, 90)
    }

    func testInlineEditingKeepsDelimiterRemovalSplitOut() throws {
        let inlineEditor = try readTextFile("Sources/EditorKit/MarkdownInlineEdit.swift")
        let delimiterRemoval = try readTextFile("Sources/EditorKit/MarkdownInlineEdit+DelimiterRemoval.swift")

        XCTAssertContains(inlineEditor, "editByRemovingDelimiters(")
        XCTAssertFalse(inlineEditor.contains("func editByRemovingDelimitersInsideSelection"))
        XCTAssertFalse(inlineEditor.contains("func editByRemovingDelimitersAroundSelection"))
        XCTAssertFalse(inlineEditor.contains("func innermostDelimitedRange"))
        XCTAssertContains(delimiterRemoval, "func editByRemovingDelimitersInsideSelection")
        XCTAssertContains(delimiterRemoval, "func editByRemovingDelimitersAroundSelection")
        XCTAssertContains(delimiterRemoval, "func innermostDelimitedRange")
        XCTAssertLessThanOrEqual(inlineEditor.split(separator: "\n").count, 235)
        XCTAssertLessThanOrEqual(delimiterRemoval.split(separator: "\n").count, 170)
    }

    func testClipboardUsesTheSelectionProjectionForPlainText() throws {
        let clipboard = try readTextFile("Sources/HiMarkdown/Editor/MarkdownClipboardCommands.swift")
        let projection = try readTextFile("Sources/EditorKit/MarkdownClipboardProjection.swift")
        let tables = try readTextFile("Sources/EditorKit/MarkdownClipboardProjection+Tables.swift")
        XCTAssertContains(clipboard, "MarkdownClipboardProjection")
        XCTAssertContains(projection, "tableRowAsPlainText")
        XCTAssertFalse(projection.contains("func tableRowAsPlainText"))
        XCTAssertContains(tables, "MarkdownTableRow(")
    }

    func testEditorInsertCommandsStaySplitOutFromFormattingCommands() throws {
        let formattingCommands = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+FormattingCommands.swift")
        let insertCommands = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+InsertCommands.swift")
        let blockFormatting = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+BlockFormattingCommands.swift")

        XCTAssertFalse(formattingCommands.contains("func insertTableScaffold"))
        XCTAssertFalse(formattingCommands.contains("func applyFootnoteStyle"))
        XCTAssertFalse(formattingCommands.contains("func applyImageEdit"))
        XCTAssertFalse(formattingCommands.contains("func applyCodeBlockEdit"))
        XCTAssertFalse(formattingCommands.contains("func applyHeadingLevel"))
        XCTAssertContains(insertCommands, "func insertTableScaffold")
        XCTAssertContains(insertCommands, "func applyFootnoteStyle")
        XCTAssertContains(insertCommands, "func applyImageEdit")
        XCTAssertContains(insertCommands, "applyStructuredReplacements")
        XCTAssertContains(blockFormatting, "func applyCodeBlockEdit")
        XCTAssertContains(blockFormatting, "func applyHeadingLevel")
        XCTAssertContains(blockFormatting, "MarkdownBlockEditor.headingEdit")
        XCTAssertLessThanOrEqual(formattingCommands.split(separator: "\n").count, 220)
        XCTAssertLessThanOrEqual(insertCommands.split(separator: "\n").count, 140)
        XCTAssertLessThanOrEqual(blockFormatting.split(separator: "\n").count, 180)
    }

    func testEditorStructuredEditApplicationStaysSplitOutFromCommandDispatch() throws {
        let editing = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Editing.swift")
        let structuredEditing = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+StructuredEditing.swift")

        XCTAssertContains(editing, "func applyReturnEdit")
        XCTAssertContains(editing, "func applyPairedDelimiterTypingEdit")
        XCTAssertFalse(editing.contains("func applyStructuredReplacements"))
        XCTAssertFalse(editing.contains("func validatedStructuredReplacements"))
        XCTAssertFalse(editing.contains("func recordPendingSourceEdits"))
        XCTAssertContains(structuredEditing, "func applyStructuredReplacements")
        XCTAssertContains(structuredEditing, "func validatedStructuredReplacements")
        XCTAssertContains(structuredEditing, "func recordPendingSourceEdits")
        XCTAssertLessThanOrEqual(editing.split(separator: "\n").count, 402)
        XCTAssertLessThanOrEqual(structuredEditing.split(separator: "\n").count, 150)
    }

    func testSpanParsingKeepsCodeAndEscapeParsingSplitOut() throws {
        let spanParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+SpanParsing.swift")
        let codeEscapes = try readTextFile("Sources/MarkdownCore/MarkdownParser+CodeEscapes.swift")

        XCTAssertContains(spanParsing, "parseCodeSpans(")
        XCTAssertContains(spanParsing, "parseHardLineBreaks(source)")
        XCTAssertContains(spanParsing, "parseEscapes(source)")
        XCTAssertFalse(spanParsing.contains("backtickRunLength"))
        XCTAssertFalse(spanParsing.contains("isBackslashEscapablePunctuation"))
        XCTAssertContains(codeEscapes, "parseCodeSpans")
        XCTAssertContains(codeEscapes, "parseHardLineBreaks")
        XCTAssertContains(codeEscapes, "parseEscapes")
        XCTAssertContains(codeEscapes, "isEscaped")
        XCTAssertLessThanOrEqual(spanParsing.split(separator: "\n").count, 660)
    }

    func testSpanParsingKeepsLinkParsingSplitOut() throws {
        let spanParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+SpanParsing.swift")
        let linkParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+Links.swift")
        let linkSupport = try readTextFile("Sources/MarkdownCore/MarkdownParser+LinkSupport.swift")
        let autolinks = try readTextFile("Sources/MarkdownCore/MarkdownParser+Autolinks.swift")

        XCTAssertContains(spanParsing, "parseLinks(source)")
        XCTAssertContains(spanParsing, "parseReferenceLinks(source")
        XCTAssertContains(spanParsing, "parseImages(source)")
        XCTAssertFalse(spanParsing.contains("func parseInlineLinkOrImage"))
        XCTAssertFalse(spanParsing.contains("func parseReferenceLinkOrImage"))
        XCTAssertFalse(spanParsing.contains("func normalizedReferenceLabel"))
        XCTAssertFalse(linkParsing.contains("parseBareURLLinks"))
        XCTAssertFalse(linkParsing.contains("parseWWWAutolinks"))
        XCTAssertFalse(linkParsing.contains("parseBareEmailAutolinks"))
        XCTAssertFalse(linkParsing.contains("func closingParenthesisLocation"))
        XCTAssertFalse(linkParsing.contains("func title(from remainder:"))
        XCTAssertContains(linkParsing, "func parseInlineLinkOrImage")
        XCTAssertContains(linkParsing, "func parseReferenceLinkOrImage")
        XCTAssertContains(linkParsing, "func parseReferenceDefinitions")
        XCTAssertContains(linkSupport, "func closingBracketLocation")
        XCTAssertContains(linkSupport, "func closingParenthesisLocation")
        XCTAssertContains(linkSupport, "func normalizedReferenceLabel")
        XCTAssertContains(linkSupport, "func title(from remainder:")
        XCTAssertContains(autolinks, "func parseBareURLLinks")
        XCTAssertContains(autolinks, "func parseWWWAutolinks")
        XCTAssertContains(autolinks, "func parseBareEmailAutolinks")
        XCTAssertLessThanOrEqual(linkParsing.split(separator: "\n").count, 330)
        XCTAssertLessThanOrEqual(spanParsing.split(separator: "\n").count, 340)
    }

    func testSpanParsingKeepsLightweightInlineScansSplitOut() throws {
        let spanParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+SpanParsing.swift")
        let lightweight = try readTextFile("Sources/MarkdownCore/MarkdownParser+LightweightSpans.swift")

        XCTAssertContains(spanParsing, "parseWikilinks(source)")
        XCTAssertContains(spanParsing, "parseHashtags(source)")
        XCTAssertContains(spanParsing, "parseEmojiShortcodes(source)")
        XCTAssertContains(lightweight, "func parseWikilinks")
        XCTAssertContains(lightweight, "func parseHashtags")
        XCTAssertContains(lightweight, "func parseEmojiShortcodes")
        XCTAssertContains(lightweight, "func parseFootnoteReferences")
        XCTAssertFalse(spanParsing.contains("func parseWikilinks"))
        XCTAssertFalse(spanParsing.contains("func parseHashtags"))
        XCTAssertFalse(spanParsing.contains("func parseEmojiShortcodes"))
        XCTAssertFalse(spanParsing.contains("func parseFootnoteReferences"))
        XCTAssertLessThanOrEqual(
            spanParsing.split(separator: "\n").count,
            250,
            "The main span parser should orchestrate scans instead of owning every lightweight inline scanner."
        )
    }

    func testBlockParsingKeepsTableParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let tableParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+Tables.swift")

        XCTAssertContains(blockParsing, "parseTableBlocks(from: blocks, source: source)")
        XCTAssertFalse(blockParsing.contains("func isPipeRow"))
        XCTAssertFalse(blockParsing.contains("func isSeparatorRow"))
        XCTAssertContains(tableParsing, "func parseTableBlocks")
        XCTAssertContains(tableParsing, "func isPipeRow")
        XCTAssertContains(tableParsing, "func isSeparatorRow")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 800)
    }

    func testTableGridRenderingKeepsImageSupportSplitOut() throws {
        let tableGrid = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableGrid.swift")
        let imageSupport = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableGridImage.swift")
        // Per-row style application (header/separator/data row + the grid
        // attachment installer) is split further out of tableGrid to keep it
        // under its ceiling.
        let rowStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableRowStyles.swift")

        XCTAssertContains(tableGrid, "tableGridRaster(")
        XCTAssertContains(imageSupport, "func tableGridImage")
        XCTAssertContains(imageSupport, "func styledTableCell")
        XCTAssertContains(imageSupport, "func blockImageDrawSize")
        XCTAssertContains(imageSupport, "func tableGridLineColor")
        XCTAssertFalse(tableGrid.contains("func styledTableCell"))
        XCTAssertFalse(tableGrid.contains("func blockImageDrawSize"))
        XCTAssertFalse(tableGrid.contains("func applyFontTrait"))
        XCTAssertFalse(tableGrid.contains("func applyTableHeaderRow"))
        XCTAssertFalse(tableGrid.contains("func applyTableGridAttachment"))
        XCTAssertContains(rowStyles, "func applyTableHeaderRow")
        XCTAssertContains(rowStyles, "func applyTableSeparatorRow")
        XCTAssertContains(rowStyles, "func applyTableDataRow")
        XCTAssertContains(rowStyles, "func applyTableGridAttachment")
        XCTAssertLessThanOrEqual(
            tableGrid.split(separator: "\n").count,
            240,
            "Table grid row application should stay separate from image construction and inline-cell styling."
        )
        XCTAssertLessThanOrEqual(rowStyles.split(separator: "\n").count, 240)
    }

    func testTableGridRenderingKeepsAttachmentInstallationSplitOut() throws {
        let tableGrid = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableGrid.swift")
        // Per-row styling and grid-attachment installation are colocated: the
        // row stylers are the only callers of the attachment installer, and
        // both are the "apply styles to an already-planned grid" half of the
        // renderer. TableGrid.swift keeps the planning half.
        let rowStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableRowStyles.swift")

        XCTAssertFalse(tableGrid.contains("func applyTableGridAttachment"))
        XCTAssertFalse(tableGrid.contains("func tableCarrierLeadingIndent"))
        XCTAssertContains(rowStyles, "func applyTableGridAttachment")
        XCTAssertContains(rowStyles, "func tableCarrierLeadingIndent")
        XCTAssertLessThanOrEqual(
            rowStyles.split(separator: "\n").count,
            240,
            "Grid-attachment installation should stay a focused, colocated file."
        )
    }

    func testTableEditingKeepsBlockModelSplitOut() throws {
        let tableEditing = try readTextFile("Sources/EditorKit/MarkdownTableEdit.swift")
        let blockModel = try readTextFile("Sources/EditorKit/MarkdownTableEdit+BlockModel.swift")
        let structuralEdits = try readTextFile("Sources/EditorKit/MarkdownTableEdit+StructuralEdits.swift")
        // Row/column reordering and sorting are split further out of
        // structuralEdits into their own file to keep both under their ceilings.
        let reordering = try readTextFile("Sources/EditorKit/MarkdownTableEdit+Reordering.swift")
        // The pure parsing/display model is shared with the renderer (it carries
        // no editing or view dependency), so it lives in MarkdownTableModel; the
        // editor delegates to it. The edit-only operations stay split out.
        let tableModel = try readTextFile("Sources/MarkdownRender/MarkdownTableModel.swift")

        XCTAssertContains(structuralEdits, "rebuildEdit(table: table, rows:")
        XCTAssertFalse(tableEditing.contains("func insertRowEdit"))
        XCTAssertFalse(tableEditing.contains("func insertColumnEdit"))
        XCTAssertFalse(tableEditing.contains("func sortRowsEdit"))
        // Model lives in MarkdownTableModel, not the editor files.
        XCTAssertContains(tableModel, "enum MarkdownTableModel")
        XCTAssertContains(tableModel, "struct TableBlock")
        XCTAssertContains(tableModel, "func parseTableBlock")
        XCTAssertContains(tableModel, "func splitCells")
        XCTAssertContains(tableModel, "MarkdownTableRow")
        XCTAssertContains(tableModel, "func displayText(forSourceCell")
        XCTAssertFalse(tableEditing.contains("struct TableBlock"))
        XCTAssertFalse(blockModel.contains("struct TableBlock"))
        XCTAssertFalse(blockModel.contains("func splitCells"))
        // The editor delegates parsing to the shared model.
        XCTAssertContains(blockModel, "MarkdownTableModel.parseTableBlock")
        XCTAssertContains(blockModel, "func rebuildEdit")
        XCTAssertContains(structuralEdits, "func insertRowEdit")
        XCTAssertContains(structuralEdits, "func insertColumnEdit")
        XCTAssertFalse(structuralEdits.contains("func sortRowsEdit"))
        XCTAssertFalse(structuralEdits.contains("func moveRowEdit"))
        XCTAssertFalse(structuralEdits.contains("func moveColumnEdit"))
        XCTAssertContains(reordering, "func sortRowsEdit")
        XCTAssertContains(reordering, "func moveRowEdit")
        XCTAssertContains(reordering, "func moveColumnEdit")
        XCTAssertLessThanOrEqual(tableEditing.split(separator: "\n").count, 180)
        XCTAssertLessThanOrEqual(structuralEdits.split(separator: "\n").count, 240)
        XCTAssertLessThanOrEqual(reordering.split(separator: "\n").count, 240)
    }

    func testBlockParsingKeepsMetadataBlockParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let metadataBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+MetadataBlocks.swift")

        let absorbingBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+AbsorbingBlocks.swift")

        XCTAssertContains(blockParsing, "parseAbsorbingBlocks(from: lineBlocks, source: source)")
        XCTAssertContains(absorbingBlocks, "parseFrontMatterBlocks(from: lineBlocks, source: source)")
        XCTAssertFalse(blockParsing.contains("func frontMatterDelimiter"))
        XCTAssertFalse(blockParsing.contains("func htmlCommentOpeningRange"))
        XCTAssertContains(metadataBlocks, "func parseFrontMatterBlocks")
        XCTAssertContains(metadataBlocks, "func htmlCommentOpeningRange")
        XCTAssertContains(metadataBlocks, "func htmlCommentClosingRange")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 680)
    }

    func testBlockParsingKeepsMathBlockParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let mathBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+MathBlocks.swift")

        XCTAssertContains(blockParsing, "parseMathBlockDelimiter(line: line, lineRange: lineRange)")
        XCTAssertFalse(blockParsing.contains("func isSingleLineMathBlock"))
        XCTAssertFalse(blockParsing.contains("func makeMathBlock"))
        XCTAssertContains(mathBlocks, "func parseMathBlockDelimiter")
        XCTAssertContains(mathBlocks, "func isSingleLineMathBlock")
        XCTAssertContains(mathBlocks, "func makeMathBlock")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 580)
    }

    func testBlockMathRendererKeepsFragmentCompositionSplitOut() throws {
        XCTAssertFileExists("Sources/MarkdownRender/BlockMathRenderer+Fragments.swift")
        let renderer = try readTextFile("Sources/MarkdownRender/BlockMathRenderer.swift")
        let fragments = try readTextFile("Sources/MarkdownRender/BlockMathRenderer+Fragments.swift")

        XCTAssertContains(renderer, "nativeLayout")
        XCTAssertContains(renderer, "mathJaxLayout")
        XCTAssertContains(renderer, "parseGridEnvironment")
        XCTAssertContains(renderer, "build(body:")
        XCTAssertFalse(renderer.contains("private struct Fragment"))
        XCTAssertContains(fragments, "struct Fragment")
        XCTAssertContains(fragments, "func compose")
        XCTAssertContains(fragments, "func fractionFragment")
        XCTAssertContains(fragments, "func readCommandName")
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 235)
    }

    func testBlockParsingKeepsFencedCodeBlockParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let fencedCodeBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+FencedCodeBlocks.swift")

        XCTAssertContains(blockParsing, "parseFencedCodeDelimiter(line: line, lineRange: lineRange)")
        XCTAssertFalse(blockParsing.contains("func makeFencedCodeBlock"))
        XCTAssertFalse(blockParsing.contains("func fencedCodeMarker"))
        XCTAssertFalse(blockParsing.contains("func isFencedCodeClosingDelimiter"))
        XCTAssertContains(fencedCodeBlocks, "func parseFencedCodeDelimiter")
        XCTAssertContains(fencedCodeBlocks, "func makeFencedCodeBlock")
        XCTAssertContains(fencedCodeBlocks, "func fencedCodeMarker")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 490)
    }

    func testBlockParsingKeepsListBlockParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let listBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+ListBlocks.swift")

        XCTAssertContains(blockParsing, "parseTaskListItem(line: line, lineRange: lineRange)")
        XCTAssertContains(blockParsing, "parseBlockquote(line: line, lineRange: lineRange)")
        XCTAssertFalse(blockParsing.contains("func leadingListIndentLength"))
        XCTAssertFalse(blockParsing.contains("func prefixedBlock"))
        XCTAssertFalse(blockParsing.contains("func isTaskListBullet"))
        XCTAssertContains(listBlocks, "func parseTaskListItem")
        XCTAssertContains(listBlocks, "func parseBlockquote")
        XCTAssertContains(listBlocks, "func parseOrderedListItem")
        XCTAssertContains(listBlocks, "func parseUnorderedListItem")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 380)
    }

    func testBlockParsingKeepsAlertBlockParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let alertBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+AlertBlocks.swift")

        XCTAssertContains(blockParsing, "parseAlertBlocks(from: nonTableBlocks, source: source)")
        XCTAssertFalse(blockParsing.contains("func alertKind"))
        XCTAssertContains(alertBlocks, "func parseAlertBlocks")
        XCTAssertContains(alertBlocks, "func alertKind")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 300)
        XCTAssertLessThanOrEqual(alertBlocks.split(separator: "\n").count, 80)
    }

    func testBlockParsingKeepsHeadingParsingSplitOut() throws {
        let blockParsing = try readTextFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")
        let headingBlocks = try readTextFile("Sources/MarkdownCore/MarkdownParser+HeadingBlocks.swift")

        XCTAssertContains(blockParsing, "parseSetextHeadings(")
        XCTAssertContains(blockParsing, "parseHeading(line: line, lineRange: lineRange)")
        XCTAssertFalse(blockParsing.contains("func makeSetextHeading"))
        XCTAssertFalse(blockParsing.contains("func setextHeadingLevel"))
        XCTAssertFalse(blockParsing.contains("func headingClosingMarkerRange"))
        XCTAssertContains(headingBlocks, "func parseSetextHeadings")
        XCTAssertContains(headingBlocks, "func parseHeading")
        XCTAssertContains(headingBlocks, "func headingClosingMarkerRange")
        XCTAssertLessThanOrEqual(blockParsing.split(separator: "\n").count, 300)
    }

    func testAttributeRendererKeepsSyntaxHighlightingApplicationSplitOut() throws {
        let renderer = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let blockStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockStyles.swift")
        let syntaxHighlighting = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+SyntaxHighlighting.swift")

        XCTAssertContains(blockStyles, "applySyntaxHighlighting(")
        XCTAssertFalse(renderer.contains("SyntaxHighlightDispatcher.tokens"))
        XCTAssertFalse(renderer.contains("SyntaxTheme.default"))
        XCTAssertContains(syntaxHighlighting, "SyntaxHighlightDispatcher.tokens")
        XCTAssertContains(syntaxHighlighting, "SyntaxTheme(codeBlockTheme:")
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 820)
    }

    func testAttributeRendererKeepsImagePreviewRenderingSplitOut() throws {
        let renderer = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let inlineStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+InlineStyles.swift")
        let imagePreview = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+ImagePreview.swift")

        XCTAssertContains(renderer + inlineStyles, "applyImageAttachmentIfAvailable(")
        XCTAssertFalse(renderer.contains("localImageURL(destination:"))
        XCTAssertFalse(renderer.contains("fittedImageBounds(for imageSize:"))
        XCTAssertContains(imagePreview, "applyImageAttachmentIfAvailable")
        XCTAssertContains(imagePreview, "func imagePreview(")
        XCTAssertContains(imagePreview, "localImageURL(destination:")
        XCTAssertContains(imagePreview, "func fittedImageBounds(")
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 740)
    }

    func testImageImportKeepsTextViewEventHandlingSplitOut() throws {
        let imageImport = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+ImageImport.swift")
        let pastedImageData = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+PastedImageData.swift")
        let textViewImageImport = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+ImageImport.swift")

        XCTAssertContains(imageImport, "func importImageFiles")
        // The pasteboard-bytes path lives in its own container extension.
        XCTAssertContains(pastedImageData, "func importImageData")
        XCTAssertContains(pastedImageData, "func pasteboardImagePayload")
        XCTAssertFalse(imageImport.contains("override func paste"))
        XCTAssertFalse(imageImport.contains("override func performDragOperation"))
        XCTAssertContains(textViewImageImport, "override func paste")
        XCTAssertContains(textViewImageImport, "override func performDragOperation")
        XCTAssertContains(textViewImageImport, "static func pasteboardCarriesImageData")
        XCTAssertLessThanOrEqual(imageImport.split(separator: "\n").count, 260)
        XCTAssertLessThanOrEqual(pastedImageData.split(separator: "\n").count, 130)
    }

    func testAttributeRendererKeepsBlockAttachmentsSplitOut() throws {
        let renderer = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let blockStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockStyles.swift")
        let blockAttachments = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockAttachments.swift")
        let blockMathAttachments = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockMathAttachments.swift")
        let listAttachments = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+ListAttachments.swift")
        let taskAttachments = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TaskAttachments.swift")

        XCTAssertContains(blockStyles, "applyBulletAttachment(")
        XCTAssertContains(blockStyles, "applyTaskCheckboxAttachment(")
        // Rendered glyphs are manual draw overlays, not NSTextAttachments
        // (TextKit 2 strips attachments off non-U+FFFC characters).
        XCTAssertFalse(blockAttachments.contains("func applyBlockMathAttachmentIfNeeded"))
        XCTAssertFalse(blockAttachments.contains("func applyBulletAttachment"))
        XCTAssertFalse(blockAttachments.contains("func applyTaskCheckboxAttachment"))
        XCTAssertContains(blockMathAttachments, "func applyBlockMathAttachmentIfNeeded")
        XCTAssertContains(blockMathAttachments, "func renderedMathPreview")
        XCTAssertContains(listAttachments, "MarkdownBulletGlyph(")
        XCTAssertFalse(listAttachments.contains("func applyTaskCheckboxAttachment"))
        XCTAssertContains(taskAttachments, "func applyTaskCheckboxAttachment")
        XCTAssertContains(taskAttachments, "taskCheckboxRange(in block:")
        XCTAssertLessThanOrEqual(blockAttachments.split(separator: "\n").count, 150)
        XCTAssertLessThanOrEqual(blockMathAttachments.split(separator: "\n").count, 180)
        XCTAssertLessThanOrEqual(listAttachments.split(separator: "\n").count, 120)
        XCTAssertLessThanOrEqual(taskAttachments.split(separator: "\n").count, 100)
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 700)
    }

    func testAttributeRendererKeepsInlineStylesSplitOut() throws {
        let renderer = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let inlineStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+InlineStyles.swift")
        let inlineAttachments = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+InlineAttachments.swift")
        let inlineTypography = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+InlineTypography.swift")

        XCTAssertContains(renderer, "applyInlineStyles(")
        XCTAssertFalse(renderer.contains("func applyEmojiAttachmentIfNeeded"))
        XCTAssertFalse(renderer.contains("func applyInlineMathAttachmentIfNeeded"))
        XCTAssertFalse(renderer.contains("func systemFont("))
        XCTAssertContains(inlineStyles, "func applyInlineStyles")
        XCTAssertContains(inlineStyles, "applyEmojiAttachmentIfNeeded")
        XCTAssertFalse(inlineStyles.contains("func applyEmojiAttachmentIfNeeded"))
        XCTAssertFalse(inlineStyles.contains("func applyInlineMathAttachmentIfNeeded"))
        XCTAssertFalse(inlineStyles.contains("func applyInlineImageGlyph"))
        XCTAssertContains(inlineAttachments, "func applyEmojiAttachmentIfNeeded")
        XCTAssertContains(inlineAttachments, "func applyRubyAttachmentIfNeeded")
        XCTAssertContains(inlineAttachments, "func applyInlineMathAttachmentIfNeeded")
        XCTAssertContains(inlineAttachments, "func applyInlineImageGlyph")
        XCTAssertFalse(inlineStyles.contains("func systemFont("))
        XCTAssertContains(inlineTypography, "func systemFont(")
        XCTAssertLessThanOrEqual(inlineStyles.split(separator: "\n").count, 310)
        XCTAssertLessThanOrEqual(inlineAttachments.split(separator: "\n").count, 160)
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 210)
    }

    func testNestedInlineRecoveryDocumentationMatchesRecoveredSpanKinds() throws {
        let nestedRecovery = try readTextFile("Sources/MarkdownCore/MarkdownParser+NestedEmphasis.swift")

        XCTAssertContains(nestedRecovery, "parseLinks(source)")
        XCTAssertContains(nestedRecovery, "parseWikilinks(source)")
        XCTAssertContains(nestedRecovery, "parseHashtags(source)")
        XCTAssertContains(
            nestedRecovery,
            "Inline link, wikilink, and hashtag spans (undeduped), excluded-range filtered."
        )
    }

    func testAttributeRendererKeepsBlockStylesSplitOut() throws {
        let renderer = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let blockStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockStyles.swift")
        let blockMarkupStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockMarkupStyles.swift")
        let blockStructureStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockStructureStyles.swift")
        let codeBlockStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+CodeBlockStyles.swift")
        let mathBlockStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+MathBlockStyles.swift")
        let tableStyles = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableStyles.swift")

        XCTAssertContains(renderer, "applyBlockStyles(")
        XCTAssertFalse(renderer.contains("func applyThematicBreakStyle"))
        XCTAssertFalse(renderer.contains("func codeBlockAttributes"))
        XCTAssertFalse(renderer.contains("func alertAccentColor"))
        XCTAssertContains(blockStyles, "func applyBlockStyles")
        XCTAssertContains(blockStyles, "applyThematicBreakStyle")
        XCTAssertFalse(blockStyles.contains("func applyThematicBreakStyle"))
        XCTAssertContains(blockStyles, "styleFrozenBlockMarkup")
        XCTAssertFalse(blockStyles.contains("func styleFrozenBlockMarkup"))
        XCTAssertContains(blockMarkupStyles, "func styleBlockMarkup")
        XCTAssertContains(blockMarkupStyles, "func styleFrozenBlockMarkup")
        XCTAssertContains(blockMarkupStyles, "func styleReadableBlockMarkup")
        XCTAssertFalse(blockStyles.contains("func codeBlockAttributes"))
        XCTAssertFalse(blockStyles.contains("func codeBlockForegroundColor"))
        XCTAssertFalse(blockStyles.contains("func applyMathBlockStyle"))
        XCTAssertFalse(blockStyles.contains("func applyMathBlockDelimiterStyle"))
        XCTAssertFalse(blockStyles.contains("func tableCellRanges"))
        XCTAssertFalse(blockStyles.contains("func textAlignment"))
        XCTAssertFalse(blockStyles.contains("func alertAccentColor"))
        XCTAssertContains(blockStructureStyles, "func applyThematicBreakStyle")
        XCTAssertContains(blockStructureStyles, "func headingParagraphStyle")
        XCTAssertContains(blockStructureStyles, "func quoteParagraphStyle")
        XCTAssertContains(blockStructureStyles, "func alertAccentColor")
        XCTAssertContains(codeBlockStyles, "func codeBlockAttributes")
        XCTAssertContains(codeBlockStyles, "func mathBlockAttributes")
        XCTAssertContains(codeBlockStyles, "func codeBlockForegroundColor")
        XCTAssertContains(mathBlockStyles, "func applyMathBlockStyle")
        XCTAssertContains(mathBlockStyles, "func applyMathBlockDelimiterStyle")
        XCTAssertContains(mathBlockStyles, "func collapsedMathFenceAttributes")
        XCTAssertContains(tableStyles, "func applyTableCellAlignment")
        XCTAssertContains(tableStyles, "func tableCellRanges")
        XCTAssertContains(tableStyles, "func textAlignment")
        XCTAssertContains(blockStyles, "MarkdownListIndent.DepthResolver")
        // The block pass also installs the grid ranges from its existing plan.
        XCTAssertLessThanOrEqual(blockStyles.split(separator: "\n").count, 300)
        XCTAssertLessThanOrEqual(mathBlockStyles.split(separator: "\n").count, 102)
        XCTAssertLessThanOrEqual(blockMarkupStyles.split(separator: "\n").count, 80)
        XCTAssertLessThanOrEqual(blockStructureStyles.split(separator: "\n").count, 160)
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 380)
    }

    func testAttributeRendererKeepsInteractiveDimmingSplitOut() throws {
        let renderer = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let focusMode = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+FocusMode.swift")
        let activeLine = try readTextFile("Sources/MarkdownRender/MarkdownAttributeRenderer+ActiveLineHighlight.swift")

        XCTAssertContains(renderer, "applyFocusModeDimming(")
        XCTAssertContains(renderer, "applyActiveLineHighlight(")
        XCTAssertFalse(renderer.contains("func applyFocusModeDimming"))
        XCTAssertFalse(renderer.contains("func applyActiveLineHighlight"))
        XCTAssertContains(focusMode, "func applyFocusModeDimming")
        XCTAssertContains(activeLine, "func applyActiveLineHighlight")
        XCTAssertLessThanOrEqual(renderer.split(separator: "\n").count, 340)
    }

    func testAppEntryPointKeepsCommandsSplitOut() throws {
        let appEntryPoint = try readTextFile("Sources/HiMarkdown/App/HiMarkdownApp.swift")

        XCTAssertFalse(appEntryPoint.contains("CommandGroup("))
        XCTAssertLessThanOrEqual(appEntryPoint.split(separator: "\n").count, 140)
        XCTAssertFileExists("Sources/HiMarkdown/App/HiMarkdownCommands.swift")
        XCTAssertFileExists("Sources/HiMarkdown/App/HiMarkdownCommands+Menus.swift")
        XCTAssertFileExists("Sources/HiMarkdown/App/AppCommandMenuSection.swift")
        XCTAssertFileExists("Sources/HiMarkdown/App/AppMenuToggleDefinition.swift")
        XCTAssertFileExists("Sources/HiMarkdown/App/RecentDocumentsMenuModel.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Services/RecentDocumentRegistry.swift")
    }

    func testCommandsExposeNativeFindAndReplaceActions() throws {
        let commands = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands.swift")
        let commandDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition.swift")
        let systemCommandDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition+SystemGroups.swift")

        XCTAssertContains(commands, "AppCommandDefinition.findCommands")
        XCTAssertContains(commands, "commandButton")
        XCTAssertContains(commandDefinitions, "performTextFinderAction")
        XCTAssertContains(systemCommandDefinitions, "tableCommands +")
        XCTAssertContains(systemCommandDefinitions, "Find…")
        XCTAssertContains(systemCommandDefinitions, "Find Next")
        XCTAssertContains(systemCommandDefinitions, "Find Previous")
        XCTAssertContains(systemCommandDefinitions, "Use Selection for Find")
        XCTAssertContains(systemCommandDefinitions, "Replace…")
        XCTAssertContains(systemCommandDefinitions, "Replace")
        XCTAssertContains(systemCommandDefinitions, "Replace and Find")
        XCTAssertContains(systemCommandDefinitions, "Replace All")
        XCTAssertContains(systemCommandDefinitions, ".showFindInterface")
        XCTAssertContains(systemCommandDefinitions, ".showReplaceInterface")
        XCTAssertContains(systemCommandDefinitions, ".replace")
        XCTAssertContains(systemCommandDefinitions, ".replaceAndFind")
        XCTAssertContains(systemCommandDefinitions, ".replaceAll")
        XCTAssertContains(systemCommandDefinitions, ".nextMatch")
        XCTAssertContains(systemCommandDefinitions, ".previousMatch")
        XCTAssertContains(systemCommandDefinitions, ".setSearchString")
    }

    func testCommandsExposeNativeTextTransformationsSubmenu() throws {
        let commands = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands.swift")
        let commandMenus = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands+Menus.swift")
        let systemCommandDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition+SystemGroups.swift")

        XCTAssertContains(commands, "textEditingToolsMenu")
        XCTAssertContains(commandMenus, "L(\"Spelling and Grammar\")")
        XCTAssertContains(commandMenus, "AppCommandDefinition.textSystemCommands")
        XCTAssertContains(commandMenus, "L(\"Substitutions\")")
        XCTAssertContains(commandMenus, "AppCommandDefinition.textSubstitutionCommands")
        XCTAssertContains(commandMenus, "L(\"Transformations\")")
        XCTAssertContains(commandMenus, "AppCommandDefinition.textTransformationCommands")
        XCTAssertContains(systemCommandDefinitions, "textTransformationCommands")
        XCTAssertContains(systemCommandDefinitions, "textSubstitutionCommands")
        XCTAssertContains(systemCommandDefinitions, "Show Substitutions")
        XCTAssertContains(systemCommandDefinitions, "Smart Quotes")
        XCTAssertContains(systemCommandDefinitions, "toggleAutomaticQuoteSubstitution:")
        XCTAssertContains(systemCommandDefinitions, "Make Upper Case")
        XCTAssertContains(systemCommandDefinitions, "Make Lower Case")
        XCTAssertContains(systemCommandDefinitions, "Capitalize")
        XCTAssertContains(systemCommandDefinitions, "uppercaseWord:")
        XCTAssertContains(systemCommandDefinitions, "lowercaseWord:")
        XCTAssertContains(systemCommandDefinitions, "capitalizeWord:")
    }

    func testMarkdownFormattingCommandsLiveInDedicatedFormatMenu() throws {
        let commands = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands.swift")
        let commandMenus = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands+Menus.swift")
        let commandMenuSections = try readTextFile("Sources/HiMarkdown/App/AppCommandMenuSection.swift")

        XCTAssertContains(commands, "paragraphMenu")
        XCTAssertContains(commands, "formatMenu")
        XCTAssertContains(commands, "CommandGroup(replacing: .importExport)")
        XCTAssertContains(commands, "CommandGroup(after: .saveItem)")
        XCTAssertContains(commands, "AppMenuToggleDefinition.outlineVisible")
        XCTAssertContains(commands, "AppMenuToggleDefinition.centerTextColumn")
        XCTAssertContains(commands, "EditorPreferences.outlineVisibleKey")
        XCTAssertContains(commands, "EditorPreferences.centerEditorKey")
        XCTAssertContains(commands, "exportMenu")
        XCTAssertContains(commands, "fileLocationMenu")
        XCTAssertContains(commands, "modeMenu")
        XCTAssertContains(commands, "textWidthMenu")
        XCTAssertContains(commands, "AppCommandDefinition.findCommands")
        XCTAssertContains(commandMenus, "L(\"Paragraph\")")
        XCTAssertContains(commandMenus, "L(\"Format\")")
        XCTAssertContains(commandMenus, "L(\"Export\")")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.exportMenu")
        XCTAssertContains(commandMenus, "L(\"File Location\")")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.fileLocationMenu")
        XCTAssertContains(commandMenus, "L(\"Editor Mode\")")
        XCTAssertContains(commandMenus, "AppCommandDefinition.modeCommands")
        XCTAssertContains(commandMenus, "L(\"Text Width\")")
        XCTAssertContains(commandMenus, "func preferenceToggle")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.textWidthMenu")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.paragraphFormatMenu")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.inlineFormatMenu")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.insertFormatMenu")
        XCTAssertContains(commandMenus, "AppCommandMenuSection.tableFormatMenu")
        XCTAssertContains(commandMenus, "func commandSections")
        XCTAssertContains(commandMenus, "Divider()")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.exportCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.fileLocationCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.layoutCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.headingCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.blockFormattingCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.inlineFormattingCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.insertCommands")
        XCTAssertContains(commandMenuSections, "AppCommandDefinition.tableCommands")
        XCTAssertContains(commandMenuSections, "table-rows")
        XCTAssertContains(commandMenuSections, "table-columns")
        XCTAssertContains(commandMenuSections, "table-delete")
        XCTAssertLessThanOrEqual(commands.split(separator: "\n").count, 160)
        XCTAssertLessThanOrEqual(commandMenus.split(separator: "\n").count, 200)
        XCTAssertLessThanOrEqual(commandMenuSections.split(separator: "\n").count, 120)
        guard let paragraphMenuRange = commands.range(of: "paragraphMenu"),
              let findCommands = commands.range(of: "AppCommandDefinition.findCommands") else {
            XCTFail("Expected paragraphMenu reference and Find commands to be present")
            return
        }
        XCTAssertLessThan(findCommands.lowerBound, paragraphMenuRange.lowerBound)
    }

    func testRecentDocumentMenuRenderingStaysSplitOutFromCommandShell() throws {
        let commands = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands.swift")
        let commandMenus = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands+Menus.swift")

        XCTAssertContains(commands, "fileCreationAndOpeningItems")
        XCTAssertFalse(commands.contains("Menu(\"Open Recent\")"))
        XCTAssertFalse(commands.contains("RecentDocumentsMenuModel.emptyStateTitle"))
        XCTAssertFalse(commands.contains("Button(L(\"Clear Menu\"))"))
        XCTAssertContains(commandMenus, "openRecentMenu")
        XCTAssertContains(commandMenus, "L(\"Open Recent\")")
        XCTAssertContains(commandMenus, "RecentDocumentsMenuModel.emptyStateTitle")
        XCTAssertContains(commandMenus, "RecentDocumentsMenuModel.clearTitle")
        XCTAssertContains(commandMenus, "RecentDocumentsMenuModel.clearHelpText")
        XCTAssertContains(commandMenus, ".openHiMarkdownFileURL")
        XCTAssertLessThanOrEqual(commands.split(separator: "\n").count, 145)
    }

    func testEditorCommandObserversStayGroupedByDomain() throws {
        let commandObservers = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Commands.swift")

        XCTAssertContains(commandObservers, "configureFormattingCommandObservers")
        XCTAssertContains(commandObservers, "configureTableCommandObservers")
        XCTAssertContains(commandObservers, "configureNavigationCommandObservers")
        XCTAssertContains(commandObservers, "configureClipboardCommandObservers")
        XCTAssertContains(commandObservers, "configureExportCommandObservers")
        XCTAssertContains(commandObservers, "func observe")
        XCTAssertLessThanOrEqual(commandObservers.split(separator: "\n").count, 120)
    }

    func testAppCommandDefinitionsKeepSelectionCommandsSplitOut() throws {
        let documentDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition+DocumentGroups.swift")
        let selectionDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition+SelectionGroups.swift")

        XCTAssertContains(documentDefinitions, "static let documentCommands")
        XCTAssertContains(documentDefinitions, "static let pasteboardCommands")
        XCTAssertFalse(documentDefinitions.contains("static let selectionCommands"))
        XCTAssertFalse(documentDefinitions.contains("static let lineEditingCommands"))
        XCTAssertContains(selectionDefinitions, "static let selectionCommands")
        XCTAssertContains(selectionDefinitions, "static let textSelectionCommands")
        XCTAssertContains(selectionDefinitions, "static let lineEditingCommands")
        XCTAssertContains(selectionDefinitions, "jump-to-previous-heading")
        XCTAssertContains(selectionDefinitions, "jump-to-next-heading")
        XCTAssertLessThanOrEqual(documentDefinitions.split(separator: "\n").count, 288)
        XCTAssertLessThanOrEqual(selectionDefinitions.split(separator: "\n").count, 120)
    }

    func testAppCommandShortcutFormattingStaysSplitOutFromCommandDefinitions() throws {
        let commandDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition.swift")
        let shortcutDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandShortcut.swift")

        XCTAssertContains(shortcutDefinitions, "struct AppCommandShortcut")
        XCTAssertContains(shortcutDefinitions, "var displayDescription")
        XCTAssertContains(shortcutDefinitions, "var keyEquivalent")
        XCTAssertFalse(commandDefinitions.contains("struct AppCommandShortcut"))
        XCTAssertLessThanOrEqual(commandDefinitions.split(separator: "\n").count, 245)
        XCTAssertLessThanOrEqual(shortcutDefinitions.split(separator: "\n").count, 75)
    }

    func testAppCommandDefinitionsKeepTableCommandsSplitOut() throws {
        let editingDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition+EditingGroups.swift")
        let tableDefinitions = try readTextFile("Sources/HiMarkdown/App/AppCommandDefinition+TableGroups.swift")

        XCTAssertContains(editingDefinitions, "static let headingCommands")
        XCTAssertContains(editingDefinitions, "static let writingCommands")
        XCTAssertFalse(editingDefinitions.contains("static let tableCommands"))
        XCTAssertContains(tableDefinitions, "static let tableCommands")
        XCTAssertContains(tableDefinitions, "table-insert-row-above")
        XCTAssertContains(tableDefinitions, "table-align-column-center")
        XCTAssertContains(tableDefinitions, "table-sort-descending")
        XCTAssertLessThanOrEqual(editingDefinitions.split(separator: "\n").count, 280)
        XCTAssertLessThanOrEqual(tableDefinitions.split(separator: "\n").count, 120)
    }

    func testSettingsViewKeepsEditorTypographyControlsPolishedAndSmall() throws {
        let settingsView = try readTextFile("Sources/HiMarkdown/Views/Settings/EditorSettingsView.swift")

        XCTAssertContains(settingsView, "Section(L(\"Typography\"))")
        XCTAssertContains(settingsView, "Font Size")
        XCTAssertContains(settingsView, "Line Height")
        XCTAssertContains(settingsView, "SettingsResetSection(")
        XCTAssertContains(settingsView, "EditorPreferences.displayFontSize")
        XCTAssertContains(settingsView, "EditorPreferences.displayLineHeight")
        XCTAssertLessThanOrEqual(settingsView.split(separator: "\n").count, 90)
    }

    func testSettingsResetUIIsSharedAcrossTabs() throws {
        XCTAssertFileExists("Sources/HiMarkdown/Views/Settings/SettingsResetSection.swift")
        let resetSection = try readTextFile("Sources/HiMarkdown/Views/Settings/SettingsResetSection.swift")
        XCTAssertContains(resetSection, "struct SettingsResetSection")
        XCTAssertContains(resetSection, "Reset to Defaults")
        XCTAssertContains(resetSection, "confirmationDialog")

        for file in [
            "Sources/HiMarkdown/Views/Settings/GeneralSettingsView.swift",
            "Sources/HiMarkdown/Views/Settings/EditorSettingsView.swift",
            "Sources/HiMarkdown/Views/Settings/MarkdownSettingsView.swift",
            "Sources/HiMarkdown/Views/Settings/AppearanceSettingsView.swift",
        ] {
            let source = try readTextFile(file)
            XCTAssertContains(source, "SettingsResetSection(")
            XCTAssertFalse(source.contains("showResetConfirm"))
            XCTAssertFalse(source.contains("confirmationDialog("))
        }
    }

    func testThemeSettingsUsesSharedAlertPresenter() throws {
        let themeSettings = try readTextFile("Sources/HiMarkdown/Views/Settings/ThemeSettingsView.swift")

        XCTAssertContains(themeSettings, "AlertPresenter.presentError")
        XCTAssertFalse(
            themeSettings.contains("NSAlert()"),
            "Theme settings should route user-facing errors through AlertPresenter instead of growing direct NSAlert code."
        )
    }

    func testThemeSettingsKeepsReusableSectionsSplitOut() throws {
        XCTAssertFileExists("Sources/HiMarkdown/Views/Settings/ThemeSettingsView+ReusableSections.swift")
        let themeSettings = try readTextFile("Sources/HiMarkdown/Views/Settings/ThemeSettingsView.swift")
        let reusableSections = try readTextFile("Sources/HiMarkdown/Views/Settings/ThemeSettingsView+ReusableSections.swift")

        XCTAssertContains(themeSettings, "ThemeAppearanceMatchSection(")
        XCTAssertContains(themeSettings, "ThemeCustomExportCSSSection(")
        XCTAssertContains(reusableSections, "struct ThemeAppearanceMatchSection")
        XCTAssertContains(reusableSections, "struct ThemeCustomExportCSSSection")
        XCTAssertContains(reusableSections, "Match theme to system appearance")
        XCTAssertContains(reusableSections, "Custom Export CSS")
        XCTAssertLessThanOrEqual(themeSettings.split(separator: "\n").count, 315)
    }

    func testThemeSettingsKeepsListAndDetailRowsSplitOut() throws {
        XCTAssertFileExists("Sources/HiMarkdown/Views/Settings/ThemeSettingsView+List.swift")
        XCTAssertFileExists("Sources/HiMarkdown/Views/Settings/ThemeSettingsView+Detail.swift")
        let themeSettings = try readTextFile("Sources/HiMarkdown/Views/Settings/ThemeSettingsView.swift")
        let list = try readTextFile("Sources/HiMarkdown/Views/Settings/ThemeSettingsView+List.swift")
        let detail = try readTextFile("Sources/HiMarkdown/Views/Settings/ThemeSettingsView+Detail.swift")

        XCTAssertContains(themeSettings, "ThemeListRow(")
        XCTAssertContains(themeSettings, "ThemeBuiltInDetail(")
        XCTAssertContains(themeSettings, "ThemeEditableDetail(")
        XCTAssertContains(list, "struct ThemeListRow")
        XCTAssertContains(list, "struct ThemeSwatches")
        XCTAssertContains(detail, "struct ThemeBuiltInDetail")
        XCTAssertContains(detail, "struct ThemeEditableDetail")
        XCTAssertLessThanOrEqual(
            themeSettings.split(separator: "\n").count,
            260,
            "ThemeSettingsView should stay focused on state/actions; split visual rows and detail panels into focused files."
        )
    }

    func testEditorThemeKeepsBuiltInDefinitionsSplitOut() throws {
        XCTAssertFileExists("Sources/MarkdownRender/EditorTheme+BuiltIns.swift")
        let themeModel = try readTextFile("Sources/MarkdownRender/EditorTheme.swift")
        let builtIns = try readTextFile("Sources/MarkdownRender/EditorTheme+BuiltIns.swift")

        XCTAssertContains(themeModel, "struct EditorTheme")
        XCTAssertContains(themeModel, "struct ThemePalette")
        XCTAssertFalse(themeModel.contains("static let daylight"))
        XCTAssertContains(builtIns, "static let daylight")
        XCTAssertContains(builtIns, "static let builtInThemes")
        XCTAssertContains(builtIns, "solsticeColors(")
        XCTAssertLessThanOrEqual(themeModel.split(separator: "\n").count, 180)
        XCTAssertLessThanOrEqual(builtIns.split(separator: "\n").count, 240)
    }

    func testEditorPreferencesKeepsCodeBlockThemeModelSplitOut() throws {
        XCTAssertFileExists("Sources/MarkdownRender/CodeBlockTheme.swift")
        let preferences = try readTextFile("Sources/HiMarkdown/Models/EditorPreferences.swift")
        let codeBlockTheme = try readTextFile("Sources/MarkdownRender/CodeBlockTheme.swift")

        XCTAssertFalse(
            preferences.contains("enum CodeBlockTheme"),
            "EditorPreferences should stay focused on persisted keys/defaults; code-block theme modeling belongs in its own file."
        )
        XCTAssertContains(codeBlockTheme, "enum CodeBlockTheme")
        XCTAssertContains(codeBlockTheme, "CaseIterable")
        XCTAssertContains(codeBlockTheme, "Identifiable")
        XCTAssertLessThanOrEqual(preferences.split(separator: "\n").count, 285)
    }

    func testEditorPreferencesKeepsHelpersSplitOutFromKeysAndDefaults() throws {
        XCTAssertFileExists("Sources/HiMarkdown/Models/EditorPreferences+Helpers.swift")
        let preferences = try readTextFile("Sources/HiMarkdown/Models/EditorPreferences.swift")
        let helpers = try readTextFile("Sources/HiMarkdown/Models/EditorPreferences+Helpers.swift")

        XCTAssertFalse(preferences.contains("static func settings("))
        XCTAssertFalse(preferences.contains("static func displayFontSize"))
        XCTAssertFalse(preferences.contains("static func sanitizedCodeBlockLanguage"))
        XCTAssertContains(helpers, "static func settings(")
        XCTAssertContains(helpers, "static func displayFontSize")
        XCTAssertContains(helpers, "static func sanitizedImageAssetsFolderName")
        XCTAssertLessThanOrEqual(preferences.split(separator: "\n").count, 250)
    }

    func testMathFenceOverlayDrawsInsideComputedRects() throws {
        let mathFenceDrawing = try readTextFile("Sources/HiMarkdown/Editor/MarkdownTextView+MathFenceGlyphs.swift")

        XCTAssertContains(mathFenceDrawing, "in: item.rect")
        XCTAssertFalse(
            mathFenceDrawing.contains("draw(\n                at: item.rect.origin"),
            "math fence overlays should draw inside their panel-constrained rect; point drawing can let closing delimiter glyphs hang out of alignment near the panel edge"
        )
    }

    func testContentViewPureErrorPromptsUseSharedAlertPresenter() throws {
        let filePrompts = try readTextFile("Sources/HiMarkdown/Views/ContentView+FilePrompts.swift")
        let encodingPrompts = try readTextFile("Sources/HiMarkdown/Views/ContentView+Encoding.swift")

        XCTAssertContains(filePrompts, "AlertPresenter.presentError")
        XCTAssertContains(encodingPrompts, "AlertPresenter.presentMessage")
        XCTAssertFalse(filePrompts.contains(#"alert.messageText = String(format: L("Could not %@ “%@”.")"#))
        XCTAssertFalse(encodingPrompts.contains("presentEncodingAlert"))
    }

    func testThemeMenuAppliesAppAppearanceImmediately() throws {
        let themeMenu = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands+ThemeMenu.swift")

        XCTAssertContains(themeMenu, "var themeMenu")
        XCTAssertContains(themeMenu, "selectedThemeID = theme.id.uuidString")
        XCTAssertContains(themeMenu, "setMenuAutoThemeByAppearance")
        XCTAssertContains(themeMenu, "autoThemeByAppearance = isEnabled")
        XCTAssertContains(themeMenu, "AppAppearanceMode.applyStored()")
    }

    func testThemeMenuStaysSplitOutFromGeneralMenuDefinitions() throws {
        XCTAssertFileExists("Sources/HiMarkdown/App/HiMarkdownCommands+ThemeMenu.swift")
        let commandMenus = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands+Menus.swift")
        let themeMenu = try readTextFile("Sources/HiMarkdown/App/HiMarkdownCommands+ThemeMenu.swift")

        XCTAssertFalse(commandMenus.contains("var themeMenu"))
        XCTAssertFalse(commandMenus.contains("func selectMenuTheme"))
        XCTAssertFalse(commandMenus.contains("func setMenuAutoThemeByAppearance"))
        XCTAssertContains(themeMenu, "CommandMenu(L(\"Theme\"))")
        XCTAssertContains(themeMenu, "func selectMenuTheme")
        XCTAssertContains(themeMenu, "func setMenuAutoThemeByAppearance")
        XCTAssertLessThanOrEqual(commandMenus.split(separator: "\n").count, 170)
        XCTAssertLessThanOrEqual(themeMenu.split(separator: "\n").count, 70)
    }

    func testArchitecturePerformanceLinkResolvesToTrackedFile() throws {
        // Guards against linking docs at gitignored paths (e.g. an earlier link
        // to BenchmarkResults/RESULTS.md, which is ignored and so 404s in a
        // fresh clone). The performance doc must be tracked and carry the
        // captured baseline table.
        let architecture = try readTextFile("docs/architecture.md")
        XCTAssertContains(architecture, "performance.md")
        XCTAssertFalse(
            architecture.contains("BenchmarkResults/RESULTS.md"),
            "architecture.md must not link to the gitignored BenchmarkResults path"
        )

        let tracked = try gitTrackedFiles()
        XCTAssertTrue(
            tracked.contains("docs/performance.md"),
            "docs/performance.md must be committed so its link resolves in a clone"
        )

        let performance = try readTextFile("docs/performance.md")
        XCTAssertContains(performance, "Parse")
        XCTAssertContains(performance, "./script/run_benchmarks.sh")
    }

    func testArchitectureDocumentsCurrentPartialRenderAndOfflineExportPaths() throws {
        let architecture = try readTextFile("docs/architecture.md")
        let featureReference = try readTextFile("docs/markdown-feature-reference.md")
        let mathSpec = try readTextFile("docs/spec/math.md")

        XCTAssertContains(architecture, "selection-only changes and safe local source edits use the partial render/application path")
        XCTAssertContains(architecture, "parser can splice incremental results")
        XCTAssertContains(architecture, "MarkdownExportMermaidPreRenderer")
        XCTAssertContains(architecture, "drops the otherwise-dead loader")
        XCTAssertFalse(architecture.contains("current renderer still performs whole-document rendering"))
        XCTAssertFalse(architecture.contains("parsing is still whole-document"))
        XCTAssertFalse(architecture.contains("pre-baking Mermaid to inline SVG at export time"))

        XCTAssertContains(featureReference, "Self-contained HTML export pre-renders math and Mermaid diagrams to inline SVG")
        XCTAssertContains(mathSpec, "self-contained HTML writer pre-renders math to inline SVG")
        XCTAssertFalse(mathSpec.contains("opening an exported HTML file with math requires network access"))
    }

    func testMermaidRendererKeepsWebKitDriverAndHarnessSplitOut() throws {
        let renderer = try readTextFile("Sources/HiMarkdown/Editor/MermaidDiagramRenderer.swift")
        let harness = try readTextFile("Sources/MarkdownRender/MermaidDiagramHarness.swift")
        let driver = try readTextFile("Sources/HiMarkdown/Editor/MermaidWebViewDriver.swift")

        XCTAssertLessThanOrEqual(
            renderer.components(separatedBy: .newlines).count,
            180,
            "MermaidDiagramRenderer should stay focused on cache/queue orchestration; move WebKit and harness details to colocated files"
        )
        XCTAssertContains(renderer, "MermaidDiagramHarness.html")
        XCTAssertFalse(renderer.contains("WKWebView"))
        XCTAssertFalse(renderer.contains("<!DOCTYPE html>"))
        XCTAssertContains(harness, "static func html")
        XCTAssertContains(harness, "JSONEncoder")
        XCTAssertContains(driver, "WKWebView")
        XCTAssertContains(driver, "runSVG")
    }

    func testDocsDescribeCurrentDisplayMathReturnBehavior() throws {
        let featureReference = try readTextFile("docs/markdown-feature-reference.md")
        let mathSpec = try readTextFile("docs/spec/math.md")

        XCTAssertContains(featureReference, "Return on an empty line before an existing closing")
        XCTAssertContains(featureReference, "preserves the document's current")
        XCTAssertContains(mathSpec, "Return on an empty line before a closing `$$` exits after the block")
        XCTAssertContains(mathSpec, "using the document's current line ending")
        XCTAssertFalse(mathSpec.contains("finish editing with Command/Ctrl + Return"))
    }

    func testExportSpecKeepsNativeExportSetConsistent() throws {
        let exportSpec = try readTextFile("docs/spec/export.md")
        let specIndex = try readTextFile("docs/spec/README.md")

        XCTAssertContains(exportSpec, "The native exporters (HTML, PDF, RTF, Word, PNG)")
        XCTAssertContains(exportSpec, "For any format beyond native HTML, PDF, RTF, Word, and PNG")
        XCTAssertContains(exportSpec, "The native targets (HTML, PDF, RTF, Word, PNG)")
        XCTAssertContains(exportSpec, "| Word (.docx) | Native (Office Open XML) | Supported |")
        XCTAssertContains(exportSpec, "| Image (PNG) | Native | Supported |")
        XCTAssertContains(specIndex, "Native HTML/PDF/RTF/Word/PNG export")
        XCTAssertFalse(
            exportSpec.contains("For any format beyond native HTML, PDF, and RTF"),
            "Word and PNG are native exporters and must not be documented as external-engine formats."
        )
        XCTAssertFalse(
            exportSpec.contains("The native targets (HTML, PDF, RTF)"),
            "The export menu spec should include every native target that ships today."
        )
        XCTAssertFalse(specIndex.contains("Native HTML/PDF/RTF export"))
    }

    func testCodeBlocksSpecDocumentsDefaultLanguageSupport() throws {
        let codeBlocksSpec = try readTextFile("docs/spec/code-blocks.md")

        XCTAssertContains(codeBlocksSpec, "### Default code language")
        XCTAssertContains(codeBlocksSpec, "**Status:** Partial")
        XCTAssertFalse(
            codeBlocksSpec.contains("**Status:** Partially supported"),
            "Spec status labels must stay machine-auditable: Supported, Partial, or Planned."
        )
    }

    func testSpecStatusLabelsUseCanonicalVocabulary() throws {
        let allowed = Set(["Supported", "Partial", "Planned"])
        let patterns = [
            #"(?m)^\*\*Status:\*\*\s*([A-Za-z]+)"#,
            #"(?m)^\*\*Status:\s*([A-Za-z]+)\*\*"#,
        ]
        let regexes = try patterns.map { try NSRegularExpression(pattern: $0) }
        var invalid: [String] = []
        var statusCount = 0

        for path in try gitTrackedFiles() where path.hasPrefix("docs/spec/") && path.hasSuffix(".md") {
            let text = try readTextFile(path)
            let ns = text as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            for regex in regexes {
                for match in regex.matches(in: text, range: fullRange) {
                    statusCount += 1
                    let label = ns.substring(with: match.range(at: 1))
                    if !allowed.contains(label) {
                        invalid.append("\(path): \(label)")
                    }
                }
            }
        }

        XCTAssertGreaterThan(statusCount, 50, "The spec status audit should cover the product spec, not just a token sample.")
        XCTAssertTrue(
            invalid.isEmpty,
            "Spec status labels must be exactly Supported, Partial, or Planned. Invalid labels: \(invalid.joined(separator: ", "))"
        )
    }

    func testPrintPathAvoidsForceCastingSystemPrintInfo() throws {
        let printer = try readTextFile("Sources/HiMarkdown/Services/MarkdownDocumentPrinter.swift")

        XCTAssertFalse(
            printer.contains("as! NSPrintInfo"),
            "The print path should gracefully abandon printing if NSPrintInfo.shared.copy() cannot be typed as NSPrintInfo."
        )
    }

    func testDelimiterRunParserAvoidsForcedUnicodeScalarUnwraps() throws {
        let delimiterRuns = try readTextFile("Sources/MarkdownCore/MarkdownParser+DelimiterRuns.swift")

        XCTAssertFalse(
            delimiterRuns.contains("Unicode.Scalar(marker)!"),
            "Delimiter parsing is on the hostile-input path; invalid internal marker values should fail closed instead of force-unwrapping."
        )
    }

    /// `Bundle.module`'s generated accessor for this executable target probes
    /// only the `.app` bundle root and a hardcoded build path, so its first use
    /// `fatalError`s at launch in the packaged, code-signed app — where the
    /// SwiftPM resource bundle lives under `Contents/Resources`. Resource and
    /// localized-string lookups must route through `VendoredResource` path
    /// probing instead. This guards against silently reintroducing the crash.
    func testSourcesAvoidBundleModuleWhichCrashesThePackagedApp() throws {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let swiftSources = try gitTrackedFiles().filter {
            $0.hasPrefix("Sources/") && $0.hasSuffix(".swift")
                && FileManager.default.fileExists(
                    atPath: packageRoot.appendingPathComponent($0).path
                )
        }
        XCTAssertFalse(swiftSources.isEmpty, "no Swift sources found to scan")

        var offenders: [String] = []
        for relativePath in swiftSources {
            let contents = try readTextFile(relativePath)
            for (index, rawLine) in contents
                .split(separator: "\n", omittingEmptySubsequences: false)
                .enumerated() {
                // Strip the comment tail so the doc comments in
                // Localization.swift / VendoredResource.swift that name the
                // symbol (to explain why it's avoided) don't trip the guard.
                let code: Substring
                if let commentStart = rawLine.range(of: "//") {
                    code = rawLine[rawLine.startIndex..<commentStart.lowerBound]
                } else {
                    code = rawLine
                }
                if code.contains("Bundle.module") {
                    offenders.append("\(relativePath):\(index + 1)")
                }
            }
        }

        XCTAssertTrue(
            offenders.isEmpty,
            "Bundle.module crashes the packaged app; use VendoredResource instead. Found at: \(offenders.joined(separator: ", "))"
        )
    }

    private func readTextFile(_ relativePath: String) throws -> String {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = packageRoot.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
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

        // Drain both pipes concurrently with the process running, not after
        // waitUntilExit(): once combined stdout/stderr exceeds the OS pipe
        // buffer (64KB on macOS — `git ls-files` on this repo already does),
        // the child blocks on write() the instant a pipe fills, while a
        // reader that starts only after waitUntilExit() is itself waiting on
        // the child to exit. That is a deadlock, not a slow test.
        // Safe despite the mutation happening off the calling thread: each
        // semaphore's `wait()` below happens-after its matching `signal()`,
        // so the reads after both waits can't race the writes above.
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

    /// Tracked paths that still exist in the working tree. `git ls-files` reports
    /// the index, which keeps listing a file that has been deleted on disk but not
    /// yet staged — a transient state during any refactor that removes a file. The
    /// readiness guards all read each path's contents, so they would crash on such
    /// a path; filtering to existing files makes every guard resilient to it.
    private func gitTrackedFiles() throws -> [String] {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return try runScript(["git", "ls-files"])
            .split(separator: "\n")
            .map(String.init)
            .filter { FileManager.default.fileExists(atPath: packageRoot.appendingPathComponent($0).path) }
    }

    private func XCTAssertContains(
        _ text: String,
        _ expectedSubstring: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            text.contains(expectedSubstring),
            "Expected file content to contain \(expectedSubstring)",
            file: file,
            line: line
        )
    }

    private func XCTAssertFileExists(
        _ relativePath: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = packageRoot.appendingPathComponent(relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), file: file, line: line)
    }
}

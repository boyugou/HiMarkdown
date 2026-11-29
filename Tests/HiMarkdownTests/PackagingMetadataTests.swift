import XCTest

final class PackagingMetadataTests: XCTestCase {
    func testInfoPlistDeclaresMacAppBundleAndMarkdownDocuments() throws {
        let plist = try readPlist("Packaging/Info.plist")

        XCTAssertEqual(plist["CFBundleExecutable"] as? String, "HiMarkdown")
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "com.boyugou.himarkdown")
        XCTAssertEqual(plist["CFBundleDisplayName"] as? String, "Hi Markdown")
        XCTAssertEqual(plist["CFBundlePackageType"] as? String, "APPL")
        XCTAssertEqual(plist["LSMinimumSystemVersion"] as? String, "15.0")

        let documentTypes = try XCTUnwrap(plist["CFBundleDocumentTypes"] as? [[String: Any]])
        let markdownType = try XCTUnwrap(documentTypes.first)
        XCTAssertEqual(markdownType["CFBundleTypeName"] as? String, "Markdown Document")
        XCTAssertEqual(markdownType["CFBundleTypeRole"] as? String, "Editor")
        XCTAssertEqual(markdownType["LSHandlerRank"] as? String, "Alternate")

        let extensions = try XCTUnwrap(markdownType["CFBundleTypeExtensions"] as? [String])
        XCTAssertTrue(extensions.contains("md"))
        XCTAssertTrue(extensions.contains("markdown"))
        XCTAssertTrue(extensions.contains("mdown"))
        XCTAssertTrue(extensions.contains("mkd"))
        XCTAssertTrue(extensions.contains("txt"))

        let contentTypes = try XCTUnwrap(markdownType["LSItemContentTypes"] as? [String])
        XCTAssertTrue(contentTypes.contains("net.daringfireball.markdown"))
        XCTAssertTrue(contentTypes.contains("public.plain-text"))
    }

    func testInfoPlistAdvertisesCurrentLocalizations() throws {
        // Without CFBundleLocalizations the .app advertises only its development
        // region (en), so macOS resolves the whole process to English even when
        // the system language prefers one of the shipped translations — and the
        // resource bundle's localized lookups silently fall back to the English
        // keys. Derived from the actual shipped `.lproj` directories (not a
        // hardcoded list) so a future `.lproj` addition that forgets to update
        // this list fails loudly instead of shipping an invisible language —
        // exactly the bug this test caught once already (21 fully-translated
        // languages shipped as real .lproj tables but were never added here,
        // so macOS never offered them).
        let plist = try readPlist("Packaging/Info.plist")
        let localizations = try XCTUnwrap(
            plist["CFBundleLocalizations"] as? [String],
            "Info.plist must declare CFBundleLocalizations or the app runs English-only"
        )
        XCTAssertTrue(localizations.contains("en"), "missing en in CFBundleLocalizations")
        XCTAssertTrue(localizations.contains("zh-Hans"), "missing zh-Hans in CFBundleLocalizations")
        XCTAssertEqual(
            Set(localizations),
            try shippedLprojLocalizations(),
            "CFBundleLocalizations should stay in sync with shipped .lproj resource tables"
        )
    }

    /// The locale codes for every `.lproj` directory actually shipped in
    /// `Sources/HiMarkdown/Resources/`, derived from disk rather than
    /// hardcoded, so this test can't silently drift out of sync with reality.
    private func shippedLprojLocalizations() throws -> Set<String> {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let resourcesURL = packageRoot.appendingPathComponent("Sources/HiMarkdown/Resources")
        let entries = try FileManager.default.contentsOfDirectory(atPath: resourcesURL.path)
        return Set(entries.compactMap { entry -> String? in
            guard entry.hasSuffix(".lproj") else { return nil }
            return String(entry.dropLast(".lproj".count))
        })
    }

    func testInfoPlistImportsMarkdownUniformTypeForLaunchServices() throws {
        let plist = try readPlist("Packaging/Info.plist")

        let declarations = try XCTUnwrap(plist["UTImportedTypeDeclarations"] as? [[String: Any]])
        let markdown = try XCTUnwrap(declarations.first { declaration in
            declaration["UTTypeIdentifier"] as? String == "net.daringfireball.markdown"
        })

        XCTAssertEqual(markdown["UTTypeDescription"] as? String, "Markdown Document")
        XCTAssertEqual(markdown["UTTypeConformsTo"] as? [String], ["public.plain-text"])

        let tagSpecification = try XCTUnwrap(markdown["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(tagSpecification["public.mime-type"] as? String, "text/markdown")

        let filenameExtensions = try XCTUnwrap(tagSpecification["public.filename-extension"] as? [String])
        XCTAssertTrue(filenameExtensions.contains("md"))
        XCTAssertTrue(filenameExtensions.contains("markdown"))
        XCTAssertTrue(filenameExtensions.contains("mdown"))
        XCTAssertTrue(filenameExtensions.contains("mkd"))
    }

    func testEntitlementsDeclareSandboxAndUserSelectedFileAccess() throws {
        let entitlements = try readPlist("Packaging/HiMarkdown.entitlements")

        XCTAssertEqual(entitlements["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(entitlements["com.apple.security.files.user-selected.read-write"] as? Bool, true)
        XCTAssertEqual(entitlements["com.apple.security.files.bookmarks.app-scope"] as? Bool, true)
    }

    func testInfoPlistDeclaresVersionsAndCopyrightForAppStoreSubmission() throws {
        let plist = try readPlist("Packaging/Info.plist")

        let shortVersion = try XCTUnwrap(plist["CFBundleShortVersionString"] as? String)
        XCTAssertFalse(shortVersion.isEmpty)
        XCTAssertTrue(
            shortVersion.range(of: #"^\d+(\.\d+){1,2}$"#, options: .regularExpression) != nil,
            "CFBundleShortVersionString must be a dotted numeric version (e.g. 0.1.0), got: \(shortVersion)"
        )

        let bundleVersion = try XCTUnwrap(plist["CFBundleVersion"] as? String)
        XCTAssertFalse(bundleVersion.isEmpty)
        XCTAssertNotNil(Int(bundleVersion), "CFBundleVersion must be an integer build number")

        let copyright = try XCTUnwrap(plist["NSHumanReadableCopyright"] as? String)
        XCTAssertTrue(copyright.localizedCaseInsensitiveContains("copyright"))
    }

    func testInfoPlistDeclaresAppStoreCategoryMatchingMetadataDraft() throws {
        let plist = try readPlist("Packaging/Info.plist")
        let metadata = try readText("Packaging/AppStoreMetadata.md")

        XCTAssertEqual(plist["LSApplicationCategoryType"] as? String, "public.app-category.productivity")
        XCTAssertTrue(metadata.contains("## Category"))
        XCTAssertTrue(metadata.contains("Productivity"))
    }

    func testEntitlementsDeclareOnlyOutboundNetworkAndNoUnsandboxedAccess() throws {
        let entitlements = try readPlist("Packaging/HiMarkdown.entitlements")

        // Outbound network is the single connectivity entitlement, granted so
        // inline `http(s)` image references can be fetched (gated by the "Load
        // remote images" preference). The app never listens, never disables
        // sandboxing, and collects no personal information.
        let forbidden = [
            "com.apple.security.network.server",
            "com.apple.security.files.all",
            "com.apple.security.files.downloads.read-write",
            "com.apple.security.device.camera",
            "com.apple.security.device.microphone",
            "com.apple.security.personal-information.location",
            "com.apple.security.personal-information.addressbook",
            "com.apple.security.personal-information.calendars",
            "com.apple.security.cs.disable-library-validation",
            "com.apple.security.cs.allow-jit",
            "com.apple.security.cs.allow-unsigned-executable-memory",
            "com.apple.security.get-task-allow"
        ]
        for key in forbidden {
            XCTAssertNil(entitlements[key], "Entitlement \(key) must not be present for a sandboxed Mac App Store build")
        }
        XCTAssertEqual(
            entitlements["com.apple.security.network.client"] as? Bool, true,
            "Outbound network access is required to fetch inline remote images"
        )
    }

    func testPrivacyManifestDoesNotDeclareTrackingDomainsOrCollectedDataTypes() throws {
        let manifest = try readPlist("Packaging/PrivacyInfo.xcprivacy")

        let trackingDomains = try XCTUnwrap(manifest["NSPrivacyTrackingDomains"] as? [Any])
        XCTAssertTrue(trackingDomains.isEmpty, "Hi Markdown must not declare tracking domains")

        let collectedDataTypes = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [Any])
        XCTAssertTrue(collectedDataTypes.isEmpty, "Hi Markdown must not declare collected data types")
    }

    func testMobilePrivacyManifestsCoverSharedPreferences() throws {
        for target in ["iOS", "ShareExtension"] {
            let manifest = try readPlist("Packaging/\(target)/PrivacyInfo.xcprivacy")
            let types = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
            XCTAssertPrivacyManifest(types, declares: "NSPrivacyAccessedAPICategoryUserDefaults",
                                     reasons: target == "iOS" ? ["CA92.1", "1C8F.1"] : ["1C8F.1"])
            XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        }
    }

    func testAppIconCoversAllRequiredMacAppStoreSizes() throws {
        // App Store macOS apps require all standard icon sizes (16, 32, 128, 256, 512 px) at @1x and @2x.
        // We assert by extracting the .icns into an iconset directory and confirming each expected file exists.
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let icnsURL = packageRoot.appendingPathComponent("Packaging/HiMarkdownIcon.icns")
        XCTAssertTrue(FileManager.default.fileExists(atPath: icnsURL.path))

        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("HiMarkdownIconTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let stagedICNS = tempDir.appendingPathComponent("HiMarkdownIcon.icns")
        try FileManager.default.copyItem(at: icnsURL, to: stagedICNS)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        process.arguments = ["--convert", "iconset", stagedICNS.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "iconutil failed to convert .icns to iconset")

        let iconsetURL = tempDir.appendingPathComponent("HiMarkdownIcon.iconset", isDirectory: true)
        let required = [
            "icon_16x16.png", "icon_16x16@2x.png",
            "icon_32x32.png", "icon_32x32@2x.png",
            "icon_128x128.png", "icon_128x128@2x.png",
            "icon_256x256.png", "icon_256x256@2x.png",
            "icon_512x512.png", "icon_512x512@2x.png"
        ]
        for name in required {
            let path = iconsetURL.appendingPathComponent(name).path
            XCTAssertTrue(FileManager.default.fileExists(atPath: path), "Missing icon variant \(name) in HiMarkdownIcon.icns")
        }
    }

    func testInfoPlistDoesNotAllowSuddenTerminationForDocumentSafety() throws {
        let plist = try readPlist("Packaging/Info.plist")

        XCTAssertEqual(plist["NSSupportsSuddenTermination"] as? Bool, false)
    }

    func testInfoPlistDoesNotAllowAutomaticTerminationForDocumentSafety() throws {
        let plist = try readPlist("Packaging/Info.plist")

        XCTAssertEqual(plist["NSSupportsAutomaticTermination"] as? Bool, false)
    }

    func testInfoPlistDeclaresAppIcon() throws {
        let plist = try readPlist("Packaging/Info.plist")

        XCTAssertEqual(plist["CFBundleIconFile"] as? String, "HiMarkdownIcon")
        XCTAssertFileExists("Packaging/HiMarkdownIcon.icns")
    }

    func testBuildScriptStagesAppIconResource() throws {
        let script = try readText("script/build_and_run.sh")

        XCTAssertTrue(script.contains("HiMarkdownIcon.icns"))
        XCTAssertTrue(script.contains("Contents/Resources/HiMarkdownIcon.icns"))
    }

    func testBuildScriptCanVerifyStagedBundleWithoutLaunchingApp() throws {
        let script = try readText("script/build_and_run.sh")

        XCTAssertTrue(script.contains("--check-bundle"))
        XCTAssertTrue(script.contains("Contents/Info.plist"))
        XCTAssertTrue(script.contains("Contents/Resources/HiMarkdownIcon.icns"))
        XCTAssertTrue(script.contains("Contents/Resources/HiMarkdown.entitlements"))
        XCTAssertTrue(script.contains("Contents/Resources/PrivacyInfo.xcprivacy"))
        // MathJax is a MarkdownRender-module resource (loaded from that bundle),
        // mermaid is a HiMarkdown-target resource; the staging check must look in
        // the bundle SwiftPM actually emits each into, in its standard macOS
        // layout (Contents/Resources inside the resource bundle).
        XCTAssertTrue(script.contains("Contents/Resources/${APP_NAME}_MarkdownRender.bundle/Contents/Resources/mathjax-svg.bundle.js"))
        XCTAssertTrue(script.contains("Contents/Resources/${APP_NAME}_${APP_NAME}.bundle/Contents/Resources/mermaid.bundle.js"))
    }

    func testBuildScriptVerifyChecksTheStagedExecutablePath() throws {
        let script = try readText("script/build_and_run.sh")

        XCTAssertTrue(script.contains("running_staged_app"))
        XCTAssertTrue(script.contains("-v command=\"$EXECUTABLE_PATH\""))
        XCTAssertTrue(script.contains("line == command"))
        XCTAssertFalse(
            script.contains("/usr/bin/pgrep -x \"$APP_NAME\" >/dev/null"),
            "generic process-name verification can pass against a stale installed app instead of the freshly staged dist bundle"
        )
    }

    func testBuildScriptVerifiesAdvertisedLocalizationTablesInStagedBundle() throws {
        let script = try readText("script/build_and_run.sh")

        // The detailed lproj-resolution logic lives in the shared lib; the
        // staging script must source it and invoke the verification.
        XCTAssertTrue(script.contains("script/lib/localization_checks.sh"))
        XCTAssertTrue(script.contains("check_localizations"))

        try assertLocalizationLibVerifiesAdvertisedTables()
    }

    func testPackageScriptVerifiesAdvertisedLocalizationTablesInReleaseBundle() throws {
        let script = try readText("script/package_app.sh")

        XCTAssertTrue(script.contains("script/lib/localization_checks.sh"))
        XCTAssertTrue(script.contains("check_localizations"))

        try assertLocalizationLibVerifiesAdvertisedTables()
    }

    /// The shared localization-verification lib (sourced by both staging
    /// scripts) must resolve advertised `CFBundleLocalizations` to a
    /// `Localizable.strings` while tolerating region/script casing such as
    /// `pt-BR` / `zh-Hant`, not only SwiftPM's lowercased `.lproj` names.
    private func assertLocalizationLibVerifiesAdvertisedTables() throws {
        let lib = try readText("script/lib/localization_checks.sh")

        XCTAssertTrue(lib.contains("check_localizations"))
        XCTAssertTrue(lib.contains("CFBundleLocalizations"))
        XCTAssertTrue(lib.contains("Localizable.strings"))
        XCTAssertTrue(lib.contains("find_lproj_dir"))
        XCTAssertTrue(lib.contains("\"$resource_root/$localization.lproj\""))
        XCTAssertTrue(lib.contains("\"$resource_root/$lowercase.lproj\""))
        XCTAssertFalse(
            lib.contains("lproj=\"$(/usr/bin/tr '[:upper:]' '[:lower:]' <<<\"$localization\").lproj\""),
            "advertised localizations must resolve without assuming only lowercased SwiftPM .lproj directory names; source resources preserve region/script casing such as pt-BR and zh-Hant"
        )
    }

    func testPackageScriptCanCheckReleaseBundleWithoutSigningIdentity() throws {
        let script = try readText("script/package_app.sh")

        XCTAssertTrue(script.contains("Usage: ./script/package_app.sh"))
        XCTAssertTrue(script.contains("--check-bundle"))
        XCTAssertTrue(script.contains("CHECK_BUNDLE_ONLY"))
        XCTAssertTrue(script.contains("check_bundle"))
        XCTAssertTrue(script.contains("check_file_exists \"$APP_BUNDLE/Contents/Info.plist\""))
        XCTAssertTrue(script.contains("check_file_exists \"$EXECUTABLE_PATH\""))
        // MathJax loads from the MarkdownRender module bundle; Mermaid from the
        // executable bundle. The check must verify each where its loader probes.
        XCTAssertTrue(script.contains("Contents/Resources/${APP_NAME}_MarkdownRender.bundle/Contents/Resources/mathjax-svg.bundle.js"))
        XCTAssertTrue(script.contains("Contents/Resources/${APP_NAME}_${APP_NAME}.bundle/Contents/Resources/mermaid.bundle.js"))
        XCTAssertTrue(script.contains("Release bundle check passed."))
    }

    func testBuildScriptStagesSwiftPMResourceBundleForRuntimeRenderers() throws {
        let script = try readText("script/build_and_run.sh")

        XCTAssertTrue(script.contains("resource_bundle=\"$bin_dir/${APP_NAME}_${APP_NAME}.bundle\""))
        // Stage every module resource bundle (not just the executable's own), so
        // MarkdownRender's MathJax bundle reaches the app. See the script comment.
        XCTAssertTrue(script.contains("for bundle in \"$bin_dir\"/*.bundle"))
        XCTAssertTrue(script.contains("/bin/cp -R \"$bundle\" \"$APP_BUNDLE/Contents/Resources/\""))
        XCTAssertTrue(script.contains("Missing resource bundle"))
    }

    func testBuildScriptVerifiesStagedBundleMetadataSemantics() throws {
        let script = try readText("script/build_and_run.sh")

        XCTAssertTrue(script.contains("check_plist_value"))
        XCTAssertTrue(script.contains("CFBundleExecutable"))
        XCTAssertTrue(script.contains("CFBundlePackageType"))
        XCTAssertTrue(script.contains("LSMinimumSystemVersion"))
        XCTAssertTrue(script.contains("LSApplicationCategoryType"))
        XCTAssertTrue(script.contains("public.app-category.productivity"))
        XCTAssertTrue(script.contains("UTImportedTypeDeclarations:0:UTTypeIdentifier"))
        XCTAssertTrue(script.contains("net.daringfireball.markdown"))
        XCTAssertTrue(script.contains("UTImportedTypeDeclarations:0:UTTypeConformsTo:0"))
        XCTAssertTrue(script.contains("UTImportedTypeDeclarations:0:UTTypeTagSpecification:public\\\\.mime-type"))
        XCTAssertTrue(script.contains("text/markdown"))
        XCTAssertTrue(script.contains("com.apple.security.app-sandbox"))
        XCTAssertTrue(script.contains("com.apple.security.files.user-selected.read-write"))
        XCTAssertTrue(script.contains("com.apple.security.files.bookmarks.app-scope"))
    }

    func testPackageScriptVerifiesReleaseBundleMetadataSemantics() throws {
        let script = try readText("script/package_app.sh")

        XCTAssertTrue(script.contains("check_plist_value"))
        XCTAssertTrue(script.contains("CFBundleExecutable"))
        XCTAssertTrue(script.contains("CFBundlePackageType"))
        XCTAssertTrue(script.contains("LSMinimumSystemVersion"))
        XCTAssertTrue(script.contains("LSApplicationCategoryType"))
        XCTAssertTrue(script.contains("public.app-category.productivity"))
        XCTAssertTrue(script.contains("UTImportedTypeDeclarations:0:UTTypeIdentifier"))
        XCTAssertTrue(script.contains("net.daringfireball.markdown"))
        XCTAssertTrue(script.contains("UTImportedTypeDeclarations:0:UTTypeConformsTo:0"))
        XCTAssertTrue(script.contains("UTImportedTypeDeclarations:0:UTTypeTagSpecification:public\\\\.mime-type"))
        XCTAssertTrue(script.contains("text/markdown"))
        XCTAssertTrue(script.contains("com.apple.security.app-sandbox"))
        XCTAssertTrue(script.contains("com.apple.security.files.user-selected.read-write"))
        XCTAssertTrue(script.contains("com.apple.security.files.bookmarks.app-scope"))
        XCTAssertTrue(script.contains("com.apple.security.cs.allow-jit"))
    }

    func testBuildScriptDocumentsSupportedModes() throws {
        let script = try readText("script/build_and_run.sh")

        XCTAssertTrue(script.contains("--help"))
        XCTAssertTrue(script.contains("-h"))
        XCTAssertTrue(script.contains("Usage: ./script/build_and_run.sh"))
        XCTAssertTrue(script.contains("--check-bundle"))
        XCTAssertTrue(script.contains("--verify"))
        XCTAssertTrue(script.contains("--logs"))
        XCTAssertTrue(script.contains("--telemetry"))
        XCTAssertTrue(script.contains("--debug"))
    }

    func testReadPlistKeyScriptSupportsAppStoreVersionCommands() throws {
        let script = try readText("script/read_plist_key.sh")

        XCTAssertTrue(script.contains("Usage: ./script/read_plist_key.sh <plist-key>"))
        XCTAssertTrue(script.contains("Packaging/Info.plist"))
        XCTAssertTrue(script.contains("HIMARKDOWN_INFO_PLIST"))

        let shortVersion = try runScript(["script/read_plist_key.sh", "CFBundleShortVersionString"])
        let bundleVersion = try runScript(["script/read_plist_key.sh", "CFBundleVersion"])

        let plist = try readPlist("Packaging/Info.plist")
        XCTAssertEqual(shortVersion.trimmingCharacters(in: .whitespacesAndNewlines), plist["CFBundleShortVersionString"] as? String)
        XCTAssertEqual(bundleVersion.trimmingCharacters(in: .whitespacesAndNewlines), plist["CFBundleVersion"] as? String)
    }

    func testAppStorePreflightScriptRunsSubmissionReadinessGate() throws {
        let script = try readText("script/app_store_preflight.sh")

        XCTAssertTrue(script.contains("Usage: ./script/app_store_preflight.sh"))
        XCTAssertTrue(script.contains("--skip-tests"))
        XCTAssertTrue(script.contains("swift test"))
        XCTAssertTrue(script.contains("./script/build_and_run.sh --verify"))
        XCTAssertTrue(script.contains("./script/package_app.sh --check-bundle"))
        XCTAssertTrue(script.contains("launch"))
        XCTAssertTrue(script.contains("./script/read_plist_key.sh CFBundleShortVersionString"))
        XCTAssertTrue(script.contains("./script/read_plist_key.sh CFBundleVersion"))
        XCTAssertTrue(script.contains("App Store preflight passed."))
    }

    func testPrivacyManifestDeclaresNoTrackingAndRequiredReasonAPIs() throws {
        let manifest = try readPlist("Packaging/PrivacyInfo.xcprivacy")

        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual(manifest["NSPrivacyTrackingDomains"] as? [String], [])
        XCTAssertEqual(manifest["NSPrivacyCollectedDataTypes"] as? [String], [])

        let accessedAPITypes = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertPrivacyManifest(
            accessedAPITypes,
            declares: "NSPrivacyAccessedAPICategoryFileTimestamp",
            reasons: ["3B52.1"]
        )
        XCTAssertPrivacyManifest(
            accessedAPITypes,
            declares: "NSPrivacyAccessedAPICategoryUserDefaults",
            reasons: ["CA92.1"]
        )
    }

    func testAppStoreMetadataDraftCoversSubmissionBasics() throws {
        let metadata = try readText("Packaging/AppStoreMetadata.md")

        for heading in [
            "## App Name",
            "## Subtitle",
            "## Promotional Text",
            "## Description",
            "## Keywords",
            "## Category",
            "## Privacy",
            "## Review Notes",
            "## Support URL",
            "## Marketing URL",
            "## Screenshot Plan",
            "## Submission Checklist"
        ] {
            XCTAssertTrue(metadata.contains(heading), "Missing \(heading)")
        }

        for requiredPhrase in [
            "Hi Markdown",
            "native macOS Markdown editor",
            "plain Markdown files",
            "no tracking",
            "no account",
            "sandbox",
            "user-selected files"
        ] {
            XCTAssertTrue(metadata.localizedCaseInsensitiveContains(requiredPhrase), "Missing \(requiredPhrase)")
        }
    }

    func testAppStoreMetadataDoesNotContainSubmissionPlaceholders() throws {
        let metadata = try readText("Packaging/AppStoreMetadata.md")

        XCTAssertFalse(metadata.localizedCaseInsensitiveContains("TBD"))
        XCTAssertTrue(metadata.contains("https://boyugou.github.io/HiMarkdown/support.html"))
        XCTAssertTrue(metadata.contains("https://boyugou.github.io/HiMarkdown/"))
        XCTAssertTrue(metadata.contains("https://boyugou.github.io/HiMarkdown/privacy.html"))
    }

    func testAppStoreMetadataDocumentsLocalDiagnosticsPolicy() throws {
        let metadata = try readText("Packaging/AppStoreMetadata.md")

        for requiredPhrase in [
            "Apple unified logging",
            "lifecycle events",
            "does not log document contents",
            "does not log file paths",
            "does not send diagnostics over the network"
        ] {
            XCTAssertTrue(metadata.localizedCaseInsensitiveContains(requiredPhrase), "Missing \(requiredPhrase)")
        }
    }

    func testDistributionDocsCoverUnsignedReleaseBundleCheck() throws {
        let readme = try readText("README.md")
        let distribution = try readText("docs/distribution.md")

        XCTAssertTrue(readme.contains("./script/package_app.sh --check-bundle"))
        XCTAssertTrue(distribution.contains("## Bundle check without signing"))
        XCTAssertTrue(distribution.contains("./script/package_app.sh --check-bundle"))
        XCTAssertTrue(distribution.localizedCaseInsensitiveContains("Developer ID Application certificate"))
        XCTAssertTrue(distribution.localizedCaseInsensitiveContains("stops before codesign"))
    }

    private func readPlist(_ relativePath: String) throws -> [String: Any] {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = packageRoot.appendingPathComponent(relativePath)
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }

    private func readText(_ relativePath: String) throws -> String {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = packageRoot.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func runScript(_ arguments: [String]) throws -> String {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let process = Process()
        process.currentDirectoryURL = packageRoot
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        XCTAssertEqual(process.terminationStatus, 0, output)
        return output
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

    private func XCTAssertPrivacyManifest(
        _ accessedAPITypes: [[String: Any]],
        declares apiType: String,
        reasons expectedReasons: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let entry = accessedAPITypes.first { $0["NSPrivacyAccessedAPIType"] as? String == apiType }
        let reasons = entry?["NSPrivacyAccessedAPITypeReasons"] as? [String]
        XCTAssertEqual(reasons, expectedReasons, file: file, line: line)
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Verifies the localization resources ship in the module bundle, resolve
/// through the same `Bundle.module`-free path the app uses at runtime, and map
/// representative menu/command strings. The lookup path is intentionally
/// `.lproj`-based and metadata-driven so more languages can be added without
/// app-code branches.
final class LocalizationTests: XCTestCase {
    /// The localization bundle resolved the way `L(_:)` resolves it: via
    /// `VendoredResource.resourceBundle()`, NOT `Bundle.module` (which
    /// `fatalError`s in the packaged app).
    private func localizationBundle() throws -> Bundle {
        try XCTUnwrap(
            VendoredResource.resourceBundle(),
            "resource bundle not found or not loadable — packaging/staging regression"
        )
    }

    private func zhStrings() throws -> [String: String] {
        try strings(for: "zh-Hans")
    }

    /// Loads a localization's `Localizable.strings` the way the runtime resolves
    /// it (canonical code -> possibly lowercased `.lproj` dir), so the test
    /// exercises the real lookup, not a case-sensitive path probe.
    private func strings(for localization: String) throws -> [String: String] {
        let bundle = try localizationBundle()
        let url = try XCTUnwrap(
            bundle.url(
                forResource: "Localizable",
                withExtension: "strings",
                subdirectory: nil,
                localization: localization
            ),
            "\(localization) Localizable.strings is not bundled"
        )
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
    }

    private func rawStringKeys(for localization: String) throws -> [String] {
        let bundle = try localizationBundle()
        let url = try XCTUnwrap(
            bundle.url(
                forResource: "Localizable",
                withExtension: "strings",
                subdirectory: nil,
                localization: localization
            ),
            "\(localization) Localizable.strings is not bundled"
        )
        let source = try String(contentsOf: url, encoding: .utf8)
        let pattern = #"^\s*"((?:[^"\\]|\\.)*)"\s*="#
        let regex = try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        let ns = source as NSString
        let full = NSRange(location: 0, length: ns.length)
        return regex.matches(in: source, range: full).map { match in
            decodeSwiftStringLiteralFragment(ns.substring(with: match.range(at: 1)))
        }
    }

    /// English uses the key as its own value via the `L(_:)` fallback. Every
    /// other advertised localization is expected to ship a complete translation
    /// table; derive that set from product metadata so adding future languages
    /// does not require test-code changes.
    private func translatedLocalizations() throws -> [String] {
        try advertisedLocalizations()
            .filter { $0.lowercased() != "en" }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return try String(contentsOf: packageRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func advertisedLocalizations() throws -> [String] {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let infoURL = packageRoot.appendingPathComponent("Packaging/Info.plist")
        let data = try Data(contentsOf: infoURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
            "Packaging/Info.plist is not a dictionary"
        )
        return try XCTUnwrap(
            plist["CFBundleLocalizations"] as? [String],
            "CFBundleLocalizations must list every shipped UI localization"
        )
    }

    private func trackedSwiftSources() throws -> [String] {
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let process = Process()
        process.currentDirectoryURL = packageRoot
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "ls-files", "Sources/HiMarkdown/*.swift", "Sources/HiMarkdown/**/*.swift"]

        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        return (String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
            .split(separator: "\n")
            .map(String.init)
    }

    private func localizedLiteralKeys(in source: String) -> [String] {
        let pattern = #"L\(\s*(#*)"([\s\S]*?)"\1\s*\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = source as NSString
        let full = NSRange(location: 0, length: ns.length)
        return regex.matches(in: source, range: full).compactMap { match in
            guard match.range(at: 2).location != NSNotFound else { return nil }
            return decodeSwiftStringLiteralFragment(ns.substring(with: match.range(at: 2)))
        }
    }

    private func decodeSwiftStringLiteralFragment(_ value: String) -> String {
        var result = ""
        var index = value.startIndex
        while index < value.endIndex {
            if value[index] == "\\",
               value[value.index(after: index)...].hasPrefix("u{"),
               let close = value[index...].firstIndex(of: "}") {
                let hexStart = value.index(index, offsetBy: 3)
                let hex = String(value[hexStart..<close])
                if let scalarValue = UInt32(hex, radix: 16),
                   let scalar = Unicode.Scalar(scalarValue) {
                    result.unicodeScalars.append(scalar)
                    index = value.index(after: close)
                    continue
                }
            }
            result.append(value[index])
            index = value.index(after: index)
        }
        return result
    }

    func testBundleResolvesWithoutBundleModuleAndAdvertisesCurrentLocalizations() throws {
        let bundle = try localizationBundle()
        let available = Set(bundle.localizations.map { $0.lowercased() })
        let advertised = try advertisedLocalizations()
        XCTAssertGreaterThan(advertised.count, 2, "product metadata should advertise the multilingual UI")
        for localization in advertised {
            XCTAssertTrue(
                available.contains(localization.lowercased()),
                "missing \(localization) localization; have \(bundle.localizations)"
            )
        }
    }

    func testChineseResolvesThroughLocalizedStringMachineryDespiteLowercasedLprojDir() throws {
        // SwiftPM writes the directory as `zh-hans.lproj` (lowercased) but the
        // runtime language preference is the canonical `zh-Hans`. This exercises
        // the real resolution path the app uses — `preferredLocalizations`
        // matching — not the case-sensitive `path(forResource:)` API. A
        // regression in this matching would leave the UI silently English with
        // every dict-read test still green.
        let bundle = try localizationBundle()
        let resolved = try XCTUnwrap(
            Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: ["zh-Hans"]).first,
            "zh-Hans preference did not resolve any available localization; have \(bundle.localizations)"
        )
        XCTAssertEqual(resolved.lowercased(), "zh-hans", "zh-Hans must resolve the Chinese localization")
        let lprojPath = try XCTUnwrap(
            bundle.path(forResource: resolved, ofType: "lproj"),
            "resolved localization \(resolved) has no .lproj on disk"
        )
        let zhBundle = try XCTUnwrap(Bundle(path: lprojPath), "zh-Hans.lproj is not a loadable bundle")
        XCTAssertEqual(zhBundle.localizedString(forKey: "Bold", value: "MISS", table: nil), "粗体")
        XCTAssertEqual(zhBundle.localizedString(forKey: "Theme", value: "MISS", table: nil), "主题")
    }

    func testEverySourceLiteralLocalizationKeyHasChineseEntry() throws {
        let strings = try zhStrings()
        var missing: [String] = []
        for sourcePath in try trackedSwiftSources() {
            for key in localizedLiteralKeys(in: try readSourceFile(sourcePath)) where strings[key] == nil {
                missing.append("\(key) (\(sourcePath))")
            }
        }

        XCTAssertTrue(
            missing.isEmpty,
            "Every literal L(\"...\") key should have a zh-Hans entry so adding more languages stays table-driven. Missing: \(missing.sorted().joined(separator: ", "))"
        )
    }

    func testChineseTableShipsAndTranslatesMenus() throws {
        let strings = try zhStrings()
        XCTAssertEqual(strings["Bold"], "粗体")
        XCTAssertEqual(strings["Insert Row Above"], "在上方插入行")
        XCTAssertEqual(strings["Theme"], "主题")
        XCTAssertEqual(strings["Show Outline"], "显示大纲")
        XCTAssertEqual(strings["Daylight"], "浅色")
        // Settings + alerts surfaces are localized too.
        XCTAssertEqual(strings["Appearance"], "外观")
        XCTAssertEqual(strings["Font Size"], "字号")
        XCTAssertEqual(strings["Move to Trash"], "移到废纸篓")
        XCTAssertEqual(strings["OK"], "好")
        // Status bar + on-disk-change toolbar surfaces are localized too.
        XCTAssertEqual(strings["Saved"], "已存储")
        XCTAssertEqual(strings["Edited"], "已编辑")
        XCTAssertEqual(strings["words"], "词")
        XCTAssertEqual(strings["Changed on disk"], "磁盘上已更改")
        XCTAssertEqual(strings["stored at %@"], "存储于 %@")
        // Encoding recovery prompts are localized too.
        XCTAssertEqual(strings["Reopen with Encoding"], "以编码重新打开")
        XCTAssertEqual(strings["Save the document first"], "请先保存文档")
        XCTAssertEqual(strings["Could not decode the file"], "无法解码文件")
        XCTAssertEqual(strings["Could not read the file"], "无法读取文件")
        // Theme editor color-token labels and import/export panels.
        XCTAssertEqual(strings["Background"], "背景")
        XCTAssertEqual(strings["Math source"], "公式源码")
        XCTAssertEqual(strings["Code · keyword"], "代码 · 关键字")
        XCTAssertEqual(strings["Export Theme"], "导出主题")
        XCTAssertEqual(strings["Theme name"], "主题名称")
        // Export save-panel strings stay table-driven too.
        XCTAssertEqual(strings["Export as HTML"], "导出为 HTML")
        XCTAssertEqual(strings["Export as HTML (No Styles)"], "导出为 HTML（无样式）")
        XCTAssertEqual(strings["Export as PDF"], "导出为 PDF")
        XCTAssertEqual(strings["Export as RTF"], "导出为 RTF")
        XCTAssertEqual(strings["Export as Word"], "导出为 Word")
        XCTAssertEqual(strings["Export as Image"], "导出为图片")
        XCTAssertEqual(strings["Export this document as a standalone HTML file."], "将此文档导出为独立 HTML 文件。")
        XCTAssertEqual(strings["Export semantic HTML without the theme stylesheet."], "导出不含主题样式表的语义 HTML。")
        XCTAssertEqual(strings["Export this document as a paginated PDF file."], "将此文档导出为分页 PDF 文件。")
        XCTAssertEqual(strings["Export this document as a rich text file."], "将此文档导出为富文本文件。")
        XCTAssertEqual(strings["Export this document as a Word (.docx) file."], "将此文档导出为 Word（.docx）文件。")
        XCTAssertEqual(strings["Export this document as a PNG image."], "将此文档导出为 PNG 图片。")
        // Settings reset confirmations and explanatory footers are localized.
        XCTAssertEqual(strings["Reset Editor settings to their defaults?"], "将“编辑器”设置恢复为默认值？")
        XCTAssertEqual(strings["Reset Appearance settings to their defaults?"], "将“外观”设置恢复为默认值？")
        XCTAssertEqual(strings["Reset General settings to their defaults?"], "将“通用”设置恢复为默认值？")
        XCTAssertEqual(strings["Reset Markdown settings to their defaults?"], "将“Markdown”设置恢复为默认值？")
        XCTAssertEqual(
            strings["Disabling an extension stops it from being parsed in newly opened documents."],
            "禁用某个扩展后，将不再在新打开的文档中解析它。"
        )
        XCTAssertEqual(strings[#"LaTeX math delimiters (\(…\), \[…\])"#], #"LaTeX 公式分隔符（\(…\)、\[…\]）"#)
        XCTAssertEqual(
            strings[
                #"Treats \(…\) as inline and \[…\] as display math. Off by default because \[…\] also escapes a literal bracket."#
            ],
            #"将 \(…\) 视为行内公式，将 \[…\] 视为展示公式。默认关闭，因为 \[…\] 也可用于转义字面量方括号。"#
        )
    }

    func testChineseTableTranslatesMenuHelpAndAccessibilityKeys() throws {
        let strings = try zhStrings()

        XCTAssertEqual(strings["Create a new Markdown document."], "创建一个新的 Markdown 文档。")
        XCTAssertEqual(strings["New Tab"], "新建标签页")
        XCTAssertEqual(strings["Open a new untitled Markdown document tab."], "打开一个新的未命名 Markdown 文档标签页。")
        XCTAssertEqual(strings["Close Document"], "关闭文档")
        XCTAssertEqual(strings["Close the active Markdown document tab."], "关闭当前 Markdown 文档标签页。")
        XCTAssertEqual(strings["Reopen Closed File"], "重新打开已关闭文件")
        XCTAssertEqual(strings["Reopen the most recently closed Markdown file tab."], "重新打开最近关闭的 Markdown 文件标签页。")
        XCTAssertEqual(strings["Save the current Markdown file."], "保存当前 Markdown 文件。")
        XCTAssertEqual(strings["Open the native find bar."], "打开系统原生查找栏。")
        XCTAssertEqual(strings["Show or hide the document outline sidebar."], "显示或隐藏文档大纲侧边栏。")
        XCTAssertEqual(strings["Toggle an alert callout around the selected paragraphs."], "在所选段落周围切换警示框。")
        XCTAssertEqual(strings["Center the writing column in the editor window."], "在编辑器窗口中居中写作栏。")
        XCTAssertEqual(
            strings["Type curly quotes and en dashes automatically (skipped in code)."],
            "自动输入弯引号和短横线（代码中跳过）。"
        )
        XCTAssertEqual(strings["Choose the text encoding to re-read this file's bytes."], "选择用于重新读取此文件字节的文本编码。")
        XCTAssertEqual(
            strings[
                "Reopen with Encoding re-reads the file on disk, so the document must be saved to a file before it can be reopened in another encoding."
            ],
            "“以编码重新打开”会重新读取磁盘上的文件，因此必须先将文档保存为文件，才能用另一种编码重新打开。"
        )
        XCTAssertEqual(
            strings["%@ changed on disk since you opened it. Choose Revert to Saved to reload the disk version."],
            "%@ 在你打开后已在磁盘上更改。选择“复原到已存储”以重新加载磁盘版本。"
        )
        XCTAssertEqual(
            strings[
                "%@ was deleted on disk while you also have unsaved edits. Hi Markdown will not recreate or overwrite that path automatically. Use Save As to keep your local edits in a new Markdown file, or choose Revert to Saved to discard them."
            ],
            "%@ 已从磁盘删除，同时你还有未保存的编辑。Hi Markdown 不会自动重新创建或覆盖该路径。使用“存储为”将本地编辑保存到新的 Markdown 文件，或选择“复原到已存储”以放弃它们。"
        )
        XCTAssertEqual(
            strings["The file's bytes are not valid %@. Try a different encoding."],
            "此文件的字节不是有效的 %@。请尝试另一种编码。"
        )
        XCTAssertEqual(strings["Start writing in Markdown…"], "开始用 Markdown 写作…")
        XCTAssertEqual(strings["Line number"], "行号")
    }

    func testAllCommandHelpDescriptionsHaveChineseEntries() throws {
        let strings = try zhStrings()
        let missing = AppCommandHelpText.allDescriptions.filter { strings[$0] == nil }.sorted()
        XCTAssertTrue(
            missing.isEmpty,
            "Every command help description should be localized so menu help and VoiceOver stay table-driven. Missing: \(missing.joined(separator: ", "))"
        )
    }

    @MainActor
    func testAllCommandTitlesHaveChineseEntries() throws {
        // Command titles render as menu items and accessibility labels through
        // `L(command.title)`. They are plain literals on the command definitions
        // (not inside an `L("…")` call), so the source-literal scanner misses
        // them; assert directly that every command title is table-driven.
        let strings = try zhStrings()
        let missing = AppCommandDefinition.allCommands
            .map(\.title)
            .filter { strings[$0] == nil }
            .sorted()
        XCTAssertTrue(
            missing.isEmpty,
            "Every command title should be localized so menus and VoiceOver stay table-driven. Missing: \(missing.joined(separator: ", "))"
        )
    }

    @MainActor
    func testRecentDocumentsMenuMetadataHasChineseEntries() throws {
        let strings = try zhStrings()
        let keys = [
            RecentDocumentsMenuModel.emptyStateTitle,
            RecentDocumentsMenuModel.emptyStateHelpText,
            RecentDocumentsMenuModel.clearTitle,
            RecentDocumentsMenuModel.clearHelpText,
        ]
        let missing = keys.filter { strings[$0] == nil }
        XCTAssertTrue(
            missing.isEmpty,
            "Recent-documents menu metadata should be localized even when passed through constants. Missing: \(missing.joined(separator: ", "))"
        )
    }

    @MainActor
    func testViewMenuToggleMetadataHasChineseEntries() throws {
        let strings = try zhStrings()
        let keys = AppMenuToggleDefinition.viewToggles.flatMap {
            [$0.title, $0.helpText, $0.accessibilityLabel]
        }
        let missing = keys.filter { strings[$0] == nil }
        XCTAssertTrue(
            missing.isEmpty,
            "View-menu toggle metadata should be localized even when passed through constants. Missing: \(missing.joined(separator: ", "))"
        )
    }

    func testContextMenuEntryTitlesUseLocalizationHelper() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+ContextMenu.swift")
        for title in ["Writing", "Paragraph", "Table"] {
            XCTAssertFalse(
                source.contains(#"title: "\#(title)""#),
                "Context-menu entry title \(title) must use L() so future languages stay table-driven"
            )
            XCTAssertFalse(
                source.contains(#"NSMenu(title: "\#(title)")"#),
                "Context-menu submenu title \(title) must use L() so future languages stay table-driven"
            )
        }
    }

    func testHelperReturnsAStringForKnownKey() {
        // In the (English) test process this returns the English key; the point
        // is the helper resolves through the bundle without crashing.
        XCTAssertFalse(L("Bold").isEmpty)
        XCTAssertEqual(L("a-string-with-no-translation"), "a-string-with-no-translation")
    }

    /// Every locale advertised in CFBundleLocalizations must actually ship a
    /// table in the resource bundle, or macOS resolves the process to English
    /// even though the language is offered.
    func testEveryAdvertisedLocalizationShips() throws {
        let bundle = try localizationBundle()
        let available = Set(bundle.localizations.map { $0.lowercased() })
        for localization in try advertisedLocalizations() {
            XCTAssertTrue(
                available.contains(localization.lowercased()),
                "missing \(localization) localization; have \(bundle.localizations)"
            )
        }
    }

    /// Region/script-qualified codes (`pt-BR`, `zh-Hant`) resolve through the
    /// same `preferredLocalizations` path the app uses, despite SwiftPM writing
    /// the `.lproj` directory lowercased.
    func testRegionAndScriptQualifiedLocalizationsResolve() throws {
        let bundle = try localizationBundle()
        for localization in ["pt-BR", "zh-Hant"] {
            let resolved = Bundle.preferredLocalizations(
                from: bundle.localizations, forPreferences: [localization]
            ).first
            XCTAssertEqual(
                resolved?.lowercased(), localization.lowercased(),
                "\(localization) did not resolve; have \(bundle.localizations)"
            )
        }
    }

    /// Every translated language must cover the full key set (the keys present
    /// in the reference zh-Hans table). A missing key would silently fall back
    /// to English for that one string in an otherwise-translated UI.
    func testEveryTranslatedLanguageCoversTheFullKeySet() throws {
        let canonical = Set(try zhStrings().keys)
        XCTAssertGreaterThan(canonical.count, 400, "reference key set looks too small")
        for localization in try translatedLocalizations() {
            let keys = Set(try strings(for: localization).keys)
            let missing = canonical.subtracting(keys)
            let extra = keys.subtracting(canonical)
            XCTAssertTrue(
                missing.isEmpty && extra.isEmpty,
                "\(localization) key set differs from zh-Hans — missing \(missing.count) \(missing.prefix(3)), extra \(extra.count) \(extra.prefix(3))"
            )
        }
    }

    /// Duplicate `.strings` keys are legal but the last value silently wins,
    /// which makes future translation batches hard to review safely.
    func testTranslatedLanguageTablesDoNotDefineDuplicateKeys() throws {
        for localization in try translatedLocalizations() {
            let keys = try rawStringKeys(for: localization)
            var seen: Set<String> = []
            let duplicates = keys.filter { !seen.insert($0).inserted }
            XCTAssertTrue(
                duplicates.isEmpty,
                "\(localization) defines duplicate localization keys: \(duplicates.prefix(5))"
            )
        }
    }

    /// Spot-check that representative languages carry real, non-empty
    /// translations (not the English key passed through). A few are pinned to
    /// exact values so a corrupted table is caught.
    func testRepresentativeTranslationsAreReal() throws {
        XCTAssertEqual(try strings(for: "fr")["Bold"], "Gras")
        XCTAssertEqual(try strings(for: "de")["Bold"], "Fett")
        XCTAssertEqual(try strings(for: "es")["Bold"], "Negrita")
        XCTAssertEqual(try strings(for: "ja")["Bold"], "太字")
        XCTAssertEqual(try strings(for: "ko")["Bold"], "볼드체")

        // The rest must at least be present, non-empty, and actually translated.
        for localization in try translatedLocalizations() {
            let value = try XCTUnwrap(try strings(for: localization)["Bold"], "\(localization) missing 'Bold'")
            XCTAssertFalse(value.isEmpty, "\(localization) 'Bold' is empty")
            XCTAssertNotEqual(value, "Bold", "\(localization) 'Bold' looks untranslated")
        }
    }

    func testRecentMathCommandHelpIsTranslatedInEveryAdvertisedLanguage() throws {
        let keys = [
            "Wrap the selection in `$…$` LaTeX inline math delimiters.",
            "Insert a `$$…$$` LaTeX display-math block around the selection."
        ]

        var untranslated: [String] = []
        for localization in try translatedLocalizations() {
            let table = try strings(for: localization)
            for key in keys {
                guard let value = table[key], !value.isEmpty, value != key else {
                    untranslated.append("\(localization): \(key)")
                    continue
                }
            }
        }

        XCTAssertTrue(
            untranslated.isEmpty,
            "New command help text must not ship as English passthrough in non-English localizations: \(untranslated.joined(separator: ", "))"
        )
    }

    /// General guard against the English-passthrough class of bug. Any multi-word
    /// key that German, Spanish, AND French all render differently from the
    /// English source is genuine translatable prose: requiring all three
    /// independent references to differ excludes proper nouns, format tokens, and
    /// cross-language cognates that legitimately match English (where at least
    /// one reference keeps the English form). Every shipped localization must
    /// then translate those keys rather than passing the English text through.
    func testNoEnglishPassthroughForPhrasesAllReferencesTranslate() throws {
        let references = ["de", "es", "fr"]
        let referenceTables = try references.map { try strings(for: $0) }
        let mustTranslate = try rawStringKeys(for: "fr").filter { key in
            guard key.contains(" ") else { return false }
            return referenceTables.allSatisfy { ($0[key] ?? key) != key }
        }

        var untranslated: [String] = []
        for localization in try translatedLocalizations() {
            let table = try strings(for: localization)
            for key in mustTranslate where (table[key] ?? key) == key {
                untranslated.append("\(localization): \"\(key)\"")
            }
        }

        XCTAssertTrue(
            untranslated.isEmpty,
            "These localizations ship English passthrough for phrases that de+es+fr all translate (\(untranslated.count)): \(untranslated.sorted().joined(separator: " | "))"
        )
    }
}

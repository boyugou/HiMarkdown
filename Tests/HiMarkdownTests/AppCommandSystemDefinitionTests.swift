import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class AppCommandSystemDefinitionTests: XCTestCase {
    func testTextSystemCommandsExposeNativeSpellingActions() {
        XCTAssertEqual(
            AppCommandDefinition.textSystemCommands.map(\.title),
            [
                "Show Spelling and Grammar",
                "Check Document Now",
                "Check Spelling While Typing",
                "Check Grammar With Spelling",
                "Correct Spelling Automatically",
            ]
        )

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.textSystemCommands.map { ($0.id, $0) })
        XCTAssertEqual(commandsByID["show-spelling-and-grammar"]?.responderActionSelectorName, "showGuessPanel:")
        XCTAssertEqual(commandsByID["show-spelling-and-grammar"]?.shortcut?.description, "command+:")
        XCTAssertEqual(commandsByID["check-document-now"]?.responderActionSelectorName, "checkSpelling:")
        XCTAssertEqual(commandsByID["check-document-now"]?.shortcut?.description, "command+;")
        XCTAssertEqual(
            commandsByID["check-spelling-while-typing"]?.responderActionSelectorName,
            "toggleContinuousSpellChecking:"
        )
        XCTAssertEqual(
            commandsByID["check-grammar-with-spelling"]?.responderActionSelectorName,
            "toggleGrammarChecking:"
        )
        XCTAssertEqual(
            commandsByID["correct-spelling-automatically"]?.responderActionSelectorName,
            "toggleAutomaticSpellingCorrection:"
        )
    }

    func testTextSystemCommandsRequireEditableEditorContext() {
        XCTAssertFalse(AppCommandDefinition.textSystemCommands.isEmpty)
        XCTAssertTrue(AppCommandDefinition.textSystemCommands.allSatisfy { $0.availability == .editableEditor })
        XCTAssertTrue(AppCommandDefinition.textSystemCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.textSystemCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true)
        })
    }

    func testEditTextSystemCommandsAreGroupedForNativeMenus() {
        XCTAssertEqual(
            AppCommandDefinition.textSystemCommands.map(\.id),
            [
                "show-spelling-and-grammar",
                "check-document-now",
                "check-spelling-while-typing",
                "check-grammar-with-spelling",
                "correct-spelling-automatically",
            ]
        )
    }

    func testFindCommandsExposeNativeFindAndReplaceActions() {
        XCTAssertEqual(
            AppCommandDefinition.findCommands.map(\.title),
            [
                "Find…",
                "Find Next",
                "Find Previous",
                "Use Selection for Find",
                "Replace…",
                "Replace",
                "Replace and Find",
                "Replace All",
                "Replace All in Selection",
                "Select All Matches",
                "Select All Matches in Selection",
            ]
        )

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.findCommands.map { ($0.id, $0) })
        XCTAssertEqual(commandsByID["find"]?.finderAction, .showFindInterface)
        XCTAssertEqual(commandsByID["find"]?.shortcut?.description, "command+f")
        XCTAssertEqual(commandsByID["find-next"]?.finderAction, .nextMatch)
        XCTAssertEqual(commandsByID["find-next"]?.shortcut?.description, "command+g")
        XCTAssertEqual(commandsByID["find-previous"]?.finderAction, .previousMatch)
        XCTAssertEqual(commandsByID["find-previous"]?.shortcut?.description, "command+shift+g")
        XCTAssertEqual(commandsByID["use-selection-for-find"]?.finderAction, .setSearchString)
        XCTAssertEqual(commandsByID["use-selection-for-find"]?.shortcut?.description, "command+e")
        XCTAssertEqual(commandsByID["replace"]?.finderAction, .showReplaceInterface)
        XCTAssertEqual(commandsByID["replace"]?.shortcut?.description, "command+option+f")
        XCTAssertEqual(commandsByID["replace-once"]?.finderAction, .replace)
        XCTAssertEqual(commandsByID["replace-and-find"]?.finderAction, .replaceAndFind)
        XCTAssertEqual(commandsByID["replace-all"]?.finderAction, .replaceAll)
        XCTAssertEqual(commandsByID["replace-all-in-selection"]?.finderAction, .replaceAllInSelection)
        XCTAssertEqual(commandsByID["select-all-matches"]?.finderAction, .selectAll)
        XCTAssertEqual(commandsByID["select-all-matches-in-selection"]?.finderAction, .selectAllInSelection)
    }

    func testFindCommandsRequireEditableEditorContext() {
        XCTAssertFalse(AppCommandDefinition.findCommands.isEmpty)
        XCTAssertTrue(AppCommandDefinition.findCommands.allSatisfy { $0.availability == .editableEditor })
        XCTAssertTrue(AppCommandDefinition.findCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.findCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true)
        })
    }

    func testTextTransformationCommandsExposeNativeResponderActions() {
        XCTAssertEqual(
            AppCommandDefinition.textTransformationCommands.map(\.title),
            ["Make Upper Case", "Make Lower Case", "Capitalize"]
        )

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.textTransformationCommands.map {
            ($0.id, $0)
        })
        XCTAssertEqual(commandsByID["make-upper-case"]?.responderActionSelectorName, "uppercaseWord:")
        XCTAssertEqual(commandsByID["make-lower-case"]?.responderActionSelectorName, "lowercaseWord:")
        XCTAssertEqual(commandsByID["capitalize"]?.responderActionSelectorName, "capitalizeWord:")
    }

    func testTextTransformationCommandsRequireEditableEditorContext() {
        XCTAssertFalse(AppCommandDefinition.textTransformationCommands.isEmpty)
        XCTAssertTrue(AppCommandDefinition.textTransformationCommands.allSatisfy { $0.availability == .editableEditor })
        XCTAssertTrue(AppCommandDefinition.textTransformationCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.textTransformationCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true)
        })
    }

    func testTextSubstitutionCommandsExposeNativeResponderActions() {
        XCTAssertEqual(
            AppCommandDefinition.textSubstitutionCommands.map(\.title),
            [
                "Show Substitutions",
                "Smart Copy/Paste",
                "Smart Quotes",
                "Smart Dashes",
                "Smart Links",
                "Text Replacement",
            ]
        )

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.textSubstitutionCommands.map {
            ($0.id, $0)
        })
        XCTAssertEqual(commandsByID["show-substitutions"]?.responderActionSelectorName, "orderFrontSubstitutionsPanel:")
        XCTAssertEqual(commandsByID["smart-copy-paste"]?.responderActionSelectorName, "toggleSmartInsertDelete:")
        XCTAssertEqual(commandsByID["smart-quotes"]?.responderActionSelectorName, "toggleAutomaticQuoteSubstitution:")
        XCTAssertEqual(commandsByID["smart-dashes"]?.responderActionSelectorName, "toggleAutomaticDashSubstitution:")
        XCTAssertEqual(commandsByID["smart-links"]?.responderActionSelectorName, "toggleAutomaticLinkDetection:")
        XCTAssertEqual(commandsByID["text-replacement"]?.responderActionSelectorName, "toggleAutomaticTextReplacement:")
    }

    func testTextSubstitutionCommandsRequireEditableEditorContext() {
        XCTAssertFalse(AppCommandDefinition.textSubstitutionCommands.isEmpty)
        XCTAssertTrue(AppCommandDefinition.textSubstitutionCommands.allSatisfy { $0.availability == .editableEditor })
        XCTAssertTrue(AppCommandDefinition.textSubstitutionCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.textSubstitutionCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true)
        })
    }
}

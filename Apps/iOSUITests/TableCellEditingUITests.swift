import XCTest

final class TableCellEditingUITests: EditorUITestCase {
    func testTouchAndHoldEditsTheTouchedCell() throws {
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |\n\nAfter."
        let spoken = "Table, 1 rows, 2 columns. Row 1: Item: Alpha, Status: Ready\n\nAfter."
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        let editor = app.textViews.firstMatch
        textPoint(editor, x: 48, y: 80).press(forDuration: 1.2)
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(waitForValue("Alpha", in: field), "The touched cell opens")
        capture("table-touch-and-hold", app: app)
        app.typeText("Beta")
        XCTAssertTrue(waitForValue("Beta", in: field), "The word under the finger is selected")
        app.buttons["table-cell.done"].tap()
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: "Alpha", with: "Beta"), in: editor))
    }

    func testToolbarAndHardwareKeysNavigateEditAndAppendRows() throws {
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |\n\nAfter."
        let spoken = "Table, 1 rows, 2 columns. Row 1: Item: Alpha, Status: Ready\n\nAfter."
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        let editor = app.textViews.firstMatch
        textPoint(editor, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        let previous = app.buttons["table-cell.previous"]
        let next = app.buttons["table-cell.next"]
        XCTAssertTrue(waitForValue("Alpha", in: field))
        previous.tap()
        XCTAssertTrue(waitForValue("Status", in: field))
        previous.tap()
        XCTAssertTrue(waitForValue("Item", in: field))
        XCTAssertFalse(previous.isEnabled)
        field.typeKey("\t", modifierFlags: [])
        XCTAssertTrue(waitForValue("Status", in: field))
        next.tap()
        XCTAssertTrue(waitForValue("Alpha", in: field))
        moveCaretToEnd(of: field)
        field.typeText("X")
        next.tap()
        XCTAssertTrue(waitForValue("Ready", in: field))
        XCTAssertEqual(next.label, "Insert Row Below")
        next.tap()
        field.typeText("Delta")
        next.tap()
        field.typeText("Done")
        app.buttons["table-cell.done"].tap()
        XCTAssertFalse(field.exists)
        XCTAssertTrue(waitForValue(
            "Table, 2 rows, 2 columns. Row 1: Item: AlphaX, Status: Ready. Row 2: Item: Delta, Status: Done\n\nAfter.",
            in: editor
        ))
        capture("table-after-row-navigation", app: app)
    }

    func testHardwareReturnWritesBelowTheTableAndUndoRestoresTheCell() throws {
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |"
        let spoken = "Table, 1 rows, 2 columns. Row 1: Item: Alpha, Status: Ready"
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        let editor = app.textViews.firstMatch
        textPoint(editor, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(waitForValue("Alpha", in: field))
        moveCaretToEnd(of: field)
        field.typeText("X")
        field.typeKey("\n", modifierFlags: [])
        XCTAssertFalse(field.exists)
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: "Alpha", with: "AlphaX") + "\n\n", in: editor))
        capture("table-return-to-prose", app: app)

        editor.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForValue("Alpha", in: field))
        app.buttons["table-cell.redo"].tap()
        XCTAssertFalse(field.exists)
        editor.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForValue("Alpha", in: field))
        field.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertFalse(field.exists)
        editor.typeText("Next paragraph")
        XCTAssertTrue(waitForValue(
            spoken.replacingOccurrences(of: "Alpha", with: "AlphaX") + "\n\nNext paragraph",
            in: editor
        ))
        capture("table-followed-by-prose", app: app)
    }

    func testHardwareReturnContinuesWritingAfterAMidDocumentTable() throws {
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |\n\nAfter.\n\nEnd."
        let spoken = "Table, 1 rows, 2 columns. Row 1: Item: Alpha, Status: Ready\n\nAfter.\n\nEnd."
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        let editor = app.textViews.firstMatch
        textPoint(editor, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(waitForValue("Alpha", in: field))
        moveCaretToEnd(of: field)
        field.typeText("X")

        field.typeKey("\n", modifierFlags: [])
        XCTAssertFalse(field.exists)
        editor.typeText("Next ")
        let updated = spoken.replacingOccurrences(of: "Alpha", with: "AlphaX").replacingOccurrences(
            of: "After.",
            with: "Next After."
        )
        XCTAssertTrue(waitForValue(updated, in: editor))
        capture("table-with-following-text", app: app)
    }

    func testTouchReturnThenTapTheNextRow() throws {
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |\n| Next | Safe |\n\nAfter."
        let spoken = "Table, 2 rows, 2 columns. Row 1: Item: Alpha, Status: Ready. Row 2: Item: Next, Status: Safe\n\nAfter."
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        let editor = app.textViews.firstMatch
        textPoint(editor, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(waitForValue("Alpha", in: field))
        let returnKey = app.keyboards.descendants(matching: .any).matching(NSPredicate(
            format: "label ==[c] %@ OR identifier ==[c] %@",
            "return",
            "return"
        )).firstMatch
        guard returnKey.waitForExistence(timeout: 5) else {
            capture("cell-keyboard", app: app)
            XCTFail("Missing software Return key. \(app.keyboards.firstMatch.debugDescription)")
            return
        }
        moveCaretToEnd(of: field)
        returnKey.tap()
        XCTAssertTrue(waitForValue("Alpha\n", in: field))
        field.typeText("Route 2")
        XCTAssertTrue(waitForValue("Alpha\nRoute 2", in: field))
        capture("touch-multiline-draft", app: app)
        // The frozen grid still shows Next directly below the editing field.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: 8)).tap()
        XCTAssertTrue(waitForValue("Next", in: field))
        moveCaretToEnd(of: field)
        field.typeText(" row")
        app.buttons["table-cell.done"].tap()
        let expected = spoken.replacingOccurrences(of: "Alpha", with: "Alpha\nRoute 2").replacingOccurrences(
            of: "Next",
            with: "Next row"
        )
        XCTAssertTrue(waitForValue(expected, in: editor))
        capture("touch-multiline-saved", app: app)
    }

    func testPasteSpreadsheetAndEditItsMultilineCell() throws {
        let raw = "Notes\tStatus\n\"First line\n第二行\"\tReady"
        let app = try launchEditor(source: "Replace", caret: 0, clipboard: raw)
        let editor = app.textViews.firstMatch
        textPoint(editor, x: 25, y: 38).doubleTap()
        let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Paste")).firstMatch
        guard paste.waitForExistence(timeout: 3) else {
            capture("paste-menu", app: app)
            XCTFail(app.debugDescription)
            return
        }
        paste.tap()
        let spoken = "Table, 1 rows, 2 columns. Row 1: Notes: First line\n第二行, Status: Ready\n"
        guard waitForValue(spoken, in: editor) else {
            capture("unexpected-spreadsheet-paste", app: app)
            XCTFail("Unexpected smart paste: \(String(describing: editor.value))")
            return
        }
        dismissKeyboard(in: app)
        capture("pasted-multiline-grid", app: app)
        textPoint(editor, x: 44, y: 82).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "First line\n第二行")
        moveCaretToEnd(of: field)
        field.typeText(" updated")
        XCTAssertTrue(waitForValue("First line\n第二行 updated", in: field))
        let done = app.buttons["table-cell.done"]
        done.tap()
        // Done leaves a blank paragraph to continue in below a final table.
        if !waitForValue(spoken.replacingOccurrences(of: "第二行", with: "第二行 updated") + "\n", in: editor) {
            capture("spreadsheet-after-done", app: app)
            XCTFail(
                "Editor value \(String(describing: editor.value)), cell open \(field.exists). \(app.debugDescription)"
            )
        }
    }

    func testWrappedTableRemainsReadableAndEditable() throws {
        let detail = "Readable notes keep ordinary words together in narrow columns. 中文内容也应自然换行。 Long links such as https://example.com/averylongpathwithoutspaces still fit the cell."
        let source = "| Name | Value |\n| --- | ---: |\n| \(detail) | 1 |\n| Sentinel | 2 |\n\nAfter table."
        let spoken = "Table, 2 rows, 2 columns. Row 1: Name: \(detail), Value: 1. Row 2: Name: Sentinel, Value: 2\n\nAfter table."
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        capture("wrapped-table-reading", app: app)
        let textView = app.textViews.firstMatch
        textPoint(textView, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, detail)
        capture("wrapped-table-editing", app: app)
        moveCaretToEnd(of: field)
        field.typeText("X")
        // A tap inside the field must place the native caret, not commit and
        // reopen the cell with its selection reset to the end.
        field.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 12, dy: 12)).tap()
        field.typeText("Y")
        app.buttons["table-cell.done"].tap()
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: detail, with: "Y" + detail + "X"), in: textView))
        XCTAssertFalse(field.exists)
        capture("wrapped-table-after-edit", app: app)
    }

    func testTallCellScrollsAndKeepsItsDraftAcrossRotation() throws {
        let detail = String(
            repeating: "Long table content stays readable and editable while the caret moves through wrapped lines. ",
            count: 24
        )
        .trimmingCharacters(in: .whitespaces)
        let source = "| Name | Value |\n| --- | ---: |\n| \(detail) | 1 |\n\nAfter table."
        let spoken = "Table, 1 rows, 2 columns. Row 1: Name: \(detail), Value: 1\n\nAfter table."
        let app = try launchEditor(source: source, caret: 0, spokenValue: spoken)
        dismissKeyboard(in: app)
        let textView = app.textViews.firstMatch
        textPoint(textView, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, detail)
        field.typeText("X")
        let draft = try XCTUnwrap(field.value as? String)
        XCTAssertEqual(draft.count, detail.count + 1)
        XCTAssertTrue(textView.frame.contains(field.frame))
        capture("tall-cell-portrait", app: app)
        field.swipeDown()
        XCTAssertTrue(waitForValue(draft, in: field), "scrolling inside the cell must keep its draft open")
        capture("tall-cell-scrolled", app: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(waitForValue(draft, in: field))
        XCTAssertTrue(textView.frame.contains(field.frame))
        capture("tall-cell-landscape", app: app)
        app.buttons["table-cell.done"].tap()
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: detail, with: draft), in: textView))
        XCTAssertFalse(field.exists)
    }

    func testTappingAGridCellEditsTheTable() throws {
        let source = "| Name | Value |\n| --- | --- |\n| Alpha | Beta |\n\nAfter table."
        let spoken = "Table, 1 rows, 2 columns. Row 1: Name: Alpha, Value: Beta\n\nAfter table."
        let app = try launchEditor(source: source, caret: source.utf16.count, spokenValue: spoken)
        dismissKeyboard(in: app)
        capture("table-before-edit", app: app)
        let textView = app.textViews.firstMatch
        // The fixture starts with a two-row grid at the editor's top inset.
        textPoint(textView, x: 48, y: 80).tap()
        let field = app.textViews["table-cell.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "a real grid tap opens the cell editor")
        XCTAssertEqual(field.value as? String, "Alpha")
        XCTAssertTrue(app.buttons["table-cell.cancel"].exists)
        XCTAssertTrue(app.buttons["table-cell.done"].exists)
        let safeFrame = app.windows.firstMatch.frame.insetBy(dx: 0, dy: 4)
        XCTAssertTrue(safeFrame.contains(app.buttons["table-cell.cancel"].frame))
        XCTAssertTrue(safeFrame.contains(app.buttons["table-cell.done"].frame))
        // On iPad, the hardware-keyboard accessory spans the entire split view.
        // A cell action belongs to the document pane, including when Files is open.
        for action in ["table-cell.previous", "table-cell.next", "table-cell.cancel", "table-cell.done"] {
            XCTAssertTrue(safeFrame.contains(app.buttons[action].frame))
            XCTAssertGreaterThanOrEqual(app.buttons[action].frame.minX, textView.frame.minX)
            XCTAssertLessThanOrEqual(app.buttons[action].frame.maxX, textView.frame.maxX)
        }
        XCTAssertFalse(
            app.buttons["editor.bold"].exists, "document formatting must not target the caret behind this cell"
        )
        capture("table-cell-editing", app: app)
        moveCaretToEnd(of: field)
        field.typeText("X")
        // XCTest synthesizes the hardware Return press from the newline key.
        field.typeKey("\n", modifierFlags: [])
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: "Alpha", with: "AlphaX"), in: textView))
        XCTAssertFalse(field.exists, "Return commits and dismisses the field")
        capture("table-after-edit", app: app)

        textPoint(textView, x: 48, y: 80).tap()
        let reopened = app.textViews["table-cell.editor"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        reopened.typeText(" discarded")
        app.buttons["table-cell.cancel"].tap()
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: "Alpha", with: "AlphaX"), in: textView))
        XCTAssertFalse(reopened.exists)

        textPoint(textView, x: 48, y: 80).tap()
        let finalField = app.textViews["table-cell.editor"]
        XCTAssertTrue(finalField.waitForExistence(timeout: 5))
        moveCaretToEnd(of: finalField)
        finalField.typeText("Z")
        app.buttons["table-cell.done"].tap()
        XCTAssertTrue(waitForValue(spoken.replacingOccurrences(of: "Alpha", with: "AlphaXZ"), in: textView))
        XCTAssertFalse(finalField.exists)
    }

    func testInsertingATableAndAddingARowBelowTheHeader() throws {
        let app = try launchEditor(source: "", caret: 0)
        let field = app.textViews["table-cell.editor"]
        app.buttons["editor.insert"].tap()
        app.buttons["Table"].firstMatch.tap()
        XCTAssertTrue(waitForValue("", in: field))
        field.typeText("Tree")
        app.buttons["table-cell.next"].tap()
        field.typeText("Height")
        app.buttons["table-cell.table"].tap()
        let below = app.buttons["Insert Row Below"].firstMatch
        XCTAssertTrue(below.waitForExistence(timeout: 5))
        capture("table-commands", app: app)
        below.tap()
        XCTAssertTrue(waitForValue("", in: field))
        field.typeText("Oak")
        app.buttons["table-cell.done"].tap()
        XCTAssertTrue(waitForValue(
            "Table, 2 rows, 3 columns. Row 1: Tree: Oak, Height: empty, Column 3: empty. "
                + "Row 2: Tree: empty, Height: empty, Column 3: empty\n",
            in: app.textViews.firstMatch
        ), String(describing: app.textViews.firstMatch.value))
    }

    /// A tap puts the caret under the finger, so a test that adds to the end of a
    /// cell moves there first.
    private func moveCaretToEnd(of field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -4, dy: -6)).tap()
    }
}

import XCTest

/// Walks through each screen and keeps a screenshot of it.
@MainActor
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ arguments: [String], rules: String = "[]") {
        continueAfterFailure = true
        app = XCUIApplication()
        let hex = rules.utf8.map { String(format: "%02x", $0) }.joined()
        app.launchArguments = arguments + [
            "-ApplePersistenceIgnoreState", "YES", "-settingsSuite", "UITests", "-rules", "<\(hex)>",
        ]
        app.launch()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testWelcome() {
        launch(["-hasOnboarded", "NO"])
        XCTAssertTrue(app.buttons["Both"].waitForExistence(timeout: 10))
        capture("welcome")
    }

    func testWindowTimerAndMiniWindow() {
        launch(["-hasOnboarded", "YES", "-interface", "window", "-miniWindow", "NO"])
        let window = app.windows["Neo Coffee Buzz"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        window.buttons["mode-buzz"].click()
        XCTAssertTrue(window.staticTexts["Your Mac will not automatically sleep."].waitForExistence(timeout: 5))
        capture("window-buzz")

        window.menuButtons["set-timer"].firstMatch.click()
        capture("window-timer-menu")
        app.menuItems["Custom…"].firstMatch.click()
        XCTAssertTrue(app.buttons["Start Timer"].waitForExistence(timeout: 5))
        capture("window-timer-popover")
        app.buttons["Start Timer"].click()
        XCTAssertTrue(window.buttons["Pause Timer"].waitForExistence(timeout: 5))
        capture("window-timer-running")

        // The green button switches between the window sizes.
        let width = window.frame.width
        checkSizeIsFixed(window)
        window.buttons[XCUIIdentifierZoomWindow].click()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(window.frame.width, width)
        checkSizeIsFixed(window)
        window.buttons[XCUIIdentifierZoomWindow].click()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(window.frame.width, width, accuracy: 1)
    }

    func testMiniWindow() {
        launch(["-hasOnboarded", "YES", "-interface", "window", "-miniWindow", "YES"])
        let window = app.windows["Neo Coffee Buzz"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        window.buttons["mode-doze"].click()
        capture("mini-window")
        window.menuButtons["set-timer"].firstMatch.click()
        app.menuItems["30 minutes"].firstMatch.click()
        Thread.sleep(forTimeInterval: 1)
        capture("mini-window-timer")
    }

    /// Neither dragging a corner nor the system's Fill command may resize it.
    private func checkSizeIsFixed(_ window: XCUIElement) {
        let size = window.frame.size
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
        corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: 80, dy: 80)))
        XCTAssertEqual(window.frame.size, size)
        app.menuBarItems["Window"].click()
        let fill = app.menuItems["Fill"].firstMatch
        if fill.exists, fill.isEnabled { fill.click() } else { app.typeKey(.escape, modifierFlags: []) }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(window.frame.size, size)
    }

    func testStatusItem() {
        launch(["-hasOnboarded", "YES", "-interface", "statusBar", "-timerInStatusBar", "YES"])
        let item = app.statusItems.firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.click()
        XCTAssertTrue(app.menuItems["Buzz Mode"].waitForExistence(timeout: 5))
        capture("status-menu")
        app.menuItems["Set Timer"].hover()
        Thread.sleep(forTimeInterval: 1)
        capture("status-timer-menu")
        app.menuItems["Custom…"].firstMatch.click()
        XCTAssertTrue(app.buttons["Start Timer"].waitForExistence(timeout: 5))
        capture("status-timer-popover")
        app.buttons["Start Timer"].click()
        Thread.sleep(forTimeInterval: 1)
        capture("status-countdown")

        // The countdown in the menu goes on while the menu is open.
        item.click()
        let countdown = app.menuItems.matching(NSPredicate(format: "title MATCHES '[0-9:]+'")).firstMatch
        XCTAssertTrue(countdown.waitForExistence(timeout: 5))
        let before = countdown.title
        Thread.sleep(forTimeInterval: 3)
        XCTAssertNotEqual(countdown.title, before)
        capture("status-menu-countdown")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Records what a right-click does; macOS 27 may not deliver it.
    func testStatusItemRightClick() {
        launch(["-hasOnboarded", "YES", "-interface", "both", "-miniWindow", "NO"])
        let item = app.statusItems.firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.rightClick()
        Thread.sleep(forTimeInterval: 1)
        capture("status-right-click")
    }

    func testSettings() {
        launch(["-hasOnboarded", "YES", "-interface", "window"])
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        app.typeKey(",", modifierFlags: .command)
        let rules = app.toolbars.buttons["Rules"].firstMatch
        XCTAssertTrue(rules.waitForExistence(timeout: 5))
        capture("settings-general")
        rules.click()
        XCTAssertTrue(app.staticTexts["No Rules"].waitForExistence(timeout: 5))
        capture("settings-no-rules")

        app.buttons["Add Rule…"].click()
        let editor = app.sheets.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        capture("rule-editor-empty")
        for kind in ["Network", "Battery"] {
            editor.descendants(matching: .any)["add-condition"].firstMatch.click()
            app.menuItems[kind].firstMatch.click()
        }
        Thread.sleep(forTimeInterval: 1)
        capture("rule-editor")
        // Below 1% holds on no Mac, so the rule comes to hold when that condition goes.
        editor.popUpButtons.matching(NSPredicate(format: "value == 'is at least'")).firstMatch.click()
        app.menuItems["is below"].firstMatch.click()
        let percent = editor.textFields.firstMatch
        percent.doubleClick()
        percent.typeText("1")
        editor.buttons["Done"].click()
        XCTAssertTrue(app.staticTexts["When a network is connected and the battery is below 1%"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        capture("settings-rules")

        let window = app.windows["Neo Coffee Buzz"]
        XCTAssertTrue(window.staticTexts["Off"].exists)
        app.buttons["Edit Rule"].firstMatch.click()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.buttons["Remove Condition"].firstMatch.click()
        editor.buttons["Cancel"].click()
        XCTAssertTrue(window.staticTexts["Off"].exists)
        app.buttons["Edit Rule"].firstMatch.click()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        // The field still has a number to hand over when its row goes.
        percent.doubleClick()
        percent.typeText("50")
        editor.buttons.matching(identifier: "Remove Condition").element(boundBy: 1).click()
        editor.buttons["Done"].click()
        XCTAssertTrue(app.staticTexts["When a network is connected"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.staticTexts["Buzz Mode"].waitForExistence(timeout: 5))
        capture("settings-rule-active")

        app.buttons["Delete Rule"].firstMatch.click()
        XCTAssertTrue(app.staticTexts["No Rules"].waitForExistence(timeout: 5))
    }

    func testRulesCanBeDraggedAndOpened() {
        let rules = [1, 2].map {
            """
            {"id":"6F9619FF-8B86-D011-B42D-00C04FC964F\($0)","conditions":[{"battery":{"_0":"below","percent":\($0)}}],\
            "target":"buzz","delay":0,"ending":{"keep":{}}}
            """
        }
        launch(["-hasOnboarded", "YES", "-interface", "window"], rules: "[\(rules.joined(separator: ","))]")
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        app.typeKey(",", modifierFlags: .command)
        let tab = app.toolbars.buttons["Rules"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.click()
        let first = app.staticTexts["When the battery is below 1%"]
        let second = app.staticTexts["When the battery is below 2%"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertLessThan(first.frame.minY, second.frame.minY)
        let middle = CGVector(dx: 0.5, dy: 0.5)
        // Not `press`, which is a touch on macOS 27.
        first.coordinate(withNormalizedOffset: middle).click(
            forDuration: 0.3,
            thenDragTo: second.coordinate(withNormalizedOffset: middle).withOffset(CGVector(dx: 0, dy: 40)),
            withVelocity: .slow, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1)
        capture("settings-rules-dragged")
        XCTAssertLessThan(second.frame.minY, first.frame.minY)

        first.doubleClick()
        let editor = app.sheets.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.popUpButtons.matching(NSPredicate(format: "value == 'Immediately'")).firstMatch.click()
        app.menuItems["After"].firstMatch.click()
        for (name, text) in [("Minutes", "0"), ("Seconds", "45")] {
            let field = editor.textFields.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            field.doubleClick()
            field.typeText(text)
        }
        capture("rule-editor-delay")
        editor.buttons["Done"].click()
        XCTAssertTrue(app.staticTexts["Switch to Buzz Mode after 45 seconds"].waitForExistence(timeout: 5))
    }
}

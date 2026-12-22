import XCTest

/// Walks through each screen and keeps a screenshot of it.
@MainActor
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ arguments: [String]) {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = arguments + ["-ApplePersistenceIgnoreState", "YES"]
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
        corner.press(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: 80, dy: 80)))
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
        app.buttons["Add Other App rule"].click()
        app.buttons["Add Startup rule"].click()
        Thread.sleep(forTimeInterval: 1)
        capture("settings-rules")
    }
}

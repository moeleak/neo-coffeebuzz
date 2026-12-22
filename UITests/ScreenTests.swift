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
        window.buttons[XCUIIdentifierZoomWindow].click()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(window.frame.width, width)
        capture("mini-window")
        window.buttons[XCUIIdentifierZoomWindow].click()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(window.frame.width, width, accuracy: 1)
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
        XCTAssertTrue(app.windows["Settings"].waitForExistence(timeout: 5))
        capture("settings-general")
        app.windows["Settings"].descendants(matching: .any)["Rules"].firstMatch.click()
        app.buttons["Add Other App rule"].click()
        app.buttons["Add Startup rule"].click()
        Thread.sleep(forTimeInterval: 1)
        capture("settings-rules")
    }
}

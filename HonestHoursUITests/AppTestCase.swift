import XCTest

/// Drives the real app on an iPhone simulator, and saves a screenshot of each state.
class AppTestCase: XCTestCase {
    @MainActor
    func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"] + extra
        // The example data is a London week, so the phone is put in London too.
        app.launchEnvironment["TZ"] = "Europe/London"
        app.launch()
        return app
    }

    /// Keeps a screenshot in the test results, and in SHOTS_DIR when the build server sets it.
    @MainActor
    func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            // The small-phone run sets a prefix so its pictures sit beside the others.
            let prefix = ProcessInfo.processInfo.environment["SHOTS_PREFIX"] ?? ""
            let file = URL(fileURLWithPath: folder).appendingPathComponent(prefix + name + ".png")
            try? shot.pngRepresentation.write(to: file)
        }
    }

    @MainActor
    func status(_ app: XCUIApplication, beginsWith text: String) -> Bool {
        let match = NSPredicate(format: "identifier == 'statusLine' AND label BEGINSWITH %@", text)
        return app.staticTexts.matching(match).firstMatch.waitForExistence(timeout: 10)
    }

    /// Waits for anything on screen with this identifier.
    @MainActor
    func appears(_ app: XCUIApplication, _ identifier: String, timeout: TimeInterval = 10) -> Bool {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch.waitForExistence(timeout: timeout)
    }

    /// Waits for anything on screen with this identifier whose text or value contains `text`.
    @MainActor
    func reads(_ app: XCUIApplication, _ identifier: String, _ text: String, timeout: TimeInterval = 10) -> Bool {
        let match = NSPredicate(format: "identifier == %@ AND (label CONTAINS %@ OR value CONTAINS %@)", identifier, text, text)
        return app.descendants(matching: .any).matching(match).firstMatch.waitForExistence(timeout: timeout)
    }

    /// Replaces what is in the text box of the alert on screen, then presses Save.
    @MainActor
    func answer(_ app: XCUIApplication, with text: String) {
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "A box to type in should appear")
        field.tap()
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        app.alerts.buttons["Save"].tap()
    }

    /// Waits for anything on screen with this identifier whose text contains `text`.
    @MainActor
    func shows(_ app: XCUIApplication, _ identifier: String, containing text: String, timeout: TimeInterval = 10) -> Bool {
        let match = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text)
        return app.descendants(matching: .any).matching(match).firstMatch.waitForExistence(timeout: timeout)
    }
}

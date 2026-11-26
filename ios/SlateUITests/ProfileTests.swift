import XCTest

/// The profile on preview data: it settles, collapses its header on scroll,
/// edits the Top 4, opens Edit profile and settings, and greets a new account.
final class ProfileTests: XCTestCase {
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-slatePreview", "1", "-slateOnboardingDone", "1", "-slateTab", "profile", "-slateCount", "60"] + arguments
        app.launch()
        return app
    }

    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SLATE_SHOTS"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
    }

    private func labelled(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testProfileSettlesAndCollapses() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["profile.top.edit"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["profile.top.0"].label, "Preview title 3")
        sleep(2)
        screenshot(app, "profile-top")
        app.swipeUp(velocity: .slow)
        sleep(1)
        screenshot(app, "profile-collapsed")
        app.swipeUp()
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.buttons["profile.space"].waitForExistence(timeout: 5))
        screenshot(app, "profile-bottom")
    }

    func testTopFourSwapsAndSaves() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["profile.top.edit"].waitForExistence(timeout: 15))
        app.buttons["profile.top.edit"].tap()
        let first = app.buttons["picker.slot0"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        app.buttons["picker.slot2"].tap()
        sleep(1)
        screenshot(app, "profile-picker")
        app.buttons["picker.save"].tap()
        XCTAssertTrue(labelled(app, "Preview title 9").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["profile.top.0"].label, "Preview title 9")
        XCTAssertEqual(app.buttons["profile.top.2"].label, "Preview title 3")
    }

    func testEditProfileOpensItsSheet() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["profile.edit"].waitForExistence(timeout: 15))
        app.buttons["profile.edit"].tap()
        let handle = app.textFields["edit.handle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["edit.name"].exists)
        XCTAssertTrue(app.buttons["edit.top"].exists)
        XCTAssertFalse(app.buttons["edit.save"].isEnabled)
        sleep(1)
        screenshot(app, "profile-edit")
        handle.tap()
        handle.typeText("x")
        XCTAssertTrue(app.buttons["edit.save"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["profile.edit"].waitForExistence(timeout: 5))
    }

    func testGearOpensSettings() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["profile.settings"].waitForExistence(timeout: 15))
        app.buttons["profile.settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "profile-settings")
    }

    func testNewAccountIsInvitedToStart() throws {
        let app = launch(["-slateTaste", "empty"])
        XCTAssertTrue(app.buttons["profile.top.slot0"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Find a title"].exists)
        XCTAssertTrue(app.buttons["Import history"].exists)
        sleep(2)
        screenshot(app, "profile-empty")
    }
}

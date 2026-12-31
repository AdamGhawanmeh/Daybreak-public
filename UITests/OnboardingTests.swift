import XCTest

/// Needs an app without alarms, so run it on a fresh install. Audio and real permission sheets still need a phone.
final class OnboardingTests: XCTestCase {
    let app = Phone.app
    let springboard = XCUIApplication(bundleIdentifier:"com.apple.springboard")
    override func setUpWithError() throws { try Phone.choose(self) }
    override func setUp() { continueAfterFailure = false; app.launchArguments = ["-onboarding","YES"]; app.launchEnvironment["DAYBREAK_FRESH"] = "1" }

    private func capture(_ name: String) {
        let screen = XCUIScreen.main.screenshot(), shot = XCTAttachment(screenshot:screen)
        Phone.keep(screen,name)
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }
    private func expect(_ title: String) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout:8),title)
        capture(title)
    }
    private var next: XCUIElement { app.buttons["onboarding.next"] }

    func testFirstAlarm() {
        app.launch()
        app.launchEnvironment = [:] // Later launches keep what was made.
        expect("Welcome to Daybreak"); next.tap()
        expect("Get up by doing"); next.tap()
        expect("Yours alone"); next.tap()
        expect("When do you get up?"); next.tap()
        expect("Pick a sound"); next.tap()
        expect("What gets you moving?")
        app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Memory'")).firstMatch.tap()
        next.tap()
        expect("Wake up to a picture")

        app.terminate()
        app.launch()
        expect("Wake up to a picture")
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Memory'")).firstMatch.waitForExistence(timeout:5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Memory'")).firstMatch.isSelected,"choices survive a relaunch")
        next.tap()
        expect("Wake up to a picture"); next.tap()

        expect("Let the alarm through")
        let finish = app.staticTexts["Here is your alarm"]
        if next.label == "Allow access" {
            next.tap()
            let end = Date().addingTimeInterval(25)
            while !finish.exists && Date() < end {
                let allow = springboard.alerts.buttons["Allow"]
                if allow.waitForExistence(timeout:1) { allow.tap() }
            }
        } else { next.tap() }
        expect("Here is your alarm")
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'Memory'")).firstMatch.waitForExistence(timeout:5))
        next.tap()

        XCTAssertTrue(app.buttons["Options for Morning alarm"].waitForExistence(timeout:10),"the alarm is in the list")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Every day'")).firstMatch.exists || app.buttons.matching(NSPredicate(format:"label CONTAINS 'Every day'")).firstMatch.exists)
        capture("created")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Options for Morning alarm"].waitForExistence(timeout:8))
        XCTAssertFalse(app.staticTexts["Welcome to Daybreak"].exists,"never shown when an alarm exists")

        app.buttons["Options for Morning alarm"].tap()
        let confirm = app.alerts.buttons["Delete"]
        // A tap while the menu is still opening does nothing.
        for _ in 0..<3 where !confirm.exists {
            let item = app.buttons["Delete"].firstMatch
            if item.waitForExistence(timeout:3), !confirm.exists { item.tap() }
            _ = confirm.waitForExistence(timeout:3)
        }
        XCTAssertTrue(confirm.exists)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Set your first alarm"].waitForExistence(timeout:5),"deleting the alarm does not bring the introduction back")
    }

    func testSkipping() {
        app.launch()
        expect("Welcome to Daybreak")
        app.buttons["Skip setup"].tap()
        XCTAssertTrue(app.staticTexts["Set your first alarm"].waitForExistence(timeout:5))
        app.terminate()
        app.launchArguments = []
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["Set your first alarm"].waitForExistence(timeout:8))
        XCTAssertFalse(app.staticTexts["Welcome to Daybreak"].exists,"skipping is remembered")
    }
}

import XCTest

/// Uses the real store and AlarmKit in the simulator. Audio output and Lock Screen behavior still need a phone.
final class LockTests: XCTestCase {
    let app = Phone.app
    let springboard = XCUIApplication(bundleIdentifier:"com.apple.springboard")
    override func setUpWithError() throws { try Phone.choose(self) }
    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-missionLimit","50","-skipOnboarding","YES"]
        app.launchEnvironment["DAYBREAK_FRESH"] = "1"
    }

    private func capture(_ name: String) {
        let screen = XCUIScreen.main.screenshot(), shot = XCTAttachment(screenshot:screen)
        Phone.keep(screen,name)
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }
    /// AlarmKit first, then notifications.
    private func allowPrompts(_ seconds: TimeInterval) {
        var allowed = 0
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            let allow = springboard.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout:1) { capture("permission"); allow.tap(); allowed += 1; if allowed == 2 { return } }
        }
    }
    /// The system's own alert can arrive at the same moment and take the first tap.
    private func startMission(_ reason: String = "the mission opens") {
        let begin = app.buttons["Start mission"], question = app.staticTexts["question"]
        begin.tap()
        if !question.waitForExistence(timeout:5), begin.exists { begin.tap() }
        XCTAssertTrue(question.waitForExistence(timeout:8),reason)
    }
    private func count(_ id: String) -> Int {
        // The "Good morning!" picture covers the screen for a moment and takes every tap.
        XCTAssertTrue(app.staticTexts["Alarm complete"].waitForNonExistence(timeout:6))
        let tab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(tab.waitForExistence(timeout:5))
        tab.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout:5))
        let row = app.descendants(matching:.any)[id]
        for _ in 0..<4 where !row.exists { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout:5))
        return Int((row.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? row.label.filter(\.isNumber)) ?? -1
    }
    private func expectSignals(_ expected: Int,_ reason: String) {
        // Cancellation runs right after the screen changes.
        let end = Date().addingTimeInterval(6)
        while count("registered") != expected && Date() < end { Thread.sleep(forTimeInterval:0.5) }
        XCTAssertEqual(count("registered"),expected,reason)
        XCTAssertEqual(count("strays"),0,"no alert without an alarm")
    }
    private func deleteAlarm(_ name: String = "Seeded alarm") {
        app.tabBars.buttons["Alarm"].tap()
        app.buttons["Options for \(name)"].tap()
        Thread.sleep(forTimeInterval:2.5) // The clock keeps ticking under an open menu.
        app.buttons["Delete"].tap()
        let confirm = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout:5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Set your first alarm"].waitForExistence(timeout:5))
    }
    /// The AlarmKit alert outside the app. The reminder banner says "not finished" and does not count.
    private func waitForSystemAlert(_ timeout: TimeInterval) -> Bool {
        let match = NSPredicate(format:"label CONTAINS 'Seeded alarm' AND NOT label CONTAINS 'not finished'")
        let found = springboard.descendants(matching:.any).matching(match).firstMatch.waitForExistence(timeout:timeout)
        if !found { let tree = XCTAttachment(string:springboard.debugDescription); tree.name = "springboard"; tree.lifetime = .keepAlways; add(tree) }
        return found
    }
    /// Grids load their lower rows only when they come near.
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<5 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.waitForExistence(timeout:5))
    }
    private func solve() {
        let question = app.staticTexts["question"]
        XCTAssertTrue(question.waitForExistence(timeout:5))
        let sum = question.label.split(separator:"+").compactMap { Int($0.trimmingCharacters(in:.whitespaces)) }.reduce(0,+)
        for digit in String(sum) { app.buttons[String(digit)].tap() }
        app.buttons["Check"].tap()
    }

    func testMissionSurvivesLeavingAndForceClose() {
        app.launchEnvironment["DAYBREAK_SEED"] = "100"
        app.launchEnvironment["DAYBREAK_RETRY"] = "300" // An alert soon after leaving can only be the one pulled in close.
        app.launch()
        allowPrompts(12)
        expectSignals(12,"the alarm, three retries and eight reserves are registered with AlarmKit")
        let begin = app.buttons["Start mission"]
        XCTAssertTrue(begin.waitForExistence(timeout:110),"the alarm takes over at its due time")
        capture("ringing")
        startMission()
        solve()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5))

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval:12) // Daybreak rings on by itself.
        capture("after-leaving")
        app.terminate()
        XCTAssertTrue(waitForSystemAlert(45),"without the app, iOS rings within seconds")
        capture("after-closing")
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5),"progress and lock survive the background")
        XCTAssertFalse(app.tabBars.buttons["Alarm"].exists && app.tabBars.buttons["Alarm"].isHittable)
        capture("resumed")

        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:8),"a force close returns to the same round")
        capture("relaunched")
        solve()

        XCTAssertTrue(app.staticTexts["How do you feel?"].waitForExistence(timeout:8))
        capture("finished")
        expectSignals(0,"finishing cancels every backup")
        capture("backups-cancelled")
        app.terminate()
        app.launch()
        XCTAssertFalse(app.staticTexts["question"].waitForExistence(timeout:4),"a finished alarm does not return")
    }

    func testBackupRingsAfterForceClose() {
        app.launchEnvironment["DAYBREAK_SEED"] = "35"
        app.launchEnvironment["DAYBREAK_RETRY"] = "30"
        app.launch()
        allowPrompts(12)
        XCTAssertTrue(app.buttons["Start mission"].waitForExistence(timeout:60))
        startMission()
        Thread.sleep(forTimeInterval:32) // Past the first retry time, so the original schedule has been moved.
        capture("held-back")
        XCTAssertFalse(springboard.alerts.firstMatch.exists,"no permission prompt covers a mission")
        app.terminate()
        XCTAssertTrue(waitForSystemAlert(50),"a registered backup rings without the app")
        capture("after-force-close")
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout:8))
    }

    /// The buttons on the side of the iPhone stop a system alert as well. That must never be the end of an alarm.
    func testStopOnTheAlertIsNotTheEnd() {
        app.launchEnvironment["DAYBREAK_SEED"] = "35"
        app.launchEnvironment["DAYBREAK_ROUTINE"] = "1" // No mission.
        app.launchEnvironment["DAYBREAK_RETRY"] = "300" // The next alert can only come from the stop itself.
        app.launch()
        allowPrompts(12)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(waitForSystemAlert(60))
        let stop = springboard.buttons.matching(NSPredicate(format:"label CONTAINS[c] 'stop' OR label CONTAINS[c] 'close' OR label CONTAINS[c] 'dismiss'")).firstMatch
        if !stop.waitForExistence(timeout:5) { let tree = XCTAttachment(string:springboard.debugDescription); tree.name = "springboard"; tree.lifetime = .keepAlways; add(tree) }
        capture("before-stop")
        stop.tap()
        Thread.sleep(forTimeInterval:3)
        capture("after-stop")
        app.activate()
        XCTAssertTrue(app.buttons["Dismiss"].waitForExistence(timeout:10),"it goes on ringing until it is dismissed in Daybreak")
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(app.staticTexts["Make the bed"].waitForExistence(timeout:10))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout:5))
        app.buttons["Finish"].tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout:8))
        expectSignals(0,"nothing is left to ring")
    }

    /// The app once stopped answering now and then as an alarm came due on screen, so a single pass says little.
    func testRingsOnScreenEveryTime() {
        for round in 1...5 {
            app.launchEnvironment["DAYBREAK_SEED"] = "20"
            app.launch()
            if round == 1 { allowPrompts(12) }
            XCTAssertTrue(app.buttons["Start mission"].waitForExistence(timeout:60),"round \(round) shows the ringing screen")
            Thread.sleep(forTimeInterval:8) // The system alert arrives and is silenced meanwhile.
            startMission("round \(round) still answers")
            app.terminate()
        }
    }

    /// An open preview gives way to the real alarm, and the alarm is finished as usual.
    func testRingsDuringAPreview() {
        app.launchEnvironment["DAYBREAK_SEED"] = "60"
        app.launch()
        allowPrompts(6)
        let options = app.buttons["Options for Seeded alarm"], preview = app.buttons["Preview"], close = app.buttons["Close"]
        XCTAssertTrue(options.waitForExistence(timeout:8))
        options.tap()
        XCTAssertTrue(preview.waitForExistence(timeout:5))
        preview.tap()
        // A tap while the menu is still opening does nothing.
        if !close.waitForExistence(timeout:4), preview.exists { preview.tap() }
        XCTAssertTrue(close.waitForExistence(timeout:5),"the preview is open")
        XCTAssertTrue(app.buttons["Start mission"].waitForExistence(timeout:75),"the real alarm takes over")
        XCTAssertFalse(close.exists,"the preview is gone")
        Thread.sleep(forTimeInterval:8) // The system alert arrives and is silenced meanwhile.
        capture("rings-over-preview")
        startMission()
        solve()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:8))
        solve()
        XCTAssertTrue(app.staticTexts["How do you feel?"].waitForExistence(timeout:8))
        expectSignals(0,"a finished alarm leaves nothing behind")
    }

    /// Yesterday was never finished. Today must ring anyway, without the app, and replace it.
    func testUnfinishedDayDoesNotBlockTheNext() {
        app.launchEnvironment["DAYBREAK_SEED"] = "40"
        app.launchEnvironment["DAYBREAK_DAILY"] = "1"
        app.launchEnvironment["DAYBREAK_UNFINISHED"] = "1"
        app.launchEnvironment["DAYBREAK_RETRY"] = "300" // Yesterday's retries stay minutes away.
        app.launch()
        allowPrompts(8)
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5),"yesterday is still locked")
        capture("yesterday")
        app.terminate()
        XCTAssertTrue(waitForSystemAlert(110),"today rings although yesterday was never finished")
        capture("today-rings")
        app.launchEnvironment = [:]
        app.launch()
        let begin = app.buttons["Start mission"]
        XCTAssertTrue(begin.waitForExistence(timeout:8),"today starts from the ringing screen")
        capture("today")
        startMission()
        XCTAssertTrue(app.staticTexts["1 / 2"].waitForExistence(timeout:5),"yesterday's progress does not carry over")
        solve()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5))
        solve()
        XCTAssertTrue(app.staticTexts["How do you feel?"].waitForExistence(timeout:8))
        // One weekly alert for all days, 3 retries and 8 reserves for tomorrow, 3 retries for the day after.
        expectSignals(15,"only the coming days remain")
        app.tabBars.buttons["Report"].tap()
        app.segmentedControls.buttons["Wake-up"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Not finished'")).firstMatch.waitForExistence(timeout:5))
        deleteAlarm()
        expectSignals(0,"deleting a repeating alarm cancels all of its days")
    }

    func testLimitedRoomKeepsTheMostImportantAlerts() {
        app.launchEnvironment["DAYBREAK_SEED"] = "900"
        app.launchEnvironment["DAYBREAK_DAILY"] = "1"
        app.launchEnvironment["DAYBREAK_CEILING"] = "7"
        app.launch()
        allowPrompts(12)
        expectSignals(7,"alerts stay within the limit")
        app.tabBars.buttons["Alarm"].tap()
        XCTAssertFalse(app.staticTexts["Incomplete · Retry in Settings"].exists,"dropping reserves is not a failure")
        deleteAlarm()
        expectSignals(0,"nothing is left behind")
    }

    /// A mission that is left alone gives way to the ringing screen, and its solved rounds stay solved.
    func testIdleMissionRingsAgain() {
        app.launchArguments = ["-missionLimit","10","-skipOnboarding","YES"]
        app.launchEnvironment["DAYBREAK_SEED"] = "30"
        app.launchEnvironment["DAYBREAK_RETRY"] = "300"
        app.launch()
        allowPrompts(8)
        let begin = app.buttons["Start mission"]
        XCTAssertTrue(begin.waitForExistence(timeout:50))
        startMission()
        solve()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5))
        XCTAssertTrue(begin.waitForExistence(timeout:20),"ten idle seconds bring the alarm back")
        capture("idle")
        startMission()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5))
        solve()
        XCTAssertTrue(app.staticTexts["How do you feel?"].waitForExistence(timeout:8))
        expectSignals(0,"finishing cancels every backup")
    }

    func testBuildAnAlarm() {
        app.launch()
        app.buttons["Add alarm"].tap()
        let title = app.textFields["Alarm label"]
        XCTAssertTrue(title.waitForExistence(timeout:5))
        for _ in 0..<3 where !app.buttons["Add mission"].isHittable { app.swipeUp() }
        app.buttons["Add mission"].tap()
        capture("missions")
        XCTAssertTrue(app.navigationBars["Missions"].waitForExistence(timeout:5))
        reveal(app.staticTexts["Memory"])
        app.staticTexts["Memory"].tap()
        XCTAssertTrue(app.buttons["Preview"].waitForExistence(timeout:5))
        capture("memory-settings")
        app.buttons["Preview"].tap()
        // The easiest board is shown for one second, which a slow simulator can miss.
        let board = NSPredicate(format:"label == 'Memorize the squares' OR label ENDSWITH ' left'")
        XCTAssertTrue(app.staticTexts.matching(board).firstMatch.waitForExistence(timeout:5))
        app.buttons["Close"].firstMatch.tap()
        app.buttons["Add mission"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Remove Memory"].waitForExistence(timeout:5),"the mission has its slot")
        capture("editor")
        app.buttons["Save"].tap()
        allowPrompts(8)
        XCTAssertTrue(app.buttons["Options for Alarm"].waitForExistence(timeout:8))
        capture("saved")
    }

    /// Ends an alarm, leaves the app in the middle of the routine and finishes it after a restart.
    func testMorningRoutine() {
        app.launchEnvironment["DAYBREAK_SEED"] = "25"
        app.launchEnvironment["DAYBREAK_ROUTINE"] = "1"
        app.launch()
        allowPrompts(8)
        let dismiss = app.buttons["Dismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout:40))
        dismiss.tap()
        XCTAssertTrue(app.staticTexts["Make the bed"].waitForExistence(timeout:8))
        capture("routine")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Shower"].waitForExistence(timeout:5))
        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["Shower"].waitForExistence(timeout:8),"the routine goes on where it was")
        app.buttons["Give up"].firstMatch.tap()
        capture("give-up")
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout:5) || app.buttons.matching(identifier:"Give up").count > 1)
        // The question can be a popover without a cancel button. A tap beside it closes it.
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.1)).tap()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout:5))
        finish.tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout:8))
        expectSignals(0,"the routine leaves no alarm behind")
    }
    /// The preview runs the real mission, so solving it once closes it.
    func testColourTrap() {
        app.launch()
        app.buttons["Add alarm"].tap()
        XCTAssertTrue(app.textFields["Alarm label"].waitForExistence(timeout:5))
        for _ in 0..<3 where !app.buttons["Add mission"].isHittable { app.swipeUp() }
        app.buttons["Add mission"].tap()
        let tile = app.staticTexts["Colour trap"]
        XCTAssertTrue(app.navigationBars["Missions"].waitForExistence(timeout:5))
        reveal(tile)
        tile.tap()
        XCTAssertTrue(app.buttons["Preview"].waitForExistence(timeout:5))
        app.buttons["Preview"].tap()
        let word = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'printed in'")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout:5))
        capture("colours")
        let ink = String(word.label.split(separator:" ").last ?? "")
        app.buttons[ink].tap()
        XCTAssertTrue(word.waitForNonExistence(timeout:5),"the right answer ends the preview, which is one round")
        XCTAssertTrue(app.buttons["Add mission"].waitForExistence(timeout:5))
    }
    /// Every piece has to be on the screen, or nobody could solve it.
    func testPuzzle() {
        app.launchEnvironment["DAYBREAK_DEMO"] = "puzzle"
        app.launch()
        XCTAssertTrue(app.buttons["Piece 9"].waitForExistence(timeout:10))
        for n in 1...9 { XCTAssertTrue(app.buttons["Piece \(n)"].isHittable,"piece \(n)") }
        for n in 1...9 {
            let piece = app.buttons["Piece \(n)"]
            guard piece.value as? String != "In place" else { continue }
            let other = app.buttons.matching(NSPredicate(format:"value == %@","At place \(n)")).firstMatch.label
            piece.tap(); app.buttons[other].tap()
        }
        XCTAssertTrue(app.staticTexts["Done!"].waitForExistence(timeout:4))
    }
    /// Saves a backup with the system's file page, deletes the alarm and brings it back.
    func testBackup() {
        app.launchEnvironment["DAYBREAK_SEED"] = "7200"
        app.launch()
        allowPrompts(8)
        XCTAssertTrue(app.buttons["Options for Seeded alarm"].waitForExistence(timeout:8))
        func openPage() {
            app.tabBars.buttons["Settings"].tap()
            let row = app.buttons["Backup"].firstMatch
            for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
            XCTAssertTrue(app.buttons["Save a backup"].waitForExistence(timeout:5))
        }
        openPage()
        app.buttons["Save a backup"].tap()
        let save = app.navigationBars.buttons.matching(NSPredicate(format:"label IN {'Save','Move','Export'}")).firstMatch
        if !save.waitForExistence(timeout:20) { let tree = XCTAttachment(string:app.debugDescription); tree.lifetime = .keepAlways; add(tree); capture("save-page") }
        save.tap()
        XCTAssertTrue(app.staticTexts["Backup saved."].waitForExistence(timeout:10))
        app.alerts.buttons["OK"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        deleteAlarm()
        openPage()
        app.buttons["Load a backup"].tap()
        let file = app.cells.matching(NSPredicate(format:"label BEGINSWITH 'Daybreak 2'")).firstMatch
        // The page opens on the recent files. The backup was saved to the phone itself.
        if !file.waitForExistence(timeout:6) {
            let browse = app.tabBars.buttons["Browse"], phone = app.descendants(matching:.any).matching(NSPredicate(format:"label == 'On My iPhone'")).firstMatch
            if browse.exists { browse.tap() }
            if !file.waitForExistence(timeout:4), phone.exists, phone.isHittable { phone.tap() }
        }
        if !file.waitForExistence(timeout:10) { let tree = XCTAttachment(string:app.debugDescription); tree.lifetime = .keepAlways; add(tree); capture("open-page") }
        file.tap()
        let open = app.navigationBars.buttons["Open"]
        if open.waitForExistence(timeout:2), open.isEnabled { open.tap() }
        let replace = app.buttons["Replace"]
        XCTAssertTrue(replace.waitForExistence(timeout:10))
        capture("replace")
        replace.tap()
        XCTAssertTrue(app.staticTexts["Backup loaded."].waitForExistence(timeout:15))
        app.alerts.buttons["OK"].tap()
        app.navigationBars.buttons.firstMatch.tap() // Back to the settings, which are read at the end.
        app.tabBars.buttons["Alarm"].tap()
        XCTAssertTrue(app.buttons["Options for Seeded alarm"].waitForExistence(timeout:5))
        XCTAssertEqual(count("strays"),0)
    }
    /// Daily alarms rest on vacation, and the schedule returns when it ends.
    func testVacation() {
        app.launchEnvironment["DAYBREAK_SEED"] = "3600"
        app.launchEnvironment["DAYBREAK_DAILY"] = "1"
        app.launch()
        allowPrompts(8)
        XCTAssertTrue(app.buttons["Options for Seeded alarm"].waitForExistence(timeout:8))
        app.buttons["Alarm options"].tap()
        app.buttons["Vacation"].tap()
        let start = app.buttons["Start vacation"]
        // A tap while the menu is still opening does nothing.
        if !start.waitForExistence(timeout:4), app.buttons["Vacation"].exists { app.buttons["Vacation"].tap() }
        XCTAssertTrue(start.waitForExistence(timeout:5))
        capture("vacation")
        start.tap()
        let banner = app.buttons["vacation"]
        XCTAssertTrue(banner.waitForExistence(timeout:5))
        let warning = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'Incomplete'")).firstMatch
        XCTAssertFalse(warning.exists,"the alarm is being registered again, which is no reason to warn")
        capture("on-vacation")
        XCTAssertGreaterThan(count("registered"),0,"today's alarm is before the vacation and still rings")
        XCTAssertEqual(count("strays"),0)
        app.tabBars.buttons["Alarm"].tap()
        banner.tap()
        for _ in 0..<3 where !app.buttons["End vacation"].isHittable { app.swipeUp() }
        app.buttons["End vacation"].tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout:5))
        XCTAssertGreaterThan(count("registered"),0)
        XCTAssertEqual(count("strays"),0)
    }
    func testOneDayAlarm() {
        app.launch()
        app.buttons["Add alarm"].tap()
        XCTAssertTrue(app.textFields["Alarm label"].waitForExistence(timeout:5))
        app.buttons["On a day"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout:5))
        capture("one-day")
        app.buttons["Save"].tap()
        allowPrompts(8)
        XCTAssertTrue(app.buttons["Options for Alarm"].waitForExistence(timeout:8))
        XCTAssertFalse(app.staticTexts["Every day"].exists)
        deleteAlarm("Alarm") // It is due within a minute and would ring in the next test.
        expectSignals(0,"nothing is left to ring")
    }

    func testNightDetail() {
        app.launchEnvironment["DAYBREAK_DEMO"] = "report"
        app.launch()
        let night = app.buttons.matching(NSPredicate(format:"label CONTAINS 'quiet'")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout:8))
        app.buttons["Month"].tap()
        capture("month")
        night.tap()
        XCTAssertTrue(app.buttons["Delete session"].waitForExistence(timeout:5))
        capture("night")
    }
}

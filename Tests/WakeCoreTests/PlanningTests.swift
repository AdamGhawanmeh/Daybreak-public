import XCTest
@testable import WakeCore

final class PlanningTests: XCTestCase {
    let monday = Date(timeIntervalSince1970: 1704067200 + 7 * 3600) // 2024-01-01 07:00 UTC
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    func day(_ n: Double, _ seconds: Double = 0) -> Date { monday.addingTimeInterval(n * 86400 + seconds) }
    func date(_ d: Int, _ m: Int = 1) -> CalendarDay { CalendarDay(year: 2024, month: m, day: d) }
    func alarm(_ days: Set<Int> = Set(1...7), at n: Double = 0, change: (inout Rule) -> Void = { _ in }) -> Occurrence {
        var rule = Rule(); rule.weekdays = days
        change(&rule)
        return Occurrence(rule, at: day(n), calendar: utc)
    }

    // MARK: One day
    func testSingleDay() throws {
        var rule = Rule(); rule.day = date(5)
        XCTAssertEqual(rule.next(after: day(0), calendar: utc), day(4))
        XCTAssertNil(rule.next(after: day(4), calendar: utc), "over once it rang")
        XCTAssertEqual(rule.revived(after: day(6), calendar: utc).next(after: day(6), calendar: utc), day(7))
        XCTAssertEqual(rule.revived(after: day(1), calendar: utc).day, date(5), "a day still to come is kept")
        let a = Occurrence(rule, at: day(4), calendar: utc)
        XCTAssertNil(a.weekly); XCTAssertNil(a.upcoming)
        let off = try XCTUnwrap(a.concluded(at: day(4, 60), calendar: utc))
        XCTAssertFalse(off.rule.enabled); XCTAssertNil(off.rule.day)
        // Weekdays win over a day left behind by the editor.
        rule.weekdays = [3]; XCTAssertEqual(rule.next(after: day(0), calendar: utc), day(1))
        XCTAssertEqual(try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(rule)), rule)
    }
    func testSingleDayWhenTheClocksChange() {
        var berlin = Calendar(identifier: .gregorian); berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        var rule = Rule(); rule.hour = 2; rule.minute = 30; rule.day = date(31, 3) // 2:30 does not exist that night.
        let ring = rule.next(after: day(0), calendar: berlin)!
        XCTAssertEqual(berlin.dateComponents([.day, .hour, .minute], from: ring), DateComponents(day: 31, hour: 3, minute: 0))
    }

    // MARK: Vacation
    func testVacationLeavesOutRepeatingAlarms() throws {
        let a = alarm(), trip = Vacation(days: Pause(first: date(3), last: date(9)), habits: false)
        let b = try XCTUnwrap(a.resting(trip.pause(for: a.rule), at: day(0, -60), calendar: utc))
        XCTAssertEqual(b.id, a.id); XCTAssertEqual(b.weekly, a.weekly)
        XCTAssertEqual(b.due, day(0))
        XCTAssertEqual(b.upcoming?.map(\.due), [1, 9, 10, 11, 12, 13, 14].map { day($0) })
        // The weekly alert would ring on every one of those days.
        XCTAssertFalse(b.repeatsWeekly(at: day(0, -60)))
        XCTAssertFalse(Roster.owned([b], at: day(0, -60)).contains(b.weekly!))
        XCTAssertTrue(Roster.ranked([b], at: day(0, -60), calendar: utc).allSatisfy { !trip.days.contains($0.signal.date, calendar: utc) })
        XCTAssertEqual(b.successor(after: day(1, 60), calendar: utc)?.due, day(9))
        XCTAssertNil(b.resting(trip.days, at: day(0, -60), calendar: utc), "nothing left to change")
        // Afterwards the weekly alert takes over again.
        XCTAssertTrue(b.successor(after: day(1, 60), calendar: utc)!.repeatsWeekly(at: day(9)))
        XCTAssertNil(b.resting(nil, at: day(1, 60), calendar: utc), "still ringing")
        let back = try XCTUnwrap(b.successor(after: day(1, 60), calendar: utc)?.resting(nil, at: day(1, 60), calendar: utc))
        XCTAssertEqual(back.due, day(2)); XCTAssertTrue(back.repeatsWeekly(at: day(1, 60)))
    }
    func testVacationIsOnlyForWhatRepeats() {
        let trip = Vacation(days: Pause(first: date(9), last: date(3)), habits: false)
        XCTAssertEqual(trip.days.first, date(3), "either order")
        var once = Rule(); once.day = date(5)
        XCTAssertNil(trip.pause(for: once)); XCTAssertEqual(once.next(after: day(0), calendar: utc), day(4))
        var habit = Rule(); habit.weekdays = [1]; habit.habit = UUID()
        XCTAssertNil(trip.pause(for: habit))
        XCTAssertNotNil(Vacation(days: trip.days, habits: true).pause(for: habit))
    }
    func testVacationKeepsSkipsSnoozesAndRinging() throws {
        let pause = Pause(first: date(5), last: date(6))
        let skipped = try XCTUnwrap(alarm(at: 1).togglingSkip(now: day(0, 60), calendar: utc)?.resting(pause, at: day(0, 60), calendar: utc))
        XCTAssertEqual(skipped.due, day(2)); XCTAssertEqual(skipped.skipped, day(1))
        XCTAssertNil(alarm().resting(pause, at: day(0, 10), calendar: utc), "a ringing alarm is left alone")
        let snoozed = try XCTUnwrap(alarm().snoozed(now: day(0, 10), calendar: utc)?.resting(pause, at: day(0, 20), calendar: utc))
        XCTAssertEqual(snoozed.due, day(0, 310)); XCTAssertEqual(snoozed.upcoming?.prefix(4).map(\.due), [1, 2, 3, 6].map { day($0) })
    }
    func testVacationEndsEarly() {
        let pause = Pause(first: date(3), last: date(9))
        XCTAssertNil(pause.cut(at: day(1), calendar: utc)); XCTAssertNil(pause.cut(at: day(2), calendar: utc))
        XCTAssertEqual(pause.cut(at: day(4), calendar: utc), Pause(first: date(3), last: date(4)))
        XCTAssertFalse(pause.isOver(at: day(8), calendar: utc)); XCTAssertTrue(pause.isOver(at: day(9), calendar: utc))
    }
    func testHabitsRestOnVacation() {
        var habit = Habit(title: "Read", emoji: "📖", goal: "", times: [600], created: day(-5))
        XCTAssertEqual(HabitDay.state(of: habit, on: day(1), entries: [], now: day(4), calendar: utc), .missed)
        habit.pauses = [Pause(first: date(2), last: date(3))]
        XCTAssertEqual(HabitDay.state(of: habit, on: day(1), entries: [], now: day(4), calendar: utc), .off)
        XCTAssertEqual(HabitDay.state(of: habit, on: day(3), entries: [], now: day(4), calendar: utc), .missed)
    }

    // MARK: Smart wake-up
    func testLightMoments() {
        let a = alarm { $0.earlyMinutes = 20 }
        XCTAssertTrue(EarlyWake.begins(a, movement: [0, 0, 2, 4], at: day(0, -900)))
        XCTAssertFalse(EarlyWake.begins(a, movement: [0, 0, 0, 1], at: day(0, -900)), "still asleep")
        XCTAssertFalse(EarlyWake.begins(a, movement: [30, 30, 0, 0], at: day(0, -900)), "moved a while ago")
        XCTAssertFalse(EarlyWake.begins(a, movement: [9, 9], at: day(0, -1201)), "too early")
        XCTAssertFalse(EarlyWake.begins(a, movement: [9, 9], at: day(0, -100)), "too late to be gentle")
        XCTAssertFalse(EarlyWake.begins(a, movement: [-1, -1, 9], at: day(0, -900)), "not measured")
        XCTAssertFalse(EarlyWake.begins(alarm(), movement: [9, 9], at: day(0, -900)), "off")
    }
    func early(_ change: (inout Rule) -> Void = { _ in }) -> Occurrence { var a = alarm(change: change); a.early = day(0, -900); return a }
    func testGentleStartLeavesTheAlarmAlone() throws {
        var a = early()
        XCTAssertEqual(a.phase(at: day(0, -901)), .scheduled)
        XCTAssertEqual(a.phase(at: day(0, -900)), .gentle); XCTAssertFalse(a.phase(at: day(0, -900)).isLocked)
        XCTAssertEqual(a.phase(at: day(0)), .ringing)
        XCTAssertTrue(a.repeatsWeekly(at: day(0, -900)), "iOS still rings at the set time")
        a.engaged = day(0, -600)
        XCTAssertEqual(a.phase(at: day(0, -500)), .early); XCTAssertEqual(a.phase(at: day(0, 1)), .mission)
        XCTAssertNil(a.departed(at: day(0, -500)), "leaving before the alarm does not make it ring")
        XCTAssertEqual(a.disengaged(at: day(0, -500))?.phase(at: day(0, -500)), .gentle)
        for foreground in [true, false] {
            var h = Handoff(); h.phase = .gentle; h.foreground = foreground; XCTAssertEqual(h.role, .gentle)
            h.phase = .early; XCTAssertEqual(h.role, .off)
        }
    }
    func testFinishedEarlyMeansTodayStaysQuiet() throws {
        let next = try XCTUnwrap(early().concluded(at: day(0, -300), calendar: utc))
        XCTAssertEqual(next.due, day(1))
        XCTAssertFalse(next.repeatsWeekly(at: day(0, -300))); XCTAssertTrue(next.repeatsWeekly(at: day(0)))
        XCTAssertFalse(Roster.ranked([next], at: day(0, -300), calendar: utc).contains { $0.signal.date < day(1) })
        var once = Occurrence(Rule(), at: day(0), calendar: utc); once.early = day(0, -900)
        let off = try XCTUnwrap(once.concluded(at: day(0, -300), calendar: utc))
        XCTAssertFalse(off.rule.enabled); XCTAssertEqual(off.due, day(1))
        XCTAssertEqual(early().concluded(at: day(0, 30), calendar: utc)?.due, day(1), "finished after it rang")
        let record = WakeHistory.recording(early(), .completed, at: day(0, -300), in: [])[0]
        XCTAssertEqual(record.scheduled, record.finished)
    }
    func testSleepingOn() throws {
        let a = try XCTUnwrap(early { $0.earlyMinutes = 30 }.dozing(at: day(0, -800)))
        XCTAssertEqual(a.phase(at: day(0, -700)), .scheduled); XCTAssertEqual(a.phase(at: day(0)), .ringing)
        XCTAssertFalse(EarlyWake.begins(a, movement: [9, 9], at: day(0, -700)), "asked once")
        XCTAssertEqual(try JSONDecoder().decode(Occurrence.self, from: JSONEncoder().encode(a)).early, a.early)
        XCTAssertEqual(a.daylight(at: day(0)), 0); XCTAssertNil(a.concluded(at: day(0, 5), calendar: utc)?.early)
    }
    func testDaylight() {
        let a = early { $0.gentleSeconds = 60 }
        XCTAssertEqual(a.daylight(at: day(0, -900)), 0); XCTAssertEqual(a.daylight(at: day(0, -600)), 0.275, accuracy: 0.001)
        XCTAssertEqual(a.daylight(at: day(0, -1)), 0.55); XCTAssertEqual(a.daylight(at: day(0)), 0.55); XCTAssertEqual(a.daylight(at: day(0, 60)), 1)
        let b = alarm { $0.gentleSeconds = 0 }
        XCTAssertEqual(b.daylight(at: day(0, -5)), 0); XCTAssertEqual(b.daylight(at: day(0, 5)), 1)
    }
    func testCheckAfterGettingUpEarly() throws {
        let check = try XCTUnwrap(early { $0.checkMinutes = 3 }.followup(now: day(0, -600), calendar: utc))
        XCTAssertEqual(check.due, day(0, -600 + 180 + 100))
        XCTAssertFalse(Roster.ranked([check], at: day(0, -600), calendar: utc).contains { $0.signal.date == day(0) }, "today's alarm is done")
        XCTAssertEqual(check.concluded(at: day(0, -400), calendar: utc)?.due, day(1))
        // Not confirmed: the check itself rings, and finishing that is still before the set time.
        XCTAssertEqual(check.concluded(at: day(0, -300), calendar: utc)?.due, day(1))
    }

    // MARK: Routine
    func testRoutine() throws {
        var rule = Rule(); XCTAssertNil(RoutineRun(rule, at: monday))
        rule.routine = []; XCTAssertNil(RoutineRun(rule, at: monday))
        rule.routine = [RoutineStep(picture: "bed", name: "Make the bed", minutes: 2), RoutineStep(picture: "shower", name: "Shower", minutes: 10)]
        var run = try XCTUnwrap(RoutineRun(rule, at: monday))
        XCTAssertEqual(run.current?.picture, "bed")
        run.back(at: monday); XCTAssertEqual(run.step, 0)
        run.advance(at: day(0, 60)); XCTAssertEqual(run.current?.picture, "shower"); XCTAssertEqual(run.since, day(0, 60)); XCTAssertNil(run.ended)
        XCTAssertFalse(run.isStale(at: day(0, 3600))); XCTAssertTrue(run.isStale(at: day(0, 4 * 3600)))
        var left = run; left.giveUp(at: day(0, 90)); XCTAssertFalse(left.isDone); XCTAssertNotNil(left.ended)
        run.advance(at: day(0, 600)); XCTAssertTrue(run.isDone); XCTAssertEqual(run.ended, day(0, 600))
        run.advance(at: day(0, 700)); XCTAssertEqual(run.step, 2)
        XCTAssertEqual(RoutineRun.reminders.first, 300); XCTAssertEqual(RoutineRun.reminders.last, 3600)
        XCTAssertEqual(try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(rule)), rule)
    }
}

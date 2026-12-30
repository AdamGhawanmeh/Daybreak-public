import XCTest
@testable import WakeCore

final class ScheduleTests: XCTestCase {
    let monday = Date(timeIntervalSince1970: 1704067200 + 7 * 3600) // 2024-01-01 07:00 UTC
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    func day(_ n: Double, _ seconds: Double = 0) -> Date { monday.addingTimeInterval(n * 86400 + seconds) }
    func alarm(_ days: Set<Int> = Set(1...7), change: (inout Rule) -> Void = { _ in }) -> Occurrence {
        var rule = Rule(); rule.weekdays = days
        change(&rule)
        return Occurrence(rule, at: monday, calendar: utc)
    }

    func testNextDaysAreRegisteredAhead() throws {
        let a = alarm(Set(2...6))
        XCTAssertEqual(a.upcoming?.map(\.due), [1, 2, 3, 4, 7, 8, 9].map { day($0) })
        XCTAssertEqual(a.upcoming?.map(\.signals.count), [4, 1, 1, 1, 1, 1, 1])
        XCTAssertEqual(alarm([2]).upcoming?.map(\.due), (1...7).map { day(Double($0) * 7) })
        XCTAssertNil(alarm([]).upcoming)
        // Registered even though the first day is ringing and unanswered.
        let next = try XCTUnwrap(Roster.ranked([a], at: day(0, 30), calendar: utc).first { $0.tier == .nextDay })
        XCTAssertEqual(next.signal.date, day(1))
        XCTAssertTrue(next.isWeekly)
    }
    func testUnfinishedDayGivesWayToTheNext() throws {
        var a = alarm()
        a.engaged = day(0, 20); a.progress = 2; a.departures = 1
        XCTAssertNil(a.rolled(at: day(0, 86399), calendar: utc))
        let b = try XCTUnwrap(a.rolled(at: day(1), calendar: utc))
        XCTAssertNotEqual(b.id, a.id)
        XCTAssertEqual(b.due, day(1))
        XCTAssertEqual(b.phase(at: day(1)), .ringing)
        XCTAssertEqual(b.progress, 0); XCTAssertNil(b.engaged); XCTAssertNil(b.departures)
        // The alerts already registered for that day carry over, so an alert that is sounding is recognised.
        XCTAssertEqual(b.signals.prefix(4).map(\.id), a.upcoming?[0].signals.map(\.id))
        XCTAssertEqual(b.upcoming?[0].signals[0].id, a.upcoming?[1].signals[0].id)
        XCTAssertEqual(b.upcoming?.map(\.due), (2...8).map { day(Double($0)) })
        XCTAssertEqual(b.upcoming?[0].signals.count, 4)
        XCTAssertTrue(Roster.owned([b], at: monday).isDisjoint(with: a.signals.map(\.id)), "no alert of the unfinished day survives")
    }
    func testNeverFinishedForThreeWeeksStillRingsEveryDay() throws {
        var a = alarm()
        var system = Set(Roster.ranked([a], at: day(-0.1), calendar: utc).map(\.signal.id))
        for n in 1...21 {
            let now = day(Double(n))
            // The app has not run since yesterday. One weekly alert covers every day and keeps its identity.
            XCTAssertTrue(system.contains(a.mainAlert(at: now)), "day \(n)")
            let weekly = a.weekly
            a = try XCTUnwrap(a.rolled(at: now, calendar: utc))
            XCTAssertEqual(a.due, now)
            XCTAssertEqual(a.weekly, weekly)
            XCTAssertNil(a.rolled(at: now, calendar: utc))
            system = Set(Roster.ranked([a], at: now).map(\.signal.id))
            XCTAssertEqual(a.upcoming?.count, Occurrence.runway)
        }
    }
    func testLongAbsence() throws {
        let a = alarm()
        // Ten days later at 09:00: today's alarm is two hours old and still owed.
        let b = try XCTUnwrap(a.rolled(at: day(10, 7200), calendar: utc))
        XCTAssertEqual(b.due, day(10))
        XCTAssertEqual(b.phase(at: day(10, 7200)), .ringing)
        let year = try XCTUnwrap(a.rolled(at: day(400, 60), calendar: utc))
        XCTAssertEqual(year.due, day(400))
    }
    func testSparseAlarmExpiresAfterADay() throws {
        let a = alarm([2])
        XCTAssertNil(a.rolled(at: day(0, 86399), calendar: utc))
        let b = try XCTUnwrap(a.rolled(at: day(1), calendar: utc))
        XCTAssertEqual(b.due, day(7))
        XCTAssertEqual(b.phase(at: day(1)), .scheduled)
        XCTAssertEqual(b.signals[0].id, a.upcoming?[0].signals[0].id)
        // Friday left unfinished: weekdays resume on Monday, not on the weekend.
        let friday = Occurrence(alarm(Set(2...6)).rule, at: day(4), calendar: utc)
        XCTAssertEqual(friday.rolled(at: day(5, 60), calendar: utc)?.due, day(7))
    }
    func testOneTimeAlarmStaysUntilAnswered() {
        XCTAssertNil(alarm([]).rolled(at: day(3), calendar: utc))
        XCTAssertNil(alarm([]).successor(after: day(0, 60), calendar: utc))
        XCTAssertNil(alarm { $0.enabled = false }.rolled(at: day(3), calendar: utc))
    }
    func testCompletingReusesTheNextDay() throws {
        let a = alarm()
        let b = try XCTUnwrap(a.successor(after: day(0, 90), calendar: utc))
        XCTAssertEqual(b.due, day(1))
        XCTAssertEqual(b.signals.prefix(4).map(\.id), a.upcoming?[0].signals.map(\.id))
        XCTAssertTrue(Roster.owned([b], at: monday).isDisjoint(with: a.signals.map(\.id)))
    }
    func testWakeCheckAndSnoozeKeepTheNextDay() throws {
        let a = alarm { $0.checkMinutes = 5; $0.snoozeLimit = 1 }
        let check = try XCTUnwrap(a.followup(now: day(0, 60), calendar: utc))
        XCTAssertEqual(check.upcoming?.first?.due, day(1))
        XCTAssertEqual(check.rolled(at: day(1, 5), calendar: utc)?.due, day(1))
        XCTAssertEqual(check.rolled(at: day(1, 5), calendar: utc)?.checking, false)
        XCTAssertEqual(a.snoozed(now: day(0, 60), calendar: utc)?.upcoming?.first?.due, day(1))
    }
    func testSkippedDayIsNotRegistered() throws {
        let a = alarm()
        let skipped = try XCTUnwrap(a.togglingSkip(now: day(0, -3600), calendar: utc))
        XCTAssertEqual(skipped.due, day(1))
        XCTAssertEqual(skipped.weekly, a.weekly)
        let ranked = Roster.ranked([skipped], at: day(0, -3600), calendar: utc)
        XCTAssertFalse(ranked.contains { $0.signal.date < day(1) || $0.isWeekly }, "a weekly alert cannot leave out one day")
        XCTAssertFalse(Roster.owned([skipped], at: day(0, -3600)).contains(a.weekly!), "so it is withdrawn")
        XCTAssertEqual(ranked.filter(\.isPrimary).map(\.signal.date), (1...8).map { day(Double($0)) })
        XCTAssertTrue(Roster.ranked([skipped], at: day(0, 1), calendar: utc).contains(where: \.isWeekly), "and returns afterwards")
        XCTAssertEqual(skipped.successor(after: day(1, 60), calendar: utc)?.due, day(2))
        XCTAssertEqual(skipped.rolled(at: day(2), calendar: utc)?.due, day(2))
    }
    func testDaylightSavingKeepsClockTime() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!
        var rule = Rule(); rule.weekdays = Set(1...7)
        let saturday = c.date(from: DateComponents(year: 2025, month: 3, day: 8, hour: 7))!
        let a = Occurrence(rule, at: saturday, calendar: c)
        XCTAssertEqual(a.upcoming?.map { c.component(.hour, from: $0.due) }, Array(repeating: 7, count: 7))
        let b = try XCTUnwrap(a.rolled(at: a.upcoming![0].due, calendar: c))
        XCTAssertEqual(b.due.timeIntervalSince(saturday), 23 * 3600)
    }
    func testAlarmsFromOlderVersionsAreStocked() throws {
        var old = alarm()
        old.upcoming = nil; old.weekly = nil; old.zone = nil; old.signals.removeAll { $0.reserve == true }
        let next = try XCTUnwrap(old.stocked(at: day(0, -60), calendar: utc))
        XCTAssertEqual(next.id, old.id); XCTAssertNotNil(next.weekly)
        XCTAssertEqual(next.signals.prefix(4).map(\.id), old.signals.map(\.id))
        XCTAssertEqual(next.signals.count, 12)
        XCTAssertEqual(next.upcoming?.map(\.due), (1...7).map { day(Double($0)) })
        XCTAssertNil(next.stocked(at: day(0, -60), calendar: utc))
        XCTAssertNil(next.stocked(at: day(0, 60), calendar: utc))
        XCTAssertEqual(old.rolled(at: day(1), calendar: utc)?.due, day(1))
        let decoded = try JSONDecoder().decode(Occurrence.self, from: JSONEncoder().encode(old))
        XCTAssertNil(decoded.upcoming)
    }

    func testForceCloseHeadroom() throws {
        let a = alarm([])
        let live = try XCTUnwrap(a.renewed(at: day(0, 50), margin: a.leaseMargin)).occurrence
        let last = live.signals.map(\.date).max()!
        XCTAssertGreaterThan(last.timeIntervalSince(day(0, 50)), 40 * 60)
        let dates = live.signals.map(\.date).filter { $0 > day(0, 50) }.sorted()
        for (x, y) in zip(dates, dates.dropFirst()) {
            XCTAssertGreaterThanOrEqual(y.timeIntervalSince(x), 60)
            XCTAssertLessThanOrEqual(y.timeIntervalSince(x), 600)
        }
    }
    func testLongMissionNeverLeavesWithdrawnAlertsBehind() {
        for margin in [true, false] {
            var a = alarm()
            var system = Set(Roster.ranked([a], at: day(0, -1)).map(\.signal.id))
            for second in stride(from: 0.0, to: 7200, by: 1) {
                let now = day(0, second)
                if let next = a.renewed(at: now, margin: margin ? a.leaseMargin : 0) {
                    a = next.occurrence
                    system.subtract(next.withdrawn.map(\.id))
                    system.formUnion(Roster.ranked([a], at: now).map(\.signal.id))
                }
                let future = Set(a.signals.filter { $0.date > now }.map(\.id))
                XCTAssertTrue(future.isSubset(of: system))
            }
            // Reconciling against the successor removes everything the day created.
            let b = a.successor(after: day(0, 7200), calendar: utc)!
            let left = system.intersection(Roster.owned([b], at: monday))
            XCTAssertTrue(left.isDisjoint(with: a.signals.map(\.id)))
            XCTAssertTrue(Roster.owned([], at: monday).isEmpty)
        }
    }
    func testRankingUnderPressure() {
        let now = day(0, 30)
        let ringing = alarm()
        let others = (1...12).map { n -> Occurrence in
            var rule = Rule(); rule.weekdays = Set(1...7); rule.hour = 8 + n % 12
            return Occurrence(rule, at: rule.next(after: now, calendar: utc)!, calendar: utc)
        }
        let ranked = Roster.ranked([ringing] + others, at: now, calendar: utc)
        XCTAssertGreaterThan(ranked.count, Roster.ceiling)
        let kept = ranked.prefix(Roster.ceiling)
        XCTAssertEqual(kept.filter { $0.tier == .answering }.count, 3)
        XCTAssertEqual(kept.filter { $0.tier == .alarm }.count, 12)
        XCTAssertEqual(kept.filter { $0.tier == .answeringReserve }.count, 8)
        XCTAssertEqual(kept.filter(\.isWeekly).count, 13, "every alarm keeps ringing on all of its days")
        XCTAssertEqual(ranked.map(\.tier), ranked.map(\.tier).sorted())
        // A device that accepts very little still gets the alarm being answered and the next alarms.
        XCTAssertEqual(Set(ranked.prefix(6).map(\.tier)), [.answering, .alarm])
        var off = ringing; off.rule.enabled = false
        XCTAssertTrue(Roster.ranked([off], at: now).isEmpty)
        XCTAssertTrue(Roster.owned([off], at: monday).isEmpty)
    }

    func testMissedAlarmDoesNotLockTheAppLater() throws {
        var once = alarm([])
        XCTAssertFalse(once.isMissed(at: day(0, 2500)), "alerts are still coming")
        XCTAssertTrue(once.isMissed(at: day(0, 7200)))
        let off = try XCTUnwrap(once.concluded(at: day(0, 7200), calendar: utc))
        XCTAssertFalse(off.rule.enabled); XCTAssertEqual(off.due, day(1))
        once.engaged = day(0, 30)
        XCTAssertFalse(once.isMissed(at: day(0, 7200)), "a mission that was started is still owed")
        XCTAssertEqual(alarm().concluded(at: day(0, 7200), calendar: utc)?.due, day(1))
        XCTAssertNil(alarm([]) { $0.quick = true }.concluded(at: day(0, 60), calendar: utc))
        XCTAssertTrue(alarm([]) { $0.steps = [] }.isMissed(at: day(0, 1801)))
    }
    func testMovingToAnotherTimeZone() throws {
        var angeles = Calendar(identifier: .gregorian); angeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let a = alarm(), landed = day(0, 7200) // 09:00 UTC is 01:00 in Los Angeles.
        XCTAssertNil(a.rezoned(at: landed, calendar: utc))
        let next = a.successor(after: day(0, 60), calendar: utc)!
        let moved = try XCTUnwrap(next.rezoned(at: landed, calendar: angeles))
        XCTAssertEqual(angeles.component(.hour, from: moved.due), 7)
        XCTAssertEqual(moved.due, day(0, 8 * 3600), "later the same day")
        XCTAssertEqual(moved.id, next.id); XCTAssertEqual(moved.weekly, a.weekly, "the repeating alert already follows the phone")
        XCTAssertNil(moved.rezoned(at: landed, calendar: angeles))
        // Opened by the weekly alert that has just started in the new zone.
        XCTAssertEqual(next.rezoned(at: day(0, 8 * 3600 + 5), calendar: angeles)?.phase(at: day(0, 8 * 3600 + 5)), .ringing)
        // A snooze and a quick alarm are amounts of time, not clock times.
        let snoozed = a.snoozed(now: day(0, 60), calendar: utc)!
        XCTAssertEqual(snoozed.rezoned(at: day(0, 90), calendar: angeles)?.due, snoozed.due)
        let quick = alarm([]) { $0.quick = true }
        XCTAssertEqual(quick.rezoned(at: day(0, -60), calendar: angeles)?.due, quick.due)
    }
    func testWakeCheckRepeatsUntilConfirmed() throws {
        let a = alarm { $0.checkMinutes = 3 }
        let first = try XCTUnwrap(a.followup(now: day(0, 60), calendar: utc))
        XCTAssertEqual(first.due, day(0, 60 + 180 + 100))
        XCTAssertEqual(first.phase(at: day(0, 245)), .checking)
        XCTAssertNil(first.followup(now: day(0, 245), calendar: utc), "confirmed")
        let second = try XCTUnwrap(first.followup(now: day(0, 400), calendar: utc), "it rang again, so it asks again")
        XCTAssertEqual(second.checkAt, day(0, 580))
        XCTAssertEqual(second.weekly, a.weekly)
        XCTAssertNotEqual(second.mainAlert(at: day(0, 401)), a.weekly, "the check needs its own alert")
        XCTAssertEqual(Roster.ranked([second], at: day(0, 401), calendar: utc).filter { $0.tier == .alarm }.map(\.signal.date), [second.due])
    }
    func testUnlimitedSnooze() throws {
        var a = alarm { $0.snoozeLimit = Rule.unlimited; $0.snoozeMinutes = 10 }
        for n in 1...30 { a = try XCTUnwrap(a.snoozed(now: a.due, calendar: utc)); XCTAssertEqual(a.snoozes, n) }
        XCTAssertNil(a.snoozesLeft)
        XCTAssertEqual(alarm { $0.snoozeLimit = 2 }.snoozesLeft, 2)
        XCTAssertNil(alarm { $0.snoozeLimit = 0 }.snoozed(now: day(0), calendar: utc))
    }
    func testEveningsWithoutAnAlarm() {
        // Monday 08:00, reminders at 23:30. Rings at 07:00 on Tuesday, Wednesday and Friday.
        let a = Occurrence(alarm([3, 4, 6]).rule, at: day(1), calendar: utc), now = day(0, 3600)
        func evenings(_ alarms: [Occurrence]) -> [Int] { Evenings.without(alarms, minutes: 1410, from: now, count: 7, calendar: utc).map(\.index) }
        XCTAssertEqual(evenings([a]), [2, 4, 5, 6])
        XCTAssertEqual(evenings([]), Array(0...6))
        XCTAssertEqual(evenings([a.togglingSkip(now: now, calendar: utc)!]), [0, 2, 4, 5, 6], "a skipped day has no alarm")
        var off = a; off.rule.enabled = false
        XCTAssertEqual(evenings([off]).count, 7)
        XCTAssertEqual(evenings([alarm([])].map { Occurrence($0.rule, at: day(1), calendar: utc) }), [1, 2, 3, 4, 5, 6])
    }
}

extension SleepAnalysisTests {
    func summary(levels: [Int] = [], movement: [Int]) -> SleepSummary {
        SleepAnalysis.summarize(start: start, end: start.addingTimeInterval(Double(max(levels.count, movement.count) * 60)), levels: levels, movement: movement)
    }
    func testMovementAlone() {
        var movement = Array(repeating: 20, count: 12) + Array(repeating: 0, count: 108)
        for i in 70..<74 { movement[i] = 9 }
        let s = summary(movement: movement)
        XCTAssertEqual(s.settling, 13)
        XCTAssertEqual(s.restless, 6)
        XCTAssertEqual(s.moved, 16)
    }
    func testStillPhoneIsNotSleep() {
        let s = summary(movement: Array(repeating: 0, count: 120))
        XCTAssertEqual(s.moved, 0)
        XCTAssertNil(s.quiet); XCTAssertNil(s.calm)
        // It does not change a sound estimate either.
        let levels = Array(repeating: 20, count: 120)
        XCTAssertEqual(summary(levels: levels, movement: Array(repeating: 0, count: 120)).quiet, summary(levels).quiet)
    }
    func testMovementAddsToSound() {
        var movement = Array(repeating: 0, count: 120)
        for i in 60..<64 { movement[i] = 10 }
        let s = summary(levels: Array(repeating: 20, count: 120), movement: movement)
        XCTAssertEqual(s.restless, 6)
        // A sensor that stops halfway leaves sound in charge.
        XCTAssertEqual(summary(levels: Array(repeating: 20, count: 120), movement: Array(movement.prefix(80))).segments.map(\.kind), [.quiet, .restless, .quiet])
    }
    func testMeter() {
        var m = MovementMeter()
        XCTAssertEqual(m.take(), SleepAnalysis.missing)
        for i in 0..<300 { m.add(x: 0, y: 0, z: -1 + (i % 2 == 0 ? 0.004 : 0), second: i / 5) }
        XCTAssertEqual(m.take(), 0)
        for i in 0..<300 { m.add(x: i % 5 == 1 && i < 50 ? 0.2 : 0, y: 0, z: -1, second: i / 5) }
        XCTAssertEqual(m.take(), 10)
    }
}

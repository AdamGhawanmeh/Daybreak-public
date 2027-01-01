import XCTest
@testable import WakeCore

final class RingingTests: XCTestCase {
    let due = Date(timeIntervalSince1970: 1704067200)
    func at(_ seconds: Double) -> Date { due.addingTimeInterval(seconds) }
    func pending(_ a: Occurrence, _ seconds: Double) -> [Double] {
        a.signals.filter { $0.date > at(seconds) && $0.reserve != true }.map { $0.date.timeIntervalSince(due) }
    }

    func testPhaseFollowsClockAndStoredStateOnly() throws {
        var a = Occurrence(Rule(), at: due)
        XCTAssertEqual(a.phase(at: at(-1)), .scheduled)
        XCTAssertEqual(a.phase(at: due), .ringing)
        a.engaged = at(5)
        _ = a.advance()
        let relaunched = try JSONDecoder().decode(Occurrence.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(relaunched.phase(at: at(4000)), .mission)
        XCTAssertEqual(relaunched.progress, 1)
        a.rule.enabled = false
        XCTAssertEqual(a.phase(at: at(10)), .scheduled)
    }
    func testAlarmWithoutMissionNeverEntersMission() {
        var rule = Rule(); rule.missions = []
        var a = Occurrence(rule, at: due)
        a.engaged = due
        XCTAssertEqual(a.phase(at: at(1)), .ringing)
    }
    /// 1 January 2027: a volume button ended the only alert of an alarm without a mission.
    func testAStoppedAlertRingsAgain() throws {
        var rule = Rule(); rule.missions = []
        let a = Occurrence(rule, at: due)
        XCTAssertTrue(a.signals.contains { $0.date == at(60) }, "a backup that needs no help from the app")
        let b = try XCTUnwrap(a.departed(at: at(12), delay: 20))
        XCTAssertTrue(b.signals.contains { $0.date == at(32) }, "another alert soon after the button")
        XCTAssertEqual(b.phase(at: at(13)), .ringing, "the alarm is not finished")
        XCTAssertFalse(b.isMissed(at: at(1700)))
        XCTAssertTrue(b.isMissed(at: at(1801)), "nobody is there: it ends after half an hour")
        XCTAssertNotNil(b.renewed(at: at(400)), "backups are refilled while it rings")
    }
    func testTheAppTakesOverTheSound() throws {
        let a = Occurrence(Rule(), at: due)
        XCTAssertNil(a.takenOver(at: at(-13))); XCTAssertNil(a.takenOver(at: at(-1)), "too late to change anything safely")
        let b = try XCTUnwrap(a.takenOver(at: at(-10))), hush = try XCTUnwrap(b.hush)
        XCTAssertNil(b.takenOver(at: at(-9)))
        XCTAssertEqual(b.due, due); XCTAssertEqual(hush.date, due)
        let owned = Roster.owned([b], at: at(-9)), ranked = Roster.ranked([b], at: at(-9))
        XCTAssertFalse(owned.contains(a.signals[0].id), "the loud alert is withdrawn")
        XCTAssertTrue(owned.contains(hush.id)); XCTAssertEqual(b.mainAlert(at: at(-9)), hush.id)
        XCTAssertEqual(ranked.first?.signal.id, hush.id); XCTAssertEqual(ranked.filter(\.isSilent).count, 1)
        XCTAssertEqual(ranked.filter { !$0.isSilent }.map(\.signal.date).min(), at(15), "a loud one follows if the app does not ring")
        XCTAssertTrue(b.alertIDs.contains(hush.id))
        let c = try XCTUnwrap(b.renewed(at: at(1), margin: b.leaseMargin))
        XCTAssertEqual(c.withdrawn.map(\.date), [at(15)], "an app that rings moves it back")
    }
    func testAnAppClosedWhileRingingIsFollowedByAnAlert() throws {
        var rule = Rule(); rule.retrySeconds = 300
        var a = try XCTUnwrap(Occurrence(rule, at: due).takenOver(at: at(-10)))
        // Rings in the background for four minutes. Whenever the app disappears, iOS takes over soon.
        for second in 0..<240 {
            if let next = a.renewed(at: at(Double(second)), margin: a.leaseMargin, net: Occurrence.net) { a = next.occurrence }
            let wait = try XCTUnwrap(a.signals.map { $0.date.timeIntervalSince(at(Double(second))) }.filter { $0 > 0 }.min())
            XCTAssertTrue(wait > a.leaseMargin && wait <= Occurrence.net, "\(second): \(wait)")
        }
        XCTAssertLessThan(a.signals.filter { $0.date > at(239) }.count, 16, "they do not pile up")
        XCTAssertFalse(try XCTUnwrap(a.returned(at: at(240))).occurrence.signals.contains { $0.relay == true && $0.date > at(240) })
    }
    func testTakingOverKeepsTheWeeklyAlert() throws {
        var rule = Rule(); rule.weekdays = Set(1...7)
        let a = Occurrence(rule, at: due), b = try XCTUnwrap(a.takenOver(at: at(-10))), weekly = try XCTUnwrap(a.weekly)
        XCTAssertFalse(Roster.owned([b], at: at(-9)).contains(weekly), "it would ring over the app today")
        XCTAssertFalse(Roster.ranked([b], at: at(-9)).contains { $0.isWeekly })
        XCTAssertTrue(Roster.owned([b], at: at(6)).contains(weekly), "but it returns for the next days")
        XCTAssertTrue(Roster.ranked([b], at: at(6)).contains { $0.isWeekly })
        XCTAssertNil(a.rolled(at: at(86400))?.hush, "the next day starts with a loud alert")
    }
    func testAlarmSavedWithOneAlertGetsBackups() throws {
        var rule = Rule(); rule.missions = []
        var old = Occurrence(rule, at: due); old.signals = [old.signals[0]]
        let b = try XCTUnwrap(old.stocked(at: at(-3600)))
        XCTAssertEqual(b.signals[0].id, old.signals[0].id, "the registered alert is kept")
        XCTAssertEqual(b.signals.map { $0.date.timeIntervalSince(due) }.prefix(4), [0, 60, 120, 180])
        XCTAssertEqual(b.signals.filter { $0.reserve == true }.count, Occurrence.reserveCount)
        XCTAssertNil(b.stocked(at: at(-3600)))
    }
    func testWakeCheckPhases() throws {
        var rule = Rule(); rule.checkMinutes = 1
        let check = try XCTUnwrap(Occurrence(rule, at: at(-300)).followup(now: at(-160)))
        XCTAssertEqual(check.phase(at: at(-101)), .scheduled)
        XCTAssertEqual(check.phase(at: at(-100)), .checking)
        XCTAssertEqual(check.phase(at: due), .ringing)
        XCTAssertEqual(check.nextMoment(after: at(-101)), at(-100))
        XCTAssertEqual(check.nextMoment(after: at(-60)), due)
        XCTAssertNil(check.nextMoment(after: due))
    }
    func testLegacyStateDecodes() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Occurrence(Rule(), at: due))) as? [String: Any])
        for key in ["engaged", "departures"] { object[key] = nil }
        let old = try JSONDecoder().decode(Occurrence.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.engaged)
        XCTAssertEqual(old.phase(at: due), .ringing)
    }

    func testBackupsAreRefilledWithoutTakeover() throws {
        let a = Occurrence(Rule(), at: due)
        XCTAssertNil(a.renewed(at: due))
        let next = try XCTUnwrap(a.renewed(at: at(61)))
        XCTAssertTrue(next.withdrawn.isEmpty)
        XCTAssertEqual(next.occurrence.id, a.id)
        XCTAssertEqual(pending(next.occurrence, 61), [120, 180, 240])
        let resumed = try XCTUnwrap(next.occurrence.renewed(at: at(1000))).occurrence
        XCTAssertEqual(resumed.due, due)
        XCTAssertEqual(pending(resumed, 1000), [1060, 1120, 1180])
    }
    func testTakeoverPushesNearestBackup() throws {
        let a = Occurrence(Rule(), at: due)
        XCTAssertNil(a.renewed(at: at(44), margin: a.leaseMargin))
        let next = try XCTUnwrap(a.renewed(at: at(45), margin: a.leaseMargin))
        XCTAssertEqual(next.withdrawn.map(\.id), [a.signals[1].id])
        XCTAssertEqual(pending(next.occurrence, 45), [120, 180, 240])
        XCTAssertFalse(next.occurrence.signals.contains { $0.id == a.signals[1].id })
    }
    /// Force close can happen at any second and gives no callback, so an alert must always be close.
    func testForceCloseAtAnySecondLeavesAnAlert() {
        for retry in stride(from: 30, through: 300, by: 30) {
            for count in 1...8 {
                var rule = Rule(); rule.retrySeconds = retry; rule.retryCount = count
                var a = Occurrence(rule, at: due)
                for second in 0..<900 {
                    let now = at(Double(second))
                    if let next = a.renewed(at: now, margin: a.leaseMargin) { a = next.occurrence }
                    let ahead = a.signals.filter { $0.date > now && $0.reserve != true }
                    let reserve = a.signals.filter { $0.reserve == true && $0.date > now }
                    XCTAssertEqual(reserve.count, Occurrence.reserveCount)
                    XCTAssertGreaterThan(reserve.map(\.date).min()!, ahead.map(\.date).max()!)
                    XCTAssertEqual(ahead.count, count)
                    let wait = ahead.map { $0.date.timeIntervalSince(now) }.min() ?? .infinity
                    XCTAssertGreaterThan(wait, a.leaseMargin)
                    XCTAssertLessThanOrEqual(wait, Double(retry) + a.leaseMargin)
                }
                XCTAssertEqual(Set(a.signals.map(\.id)).count, a.signals.count)
                XCTAssertLessThan(a.signals.count, 45)
            }
        }
    }
    func testLeavingPullsAlertCloseAndReturningWithdrawsIt() throws {
        let a = Occurrence(Rule(), at: due)
        let left = try XCTUnwrap(a.departed(at: at(20)))
        XCTAssertEqual(left.departures, 1)
        XCTAssertEqual(pending(left, 20), [30, 60, 120, 180])
        XCTAssertEqual(left.due, due)
        let back = try XCTUnwrap(left.returned(at: at(25)))
        XCTAssertEqual(back.withdrawn.count, 1)
        XCTAssertEqual(pending(back.occurrence, 25), [60, 120, 180])
        XCTAssertNil(back.occurrence.returned(at: at(25)))
        // An alert that already fired is history, not something to cancel.
        XCTAssertNil(left.returned(at: at(31)))
        // Repeated exits never stack close alerts.
        XCTAssertEqual(pending(try XCTUnwrap(left.departed(at: at(22))), 22), [30, 60, 120, 180])
        XCTAssertNil(a.departed(at: at(-5)))
    }
    func testNoticesFitPendingLimit() {
        XCTAssertLessThan(Occurrence.noticeOffsets.count, 32)
        XCTAssertLessThanOrEqual(Occurrence.noticeOffsets[0], 5)
        XCTAssertEqual(Occurrence.noticeOffsets, Occurrence.noticeOffsets.sorted())
    }

    func testIdleMissionRingsAgain() throws {
        let now = Date(timeIntervalSince1970: 1704067200)
        var rule = Rule(); rule.steps = [Step(.math, count: 3)]
        var a = Occurrence(rule, at: now)
        XCTAssertNil(a.disengaged(at: now), "nothing to give up on the ringing screen")
        a.engaged = now; _ = a.advance()
        let later = now.addingTimeInterval(20)
        XCTAssertEqual(Attention.left(since: now, limit: 20, at: now.addingTimeInterval(19.5)), 1)
        XCTAssertEqual(Attention.left(since: now, limit: 20, at: later), 0)
        let b = try XCTUnwrap(a.disengaged(at: later))
        XCTAssertEqual(b.phase(at: later), .ringing)
        XCTAssertEqual(b.progress, 1)
        XCTAssertEqual(b.signals.map(\.id), a.signals.map(\.id), "its alerts are untouched")
    }
    func testHandoffRoles() {
        var h = Handoff(); h.mission = .math; h.keepAlive = true
        XCTAssertEqual(h.role, .off)
        h.foreground = false
        XCTAssertEqual(h.role, .silent)
        h.phase = .ringing; h.systemAlert = true
        XCTAssertEqual(h.role, .silent, "AlarmKit leads in the background")
        h.systemAlert = false
        XCTAssertEqual(h.role, .ring, "stopping the system alert does not end the mission")
        h.foreground = true; h.systemAlert = true
        XCTAssertEqual(h.role, .ring, "the app takes over when opened")
        h.phase = .mission
        XCTAssertEqual(h.role, .mission)
        h.hushMissions = true
        XCTAssertEqual(h.role, .hushed, "silent while the mission is worked on")
        h.phase = .ringing
        XCTAssertEqual(h.role, .ring, "but never on the ringing screen")
        h.phase = .mission; h.mission = .beat
        XCTAssertEqual(h.role, .off)
        h.foreground = false; h.systemAlert = false
        XCTAssertEqual(h.role, .ring)
        h.mission = .none; h.phase = .ringing
        XCTAssertEqual(h.role, .ring, "a stopped alert does not end an alarm without a mission either")
    }
    func testKeepAlivePolicy() {
        func decide(due: Double? = 3600, battery: Double? = 0.8, charging: Bool = false) -> KeepAlivePolicy.Decision {
            KeepAlivePolicy().decide(untilDue: due, battery: battery, charging: charging)
        }
        XCTAssertEqual(decide(), .init(shouldPlay: true, nextCheck: 10), "at once, not after a delay iOS does not grant")
        XCTAssertEqual(decide(due: 4), .init(shouldPlay: true, nextCheck: 4))
        XCTAssertEqual(decide(due: 13), .init(shouldPlay: true, nextCheck: 3), "in time for the takeover")
        XCTAssertEqual(decide(due: nil), .init(shouldPlay: false, nextCheck: nil))
        XCTAssertTrue(decide(due: 40 * 3600).shouldPlay, "a suspended app would not wake up in time")
        XCTAssertFalse(decide(battery: 0.04).shouldPlay)
        XCTAssertTrue(decide(battery: 0.04, charging: true).shouldPlay)
        XCTAssertTrue(decide(due: 300, battery: 0.04).shouldPlay)
    }
}

final class SleepAnalysisTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1704067200)
    func summary(_ levels: [Int]) -> SleepSummary {
        SleepAnalysis.summarize(start: start, end: start.addingTimeInterval(Double(levels.count * 60)), levels: levels)
    }
    func testNoAudioGivesDurationOnly() {
        let s = SleepAnalysis.summarize(start: start, end: start.addingTimeInterval(3600), levels: [])
        XCTAssertEqual(s.inBed, 3600)
        XCTAssertNil(s.quiet); XCTAssertNil(s.calm); XCTAssertTrue(s.segments.isEmpty)
    }
    func testSettlingAndRestlessMinutes() {
        var levels = Array(repeating: 60, count: 15) + Array(repeating: 20, count: 105)
        for i in 60..<66 { levels[i] = 55 }
        levels[90] = 80
        let s = summary(levels)
        XCTAssertEqual(s.settling, 16)
        XCTAssertEqual(s.restless, 8)
        XCTAssertEqual(s.quiet, 96)
        XCTAssertEqual(s.segments.map(\.kind), [.settling, .quiet, .restless, .quiet])
        XCTAssertEqual(s.segments.reduce(0) { $0 + $1.minutes }, 120)
        XCTAssertEqual(s.calm ?? 0, 96.0 / 104, accuracy: 0.001)
    }
    func testGapsAreNotCountedAsSleep() {
        let s = summary(Array(repeating: 20, count: 60) + Array(repeating: SleepAnalysis.missing, count: 60))
        XCTAssertEqual(s.quiet, 60)
        XCTAssertEqual(s.segments.last, .init(kind: .unmeasured, start: 60, minutes: 60))
    }
    func testLevels() {
        XCTAssertEqual(SleepAnalysis.level(decibels: -160), 0)
        XCTAssertEqual(SleepAnalysis.level(decibels: -30), 50)
        XCTAssertEqual(SleepAnalysis.level(decibels: 3), 100)
        XCTAssertEqual(SleepAnalysis.level(decibels: -.infinity), 0)
    }
    func testBedtimeAveragesAcrossMidnight() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        let r = try XCTUnwrap(SleepAnalysis.rhythm([start.addingTimeInterval(-1800), start.addingTimeInterval(1800)], calendar: c))
        XCTAssertEqual(r.minute, 0)
        XCTAssertEqual(r.spread, 30)
        XCTAssertNil(SleepAnalysis.rhythm([], calendar: c))
    }
}

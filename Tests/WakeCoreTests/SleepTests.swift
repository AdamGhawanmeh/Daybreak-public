import XCTest
@testable import WakeCore

final class SleepTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1704063600) // 23:00 UTC
    let missing = SleepAnalysis.missing
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    func night(_ levels: [Int], minutes: Int? = nil, movement: [Int] = [], snoring: [Int] = [], loudness: [Int] = [], floors: [Int] = []) -> SleepSummary {
        SleepAnalysis.summarize(start: start, end: start.addingTimeInterval(Double((minutes ?? levels.count) * 60)), levels: levels, movement: movement, snoring: snoring, loudness: loudness, floors: floors)
    }
    func flat(_ value: Int, _ count: Int) -> [Int] { Array(repeating: value, count: count) }

    // MARK: Stages
    func testStagesOfAQuietNight() {
        let s = night(flat(60, 20) + flat(20, 100))
        XCTAssertEqual(s.latency, 21) // The disturbance reaches one minute into the quiet.
        XCTAssertEqual(s.phases.map(\.stage), [.awake, .light, .deep])
        XCTAssertEqual(s.minutes(.light), 10)
        XCTAssertEqual(s.asleep, 99)
        XCTAssertEqual(s.efficiency, 83)
        XCTAssertEqual(s.coverage, 1)
    }
    func testShortDisturbanceIsLightAndLongOneIsAwake() {
        var levels = flat(20, 300)
        for i in 100..<102 { levels[i] = 60 }
        for i in 200..<215 { levels[i] = 60 }
        let s = night(levels)
        XCTAssertEqual(s.minutes(.awake), 17)
        XCTAssertEqual(s.stages[100], .light)
        XCTAssertEqual(s.stages[207], .awake)
        XCTAssertEqual(s.stages[95], .deep)
        XCTAssertEqual(s.stages[105], .light) // A still stretch starts again.
    }
    func testStirringAtTheEndIsAwake() {
        XCTAssertEqual(night(flat(20, 100) + flat(60, 3)).stages.last, .awake)
    }
    func testTooFewStillMinutesAreNeverDeep() {
        var levels = flat(20, 120)
        for i in stride(from: 10, to: 120, by: 15) { levels[i] = 60 } // Alone, each is ignored as a disturbance but ends the stillness.
        let s = night(levels)
        XCTAssertEqual(s.minutes(.deep), 0)
        XCTAssertEqual(s.minutes(.light), 120)
    }
    func testNeverAsleep() {
        let s = night((0..<120).map { $0 % 2 == 0 ? 10 : 60 })
        XCTAssertNil(s.latency)
        XCTAssertEqual(s.asleep, 0); XCTAssertEqual(s.efficiency, 0)
        XCTAssertEqual(s.score(recovered: false)?.total, 20) // Nothing but the silence.
    }
    func testMissingEndIsMarkedUpToTheEndOfTheSession() {
        let s = night(flat(20, 60) + flat(missing, 20) + flat(20, 40), minutes: 200)
        XCTAssertEqual(s.stages.count, 200)
        XCTAssertEqual(s.minutes(.unmeasured), 100)
        XCTAssertEqual(s.coverage, 0.5)
        XCTAssertEqual(s.efficiency, 100)
        XCTAssertEqual(s.phases.map(\.stage), [.light, .deep, .unmeasured, .light, .deep, .unmeasured])
    }
    func testSteadySoundIsNotADisturbance() {
        // Rain plays for half an hour, then the room is quiet.
        let levels = flat(45, 30) + flat(10, 90), floors = flat(65, 30) + flat(42, 90)
        XCTAssertEqual(night(levels, floors: floors).latency, 0)
        XCTAssertEqual(night(levels).latency, 31)
    }

    // MARK: Snoring
    func testSnoringIsLoudButNotADisturbance() throws {
        var levels = flat(10, 120), snoring = flat(0, 120), loudness = flat(missing, 120)
        for i in 60..<90 { levels[i] = 60; snoring[i] = 40; loudness[i] = 76 }
        let s = night(levels, snoring: snoring, loudness: loudness, floors: flat(45, 120))
        XCTAssertEqual(s.asleep, 120)
        let snore = try XCTUnwrap(s.snoring)
        XCTAssertEqual(snore.minutes, 30)
        XCTAssertEqual(snore.share, 25)
        XCTAssertEqual(snore.grades, [.loud: 30])
        XCTAssertEqual(snore.severity, .heavy) // 4 x 3
        // Movement still is one.
        var movement = flat(0, 120); for i in 60..<90 { movement[i] = 10 }
        XCTAssertEqual(night(levels, movement: movement, snoring: snoring).snoring?.minutes, 0)
    }
    func testSnoringNeedsDataAndSixSeconds() {
        XCTAssertNil(night(flat(10, 60)).snoring)
        XCTAssertNil(night(flat(10, 60), snoring: flat(20, 29) + flat(missing, 31)).snoring)
        let s = night(flat(10, 60), snoring: flat(5, 59) + [6], loudness: flat(60, 60))
        XCTAssertEqual(s.snoring?.minutes, 1)
        XCTAssertEqual(night(flat(10, 60), snoring: flat(0, 60)).snoring?.severity, Snoring.Severity.none)
    }
    func testGrades() {
        XCTAssertEqual([0, 19, 20, 29, 30, 39, 40, 60].map { Snoring.Grade(above: $0) }, [.low, .low, .moderate, .moderate, .loud, .loud, .veryLoud, .veryLoud])
    }
    func testSeverity() {
        func severity(_ grade: Snoring.Grade, _ share: Double) -> Snoring.Severity { Snoring.severity(grades: [grade: 10], share: share) }
        XCTAssertEqual(Snoring.severity(grades: [:], share: 0), .none)
        XCTAssertEqual(severity(.low, 4.9), .slight)     // 2 x 1
        XCTAssertEqual(severity(.low, 5), .mild)         // 2 x 2
        XCTAssertEqual(severity(.low, 39.9), .mild)      // 2 x 3
        XCTAssertEqual(severity(.low, 40), .marked)      // 2 x 4
        XCTAssertEqual(severity(.moderate, 14.9), .mild) // 3 x 2
        XCTAssertEqual(severity(.moderate, 15), .marked) // 3 x 3
        XCTAssertEqual(severity(.moderate, 40), .heavy)  // 3 x 4
        XCTAssertEqual(severity(.veryLoud, 4), .mild)    // 4 x 1
        XCTAssertEqual(severity(.loud, 5), .marked)      // 4 x 2
        XCTAssertEqual(severity(.veryLoud, 15), .heavy)
        // The average decides: 1.9 is still the lower step, 2 is not.
        XCTAssertEqual(Snoring.severity(grades: [.low: 1, .moderate: 9], share: 20), .mild)
        XCTAssertEqual(Snoring.severity(grades: [.low: 5, .loud: 5], share: 20), .marked)
    }

    // MARK: Score
    func part(_ latency: Int?, _ asleep: Int = 480, _ efficiency: Int = 100, _ snoring: Snoring.Severity? = nil) -> SleepScore {
        SleepScore(latency: latency, asleep: asleep, efficiency: efficiency, snoring: snoring)
    }
    func testScoreParts() {
        XCTAssertEqual([0, 5, 10, 11, 20, 40, 60, 90, 120, 121].map { part($0).latency }, [85, 93, 100, 99, 85, 70, 55, 28, 0, 0])
        XCTAssertEqual(part(nil).latency, 0)
        XCTAssertEqual([0, 60, 300, 360, 420, 450, 480, 510, 540, 600, 660, 780, 900, 901].map { part(10, $0).duration }, [0, 10, 50, 65, 80, 90, 100, 90, 80, 65, 50, 25, 0, 0])
        XCTAssertEqual([0, 13, 65, 66, 90, 95, 100].map { part(10, 480, $0).efficiency }, [0, 10, 50, 51, 80, 90, 100])
        XCTAssertEqual([nil, Snoring.Severity.none, .slight, .mild, .marked, .heavy].map { part(10, 480, 100, $0).snoring }, [100, 100, 85, 55, 35, 15])
    }
    func testScoreTotalIsWeightedAndTruncated() {
        XCTAssertEqual(part(10).total, 100)
        XCTAssertEqual(part(10, 480, 100, .heavy).total, 83)
        XCTAssertEqual(part(10, 420).total, 92)
        XCTAssertEqual(part(11).total, 99) // 99.8
        XCTAssertEqual(part(nil, 0, 0, .heavy).total, 3)
    }
    func testLabels() {
        XCTAssertEqual([419, 420, 540, 541].map { SleepLength(minutes: $0) }, [.short, .recommended, .recommended, .long])
        // 19 of 60 minutes to fall asleep and nothing else: 68 %, yet a good night.
        XCTAssertEqual(night(flat(60, 18) + flat(20, 42)).efficiencyGrade, .high)
        XCTAssertEqual(night(flat(60, 20) + flat(20, 40)).efficiencyGrade, .normal)
        XCTAssertEqual(night(flat(60, 40) + flat(20, 60)).efficiencyGrade, .low)
        XCTAssertNil(night([], minutes: 60).efficiencyGrade)
    }

    // MARK: What a night supports
    func testShortNights() {
        XCTAssertEqual(night(flat(20, 29)).report(recovered: false), .tooShort)
        XCTAssertEqual(night(flat(20, 30)).report(recovered: false), .complete)
        XCTAssertNotNil(night(flat(20, 30)).score(recovered: false))
        XCTAssertEqual(night([], minutes: 400).report(recovered: false), .timeOnly)
        XCTAssertNil(night([], minutes: 400).score(recovered: false))
        XCTAssertEqual(night([], minutes: 400, movement: flat(0, 400)).report(recovered: false), .timeOnly)
    }
    func testRecoveredNights() {
        func report(_ measured: Int, of minutes: Int, recovered: Bool = true) -> SleepSummary.Report { night(flat(20, measured), minutes: minutes).report(recovered: recovered) }
        XCTAssertEqual(report(89, of: 100), .insufficient)
        XCTAssertEqual(report(90, of: 100), .partial(scored: true))
        XCTAssertEqual(report(240, of: 480), .partial(scored: true))
        XCTAssertEqual(report(239, of: 480), .partial(scored: false))
        XCTAssertEqual(report(90, of: 600), .partial(scored: false))
        XCTAssertEqual(report(90, of: 601), .insufficient)
        XCTAssertNil(night(flat(20, 239), minutes: 480).score(recovered: true))
        // A session that ended normally is judged the same way once most of it is missing.
        XCTAssertEqual(report(300, of: 480, recovered: false), .complete)
        XCTAssertEqual(report(100, of: 480, recovered: false), .partial(scored: false))
    }
    func testDayAddsSessions() {
        let day = SleepDay([night(flat(60, 10) + flat(20, 290), snoring: flat(0, 10) + flat(10, 290)), night(flat(20, 100)), night([], minutes: 60), night(flat(20, 10))])
        XCTAssertEqual(day.inBed, 460)
        XCTAssertEqual(day.asleep, 389)
        XCTAssertEqual(day.latency, 11)
        XCTAssertEqual(day.snoring, 289)
        XCTAssertEqual(day.unmeasured, 60)
        XCTAssertNil(SleepDay([night([], minutes: 60)]).asleep)
    }
    func testRecoveryEnd() {
        XCTAssertNil(SleepRecovery.end(start: start, minutes: 120, now: start.addingTimeInterval(10 * 3600)))
        XCTAssertEqual(SleepRecovery.end(start: start, minutes: 120, now: start.addingTimeInterval(15 * 3600)), start.addingTimeInterval(7200))
    }

    // MARK: Clips
    func clip(_ decibels: Double, _ confidence: Double = 0.9, offset: Double = 0, at second: Double = 0) -> SnoreClip {
        SnoreClip(file: "", date: start.addingTimeInterval(second), decibels: decibels, confidence: confidence, offset: offset)
    }
    func testClipRanking() {
        let ranked = [clip(-20, 0.7), clip(-30, 0.99), clip(-30, 0.8, offset: -1), clip(-30, 0.8, offset: 2, at: 1), clip(-30, 0.8, offset: 2, at: 5)]
        XCTAssertEqual(SnoreClip.kept(ranked.reversed()), ranked)
        // Outside the clamp, loudness no longer decides.
        XCTAssertEqual(SnoreClip.kept([clip(-70, 0.7), clip(-65, 0.6)]).map(\.confidence), [0.7, 0.6])
    }
    func testKeepsThreeLoudestAndTwoQuietest() {
        let clips = (0..<20).map { clip(-50 + Double(($0 * 7) % 20), at: Double($0)) }
        XCTAssertEqual(SnoreClip.kept(clips).map(\.decibels), [-31, -32, -33, -49, -50])
        // Dropping as the night goes on ends with the same five.
        XCTAssertEqual(clips.reduce(into: []) { $0 = SnoreClip.kept($0 + [$1]) }, SnoreClip.kept(clips))
        XCTAssertEqual(SnoreClip.kept([]), [])
    }

    // MARK: Listening
    func testMinuteOfSound() {
        var m = SoundMeter()
        XCTAssertEqual(m.take(), .init(level: missing, floor: missing, snoring: missing, loudness: missing))
        for s in 0..<60 { m.hear(s == 30 ? -30 : -60, second: s) }
        XCTAssertEqual(m.take(), .init(level: 50, floor: 40, snoring: 0, loudness: missing))
        for s in 60..<120 { m.hear(s % 4 == 0 ? -40 : -55, second: s); if s % 3 == 2, s < 90 { m.classify(s - 2..<s + 1, confidence: s < 72 ? 0.59 : 0.8) } }
        XCTAssertEqual(m.take(), .init(level: 33, floor: 45, snoring: 18, loudness: 60))
        m.classifies = false
        m.hear(-.infinity, second: 120)
        XCTAssertEqual(m.take(), .init(level: 0, floor: 0, snoring: missing, loudness: missing))
    }
    func testPeakSettlesOnTheLoudestSecond() {
        var m = SoundMeter()
        for s in 0..<30 { m.hear(s == 12 ? -20 : -40, second: s) }
        m.classify(10..<13, confidence: 0.7); m.classify(13..<16, confidence: 0.9)
        XCTAssertNil(m.settled(at: 17))
        XCTAssertEqual(m.settled(at: 18), .init(second: 12, decibels: -20, confidence: 0.7))
        XCTAssertNil(m.settled(at: 40))
        m.classify(20..<23, confidence: 0.9) // Would overlap the clip before.
        XCTAssertNil(m.settled(at: 40))
        m.classify(23..<26, confidence: 0.9)
        XCTAssertEqual(m.settled(at: 40)?.second, 23)
    }
    func testLoudMomentsAreReportedUncheckedWithoutTheClassifier() {
        var m = SoundMeter()
        m.classifies = false
        for s in 0..<60 { m.hear(s == 40 ? -45 : -55, second: s) }
        XCTAssertEqual(m.settled(at: 60), .init(second: 40, decibels: -45, confidence: 0))
        _ = m.take()
        for s in 60..<120 { m.hear(-48, second: s) } // 7 dB above the minute before.
        XCTAssertNil(m.settled(at: 120))
    }
    func testRing() {
        var ring = SoundRing(capacity: 10)
        ring.append((0..<4).map(Float.init))
        XCTAssertEqual(ring.slice(-5..<3).samples, [0, 1, 2])
        ring.append((4..<14).map(Float.init))
        let part = ring.slice(0..<20)
        XCTAssertEqual(part.start, 4)
        XCTAssertEqual(part.samples, (4..<14).map(Float.init))
        XCTAssertTrue(ring.slice(0..<3).samples.isEmpty)
    }
    func testRestarts() {
        var p = RestartPolicy(), now = start
        XCTAssertFalse(p.isDue(silentFor: 2, at: now))
        var tries = 0
        for _ in 0..<60 { if p.isDue(silentFor: 10, at: now) { tries += 1 }; now += 1 }
        XCTAssertEqual(tries, 5)
        XCTAssertTrue(p.isCoolingDown)
        now += 300
        XCTAssertTrue(p.isDue(silentFor: 400, at: now))
        p.reset(); p.hold(at: now)
        XCTAssertFalse(p.isDue(silentFor: 400, at: now.addingTimeInterval(299)))
        XCTAssertTrue(p.isDue(silentFor: 400, at: now.addingTimeInterval(300)))
    }

    // MARK: Wake-ups
    func alarm(_ hour: Int, _ minute: Int = 0) -> Occurrence {
        var rule = Rule(); rule.snoozeLimit = 3; rule.checkMinutes = 5
        return Occurrence(rule, at: utc.date(from: DateComponents(year: 2024, month: 1, day: 3, hour: hour, minute: minute))!, calendar: utc)
    }
    func testSnoozedWakeUpIsOneRecord() throws {
        let a = alarm(7)
        var log = WakeHistory.recording(a, .snoozed, at: a.due.addingTimeInterval(60), in: [])
        let b = try XCTUnwrap(a.snoozed(now: a.due.addingTimeInterval(60)))
        log = WakeHistory.recording(b, .completed, at: b.due.addingTimeInterval(120), in: log)
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log[0].scheduled, a.due)
        XCTAssertEqual(log[0].snoozes, 1)
        XCTAssertEqual(log[0].outcome, .completed)
        XCTAssertEqual(log[0].finished, a.due.addingTimeInterval(60 + 300 + 120))
        // The next day starts a new one.
        XCTAssertEqual(WakeHistory.recording(a, .unfinished, at: a.due, in: log).count, 2)
    }
    func testWakeCheckOnlyCountsWhenItRang() throws {
        let a = alarm(7), up = a.due.addingTimeInterval(180)
        let log = WakeHistory.recording(a, .completed, at: up, in: []), check = try XCTUnwrap(a.followup(now: up))
        XCTAssertEqual(WakeHistory.recording(check, .completed, at: check.due.addingTimeInterval(-30), in: log), log)
        let late = check.due.addingTimeInterval(240)
        XCTAssertEqual(WakeHistory.recording(check, .completed, at: late, in: log)[0].finished, late)
    }
    func testWakeDays() throws {
        let a = alarm(7), b = alarm(7, 30), evening = alarm(18)
        func done(_ o: Occurrence, _ minutes: Double?) -> WakeRecord {
            WakeRecord(alarm: o.rule.id, title: "", scheduled: o.due, finished: minutes.map { o.due.addingTimeInterval($0 * 60) }, outcome: minutes == nil ? .unfinished : .completed)
        }
        let week = ReportWeek.interval(containing: a.due, calendar: utc)
        let days = WakeDay.days([done(evening, 1), done(b, 10), done(a, nil)], in: week, calendar: utc)
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].first, a.due)
        XCTAssertEqual(days[0].alarms, 2)
        XCTAssertEqual(days[0].minutes, 40)
        let average = try XCTUnwrap(WakeDay.averages(days, calendar: utc))
        XCTAssertEqual(average.up, 7 * 60 + 40); XCTAssertEqual(average.minutes, 40)
        XCTAssertNil(WakeDay.averages(WakeDay.days([done(a, nil)], in: week, calendar: utc), calendar: utc))
        XCTAssertTrue(WakeDay.days([done(a, 1)], in: ReportWeek.interval(containing: a.due.addingTimeInterval(7 * 86400), calendar: utc), calendar: utc).isEmpty)
    }
    func testWeeksEndWithThisOne() throws {
        let now = alarm(7).due // A Wednesday.
        XCTAssertNil(ReportWeek.shifted(now, by: 1, now: now, calendar: utc))
        let back = try XCTUnwrap(ReportWeek.shifted(now, by: -1, now: now, calendar: utc))
        XCTAssertEqual(ReportWeek.shifted(back.addingTimeInterval(3 * 86400), by: 1, now: now, calendar: utc), now) // Not Saturday, which is still to come.
    }
    func testRecordsSurviveCoding() throws {
        let c = clip(-20), decoded = try JSONDecoder().decode(SnoreClip.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(c, decoded)
    }

    func testWakeMonth() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let july = ISO8601DateFormatter().date(from: "2026-07-01T00:00:00Z")!
        func record(_ day: Int, _ up: Int, took: Int = 5, mission: Bool = false) -> WakeRecord {
            let end = july.addingTimeInterval(Double((day - 1) * 86400 + up * 60))
            return WakeRecord(alarm: UUID(), title: "", scheduled: end.addingTimeInterval(Double(-took * 60)), finished: end, outcome: .completed, mission: mission)
        }
        func kind(_ list: [WakeRecord]) -> WakeMonth.Kind { WakeMonth(list, containing: july, calendar: utc).kind }
        XCTAssertEqual(kind([]), .plain)
        XCTAssertEqual(kind((1...4).map { record($0, 360) }), .early, "six o'clock still counts")
        XCTAssertEqual(kind((1...4).map { record($0, 361) }), .plain)
        XCTAssertEqual(kind((1...4).map { record($0, 360) } + (5...20).map { record($0, 480) }), .early, "early comes first")
        XCTAssertEqual(kind((1...12).map { record($0, 420 + $0) }), .steady)
        XCTAssertEqual(kind((1...12).map { record($0, $0 == 12 ? 480 : 420) }), .varied)
        XCTAssertEqual(kind((1...11).map { record($0, 420, took: 30, mission: true) }), .missions, "eleven days are too few for a rhythm")
        XCTAssertEqual(kind((1...9).map { record($0, 420, took: 20, mission: true) }), .slow)
        XCTAssertEqual(kind((1...9).map { record($0, 420, took: 19) }), .plain)
        let two = WakeMonth([record(3, 400), record(3, 430), record(40, 300)], containing: july, calendar: utc)
        XCTAssertEqual(two.up, [3: 430], "the last wake-up of a day, and only this month"); XCTAssertEqual(two.finished, 2)
        XCTAssertEqual(two.average, 430); XCTAssertEqual(two.minutes, 5)
    }
}

import XCTest
@testable import WakeCore

final class WakeScoreTests: XCTestCase {
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    /// 2024-01-01 is day 0.
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { Date(timeIntervalSince1970: 1704067200 + Double(day * 86400 + hour * 3600 + minute * 60)) }
    func record(_ day: Int, _ hour: Int, _ minute: Int = 0, spent: Int = 0, rings: Int = 1, mission: Bool = false) -> WakeInput {
        WakeInput(scheduled: at(day, hour, minute), ended: at(day, hour, minute + spent), rings: rings, usedMission: mission)
    }
    func score(_ records: [WakeInput], on day: Int, installed: Int = 0) -> WakeScore? {
        WakeScore.score(on: at(day, 20), days: ScoredMorning.mornings(records, calendar: utc), installed: at(installed, 9), calendar: utc)
    }

    func testPartsAtTheirBoundaries() {
        XCTAssertEqual(WakeScore.time(minutes: 0), 1); XCTAssertEqual(WakeScore.time(minutes: -5), 1)
        XCTAssertEqual(WakeScore.time(minutes: 100), exp(-1), accuracy: 1e-9)
        XCTAssertEqual(WakeScore.rings(0), 1); XCTAssertEqual(WakeScore.rings(1), 1)
        XCTAssertEqual(WakeScore.rings(2), exp(-0.06), accuracy: 1e-9)
        XCTAssertEqual(WakeScore.early(hour: 0), 1); XCTAssertEqual(WakeScore.early(hour: 4.99), 1); XCTAssertEqual(WakeScore.early(hour: 5), 1)
        XCTAssertEqual(WakeScore.early(hour: 7), exp(-0.2), accuracy: 1e-9)
    }
    func testRegularityWaitsForAWeek() {
        XCTAssertEqual(WakeScore.regularity(deviation: 0, mornings: 1, daysInstalled: 6), 1)
        XCTAssertEqual(WakeScore.regularity(deviation: 0, mornings: 1, daysInstalled: 7), 0.5)
        XCTAssertEqual(WakeScore.regularity(deviation: 0, mornings: 7, daysInstalled: 7), 1)
        XCTAssertEqual(WakeScore.regularity(deviation: 60, mornings: 7, daysInstalled: 30), exp(-0.4), accuracy: 1e-9)
    }
    func testWeights() {
        XCTAssertEqual(WakeScore.Part.allCases.map(\.weight).reduce(0, +), 100)
        XCTAssertEqual(WakeScore(time: 1, rings: 0, early: 0, regularity: 0).points, 35)
        XCTAssertEqual(WakeScore(time: 0, rings: 1, early: 0, regularity: 0).points, 15)
        XCTAssertEqual(WakeScore(time: 0, rings: 0, early: 1, regularity: 0).points, 25)
        XCTAssertEqual(WakeScore(time: 0, rings: 0, early: 0, regularity: 1).points, 25)
        XCTAssertEqual(WakeScore(time: 1, rings: 0, early: 1, regularity: 1).efficiency, 70)
    }
    func testMorningsRunFromFiveToElevenAndMerge() {
        XCTAssertEqual(ScoredMorning.mornings([record(0, 4, 59), record(1, 5), record(2, 11, 59), record(3, 12)], calendar: utc).map(\.day), [at(1, 0), at(2, 0)])
        let day = ScoredMorning.mornings([record(0, 7, 30, spent: 5, rings: 2, mission: true), record(0, 7, spent: 3), record(0, 13, spent: 50)], calendar: utc)
        XCTAssertEqual(day, [ScoredMorning(day: at(0, 0), first: at(0, 7), last: at(0, 7, 35), rings: 3, usedMission: true)])
        XCTAssertEqual(day[0].minutesSpent, 35)
        let broken = ScoredMorning.mornings([WakeInput(scheduled: at(0, 7), ended: at(0, 6), rings: 0)], calendar: utc)[0]
        XCTAssertEqual(broken.minutesSpent, 0); XCTAssertEqual(broken.rings, 1)
    }
    func testScoreOfADay() throws {
        XCTAssertNil(score([record(0, 7)], on: 1), "yesterday is not today")
        XCTAssertNil(score([record(0, 14)], on: 0))
        let perfect = try XCTUnwrap(score([record(0, 5)], on: 0))
        XCTAssertEqual(perfect.points, 100)
        // 7:00 to 7:10 with three rings.
        let usual = try XCTUnwrap(score([record(0, 7, spent: 10, rings: 3)], on: 0))
        XCTAssertEqual(usual.value, 35 * exp(-0.1) + 15 * exp(-0.12) + 25 * exp(-0.1 * (2 + 1.0 / 6)) + 25, accuracy: 1e-6)
    }
    func testRegularityLooksAtSevenDays() throws {
        // Two mornings an hour apart: each is 30 minutes from the average.
        let uneven = try XCTUnwrap(score([record(8, 7), record(9, 8)], on: 9, installed: 8))
        XCTAssertEqual(uneven.regularity, exp(-0.2), accuracy: 1e-9)
        let old = try XCTUnwrap(score([record(2, 11), record(9, 8)], on: 9, installed: 8))
        XCTAssertEqual(old.regularity, 1, "seven days back is outside the week")
        let edge = try XCTUnwrap(score([record(3, 7), record(9, 8)], on: 9, installed: 0))
        XCTAssertEqual(edge.regularity, 7.0 / 12 * exp(-0.2), accuracy: 1e-9)
        let later = try XCTUnwrap(score([record(3, 7), record(4, 11)], on: 3, installed: 0))
        XCTAssertEqual(later.regularity, 1, "days after the one asked for do not count")
    }
    func testAMissionThatEndsAfterMidnightIsNotEarly() throws {
        let long = try XCTUnwrap(score([record(0, 11, spent: 14 * 60)], on: 0))
        XCTAssertEqual(long.early, exp(-2), accuracy: 1e-9)
    }
    func testSleepPart() {
        XCTAssertEqual(MorningEnergy.duration(hours: 7), 1); XCTAssertEqual(MorningEnergy.duration(hours: 9), 1)
        XCTAssertEqual(MorningEnergy.duration(hours: 5), exp(-0.5), accuracy: 1e-9)
        XCTAssertEqual(MorningEnergy.duration(hours: 11), exp(-0.3), accuracy: 1e-9)
        XCTAssertEqual(MorningEnergy.settling(minutes: 20), 1)
        XCTAssertEqual(MorningEnergy.settling(minutes: 30), exp(-0.3), accuracy: 1e-9)
        XCTAssertEqual(MorningEnergy.sleep(hours: 8, settling: 10), 100)
        XCTAssertEqual(MorningEnergy.sleep(hours: 8, settling: 30), 60 + 40 * exp(-0.3), accuracy: 1e-9)
        XCTAssertEqual(MorningEnergy.sleep(hours: 5, settling: nil), 100 * exp(-0.5), accuracy: 1e-9)
    }
    func testEnergyAndGrades() {
        XCTAssertEqual(MorningEnergy.points(wake: nil, sleep: 100, usedMission: true), 0)
        XCTAssertEqual(MorningEnergy.points(wake: 70, sleep: nil, usedMission: false), 70)
        XCTAssertEqual(MorningEnergy.points(wake: 70, sleep: 50, usedMission: false), 62)
        XCTAssertEqual(MorningEnergy.points(wake: 70, sleep: 50, usedMission: true), 67)
        XCTAssertEqual(MorningEnergy.points(wake: 98, sleep: 100, usedMission: true), 100)
        XCTAssertEqual([0, 1, 49, 50, 79, 80, 100].map { WakeGrade($0) }, [.none, .rough, .rough, .steady, .steady, .bright, .bright])
    }
}

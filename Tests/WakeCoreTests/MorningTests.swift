import XCTest
@testable import WakeCore

final class MorningTests: XCTestCase {
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; c.firstWeekday = 2; return c }
    func day(_ n: Int, _ hour: Int = 8) -> Date { Date(timeIntervalSince1970: 1704067200 + Double(n * 86400 + hour * 3600)) } // 2024-01-01, a Monday

    func testOneFeelingADay() {
        var log = FeelingLog()
        log.set(.foggy, on: day(0, 1), calendar: utc); log.set(.clear, on: day(0, 23), calendar: utc)
        XCTAssertEqual(log.feeling(on: day(0), calendar: utc), .clear)
        XCTAssertNil(log.feeling(on: day(1), calendar: utc))
        XCTAssertEqual(FeelingLog(data: log.data), log)
        XCTAssertEqual(FeelingLog(data: Data("nonsense".utf8)), FeelingLog())
        var buddhist = Calendar(identifier: .buddhist); buddhist.timeZone = utc.timeZone
        XCTAssertEqual(log.feeling(on: day(0), calendar: buddhist), .clear)
        log.set(nil, on: day(0), calendar: utc)
        XCTAssertEqual(log, FeelingLog())
    }
    func testMonthGrid() {
        var log = FeelingLog(); log.set(.fair, on: day(31), calendar: utc)
        XCTAssertEqual(log.month(of: day(5), calendar: utc).count, 31, "January 2024 starts on a Monday")
        let february = log.month(of: day(40), calendar: utc)
        XCTAssertEqual(february.prefix(3).filter { $0 == nil }.count, 3)
        XCTAssertEqual(february.count, 3 + 29)
        XCTAssertEqual(february[3]?.feeling, .fair)
        var sunday = utc; sunday.firstWeekday = 1
        XCTAssertEqual(log.month(of: day(5), calendar: sunday).prefix { $0 == nil }.count, 1)
    }
    func testTrendNeedsBothWeeks() throws {
        var log = FeelingLog()
        for i in 0..<3 { log.set(.drowsy, on: day(i), calendar: utc) }
        for i in 7..<9 { log.set(.bright, on: day(i), calendar: utc) }
        XCTAssertNil(log.trend(endingOn: day(13), calendar: utc))
        log.set(.fair, on: day(13), calendar: utc)
        XCTAssertEqual(try XCTUnwrap(log.trend(endingOn: day(13), calendar: utc)), 13.0 / 3 - 2, accuracy: 1e-9)
        XCTAssertEqual(log.days(7, endingOn: day(13), calendar: utc).map { $0.feeling?.rawValue }, [5, 5, nil, nil, nil, nil, 3])
    }
    func testDailyPickMovesOnePerDay() {
        let picks = (0..<70).map { DailyPick.index(on: day($0), count: 66, calendar: utc) }
        XCTAssertEqual(Set(picks).count, 66)
        XCTAssertEqual(picks[1], (picks[0] + 1) % 66)
        XCTAssertEqual(DailyPick.index(on: day(0, 0), count: 66, calendar: utc), DailyPick.index(on: day(0, 23), count: 66, calendar: utc))
        XCTAssertTrue((0..<66).contains(DailyPick.index(on: Date(timeIntervalSince1970: 0), count: 66, calendar: utc)))
        XCTAssertEqual(DailyPick.index(on: day(0), count: 0, calendar: utc), 0)
    }
}

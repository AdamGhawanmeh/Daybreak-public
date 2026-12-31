import XCTest
@testable import WakeCore

final class GameTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1704067200 + 7 * 3600) // Monday 2024-01-01 07:00 UTC
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }

    func testTapping() {
        var race = TapRace(level: 1)
        XCTAssertEqual(race.goal, 50); XCTAssertEqual(race.state(at: now), .ready); XCTAssertEqual(race.left(at: now), 10)
        for i in 0..<49 { race.tap(at: now.addingTimeInterval(Double(i) * 0.2)) }
        XCTAssertEqual(race.state(at: now.addingTimeInterval(9.9)), .running); XCTAssertEqual(race.state(at: now.addingTimeInterval(10)), .lost)
        var late = race; late.tap(at: now.addingTimeInterval(10)); XCTAssertEqual(late.count, 49, "too late")
        race.tap(at: now.addingTimeInterval(9.9)); XCTAssertEqual(race.state(at: now.addingTimeInterval(60)), .won)
        race.tap(at: now); XCTAssertEqual(race.count, 50)
        XCTAssertEqual(TapRace(level: 9).goal, 70)
    }
    func testPairs() {
        for level in 0..<4 {
            var board = PairBoard(level: level, pictures: 12)
            XCTAssertEqual(board.cards.count, [6, 8, 12, 16][level]); XCTAssertEqual(board.cards.count % board.columns, 0)
            XCTAssertTrue(Dictionary(grouping: board.cards) { $0 }.allSatisfy { $0.value.count == 2 })
            let first = 0, twin = board.cards.lastIndex(of: board.cards[0])!, other = board.cards.firstIndex { $0 != board.cards[0] }!
            XCTAssertEqual(board.turn(first), .turned); XCTAssertEqual(board.turn(first), .ignored)
            XCTAssertEqual(board.turn(other), .differs); XCTAssertEqual(board.turn(twin), .ignored, "both stay up for a moment")
            board.cover()
            XCTAssertEqual(board.turn(first), .turned); XCTAssertEqual(board.turn(twin), .pair); XCTAssertEqual(board.turn(twin), .ignored)
            var last = PairBoard.Outcome.ignored
            for i in board.cards.indices where !board.found.contains(i) { _ = board.turn(i); last = board.turn(board.cards.lastIndex(of: board.cards[i])!) }
            XCTAssertEqual(last, .solved)
        }
    }
    func testPuzzle() {
        for level in 0..<3 {
            for _ in 0..<100 {
                var puzzle = PicturePuzzle(level: level)
                XCTAssertEqual(puzzle.pieces.sorted(), Array(0..<puzzle.width * puzzle.width))
                XCTAssertFalse(puzzle.pieces.indices.contains(where: puzzle.isHome), "no piece starts in place")
                var moves = 0
                while let wrong = puzzle.pieces.indices.first(where: { !puzzle.isHome($0) }), moves < 99 {
                    XCTAssertFalse(puzzle.tap(wrong)); XCTAssertTrue(puzzle.tap(puzzle.pieces.firstIndex(of: wrong)!)); moves += 1
                    XCTAssertTrue(puzzle.isHome(wrong)); XCTAssertFalse(puzzle.tap(wrong)); XCTAssertNil(puzzle.picked, "a piece in place is fixed")
                }
                XCTAssertTrue(puzzle.isSolved); XCTAssertLessThan(moves, puzzle.pieces.count)
            }
        }
    }
    func testColours() {
        for level in 0..<3 {
            let all = (0..<300).map { _ in ColourTrap(level: level) }
            XCTAssertTrue(all.allSatisfy { $0.word != $0.ink && $0.choices.contains($0.answer) && Set($0.choices).count == (level < 2 ? 4 : 6) })
            XCTAssertEqual(all.contains { $0.asksWord }, level > 0)
        }
    }
    func testNewMissionsAreComplete() throws {
        let listed = Mission.Group.allCases.flatMap(\.missions)
        XCTAssertEqual(Set(listed), Set(Mission.allCases).subtracting([.none])); XCTAssertEqual(listed.count, Set(listed).count)
        var step = Step(.puzzle, count: 2, level: 9); XCTAssertEqual(step.level, 2); XCTAssertEqual(step.rounds, 2)
        step.scene = "lake"; XCTAssertEqual(try JSONDecoder().decode(Step.self, from: JSONEncoder().encode(step)), step)
    }

    // MARK: Streaks
    func record(_ day: Int, _ minutes: Double?, _ outcome: WakeRecord.Outcome = .completed, hour: Double = 0, snoozes: Int = 0, mission: Bool = false) -> WakeRecord {
        let due = now.addingTimeInterval(Double(day) * 86400 + hour * 3600)
        return WakeRecord(alarm: UUID(), title: "", scheduled: due, finished: minutes.map { due.addingTimeInterval($0 * 60) }, outcome: outcome, snoozes: snoozes, mission: mission)
    }
    func streak(_ list: [WakeRecord], day: Double = 30) -> Streak { Streak(list, now: now.addingTimeInterval(day * 86400), calendar: utc) }
    func testStreak() {
        XCTAssertEqual(streak([]).current, 0)
        let list = [record(0, 3), record(1, 10.9), record(4, 9, snoozes: 1), record(5, 2)]
        XCTAssertEqual(streak(list).current, 4, "days without an alarm do not count against it")
        XCTAssertEqual(streak(list + [record(6, 11)]).current, 0); XCTAssertEqual(streak(list + [record(6, 11), record(7, 1)]).best, 4)
        XCTAssertEqual(streak(list + [record(6, nil, .unfinished)]).current, 0); XCTAssertEqual(streak(list + [record(6, 1, .escaped)]).current, 0)
        XCTAssertEqual(streak(list + [record(6, 1), record(6, 20, hour: 0.5)]).current, 0, "every alarm of the morning")
        XCTAssertEqual(streak(list + [record(6, 1), record(6, nil, .unfinished, hour: 12)]).current, 5, "an evening alarm is something else")
    }
    func testStreakWaitsForASnooze() {
        let list = [record(0, 3), record(1, nil, .snoozed, snoozes: 1)]
        XCTAssertEqual(streak(list, day: 1 + 5 / 1440).current, 1); XCTAssertEqual(streak(list, day: 1 + 11 / 1440).current, 0)
    }
    func testBadges() {
        func progress(_ list: [WakeRecord]) -> [Badge: Int] { Badge.progress(list, routines: 12, nights: 4, now: now.addingTimeInterval(86400 * 40), calendar: utc) }
        let none = progress([])
        XCTAssertEqual(Set(none.keys), Set(Badge.allCases)); XCTAssertEqual(none[.first], 0); XCTAssertEqual(none[.routine], 10); XCTAssertEqual(none[.nights], 4)
        let some = progress((0..<8).map { record($0, 0.5, hour: -2, mission: $0 < 3) })
        XCTAssertEqual(some[.days7], 7); XCTAssertEqual(some[.days30], 8); XCTAssertEqual(some[.early], 5); XCTAssertEqual(some[.brain], 3)
        XCTAssertEqual(some[.weekend], 2); XCTAssertEqual(some[.quick], 8); XCTAssertEqual(some[.calm], 8)
        XCTAssertEqual(progress([record(0, 1), record(1, 5, snoozes: 1), record(2, 1)])[.calm], 1)
    }

    // MARK: Backup
    func testBackup() throws {
        let picture = Backup.File(place: .picture, name: "wall-1.jpg", data: Data([1, 2, 3])), sound = Backup.File(place: .sound, name: "own-Bell.wav", data: Data(repeating: 7, count: 900))
        let backup = Backup(made: now, ledger: Data("{}".utf8), settings: Data("[]".utf8), files: [picture, sound]), data = try backup.encoded()
        let read = try Backup.read(data)
        XCTAssertEqual(read.files, backup.files); XCTAssertEqual(read.ledger, backup.ledger); XCTAssertEqual(read.made, now)
        func problem(_ data: Data) -> Backup.Problem? { do { _ = try Backup.read(data); return nil } catch { return error as? Backup.Problem } }
        XCTAssertEqual(problem(Data()), .foreign); XCTAssertEqual(problem(Data("hello".utf8)), .foreign)
        XCTAssertEqual(problem(try PropertyListEncoder().encode(["mark": "other"])), .foreign)
        var broken = data; let hit = data.range(of: Data(repeating: 7, count: 900))!; broken[hit.lowerBound + 5] = 8
        XCTAssertEqual(problem(broken), .damaged)
        var next = backup; next.version = 2; XCTAssertEqual(problem(try next.encoded()), .newer)
        for name in ["../x.jpg", "a/b.jpg", ".jpg", "x.png", ""] {
            var bad = backup; bad.files = [.init(place: .picture, name: name, data: Data())]
            XCTAssertEqual(problem(try bad.encoded()), .damaged, name)
        }
        var bad = backup; bad.files = [.init(place: .sound, name: "Pulse.wav", data: Data())]; XCTAssertEqual(problem(try bad.encoded()), .damaged)
    }
    func testRestoredAlarms() throws {
        var rule = Rule(); rule.weekdays = [2, 3]
        let a = try XCTUnwrap(Occurrence.restored(rule, at: now, calendar: utc)); XCTAssertEqual(a.due, now.addingTimeInterval(86400)); XCTAssertNotNil(a.weekly)
        rule.weekdays = []; rule.day = CalendarDay(year: 2023, month: 5, day: 1)
        let past = try XCTUnwrap(Occurrence.restored(rule, at: now, calendar: utc)); XCTAssertFalse(past.rule.enabled); XCTAssertNil(past.rule.day)
        rule.quick = true; XCTAssertNil(Occurrence.restored(rule, at: now, calendar: utc))
    }
}

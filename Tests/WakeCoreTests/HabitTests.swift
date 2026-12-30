import XCTest
@testable import WakeCore

final class HabitTests: XCTestCase {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private let monday = ISO8601DateFormatter().date(from: "2026-07-13T00:00:00Z")!
    private func at(_ day: Int, _ hour: Double = 12) -> Date { monday.addingTimeInterval(Double(day) * 86400 + hour * 3600) }

    func testRules() throws {
        var habit = Habit(title: "Water", emoji: "💧", goal: "One glass", times: [600, 540, 600], weekdays: [2, 4], created: monday)
        habit.steps = [Step(.math)]
        let rules = habit.rules
        XCTAssertEqual(rules.map { [$0.hour, $0.minute] }, [[9, 0], [10, 0]])
        XCTAssertTrue(rules.allSatisfy { $0.habit == habit.id && $0.goal == "One glass" && $0.weekdays == [2, 4] && $0.missions == [.math] })
        XCTAssertNotEqual(rules[0].id, rules[1].id)
        let copy = try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(rules[0]))
        XCTAssertEqual(copy, rules[0])
    }
    func testDays() {
        let habit = Habit(title: "Stretch", emoji: "🤸", goal: "", times: [480, 1200], weekdays: [2, 3, 4], created: at(0, 10))
        func state(_ day: Int, _ entries: [HabitEntry] = [], now: Date? = nil) -> HabitDay { .state(of: habit, on: at(day), entries: entries, now: now ?? at(2), calendar: utc) }
        func entry(_ day: Int, _ hour: Double, _ state: HabitEntry.State = .done) -> HabitEntry { HabitEntry(habit: habit.id, scheduled: at(day, hour), state: state) }
        XCTAssertEqual(state(1), .missed)
        XCTAssertEqual(state(1, [entry(1, 8)]), .missed, "one of two times is not enough")
        XCTAssertEqual(state(1, [entry(1, 8), entry(1, 20)]), .done)
        XCTAssertEqual(state(2), .pending); XCTAssertEqual(state(2, [entry(2, 8, .gaveUp)]), .missed)
        XCTAssertEqual(state(2, [entry(2, 8, .started)]), .pending)
        XCTAssertEqual(state(3), .off); XCTAssertEqual(state(7), .pending)
        XCTAssertEqual(state(-7), .off, "before it existed")
        XCTAssertEqual(state(0, now: at(0, 11)), .pending, "the evening is still to come")
        var ended = habit; ended.ended = at(2)
        XCTAssertEqual(HabitDay.state(of: ended, on: at(2), entries: [], now: at(5), calendar: utc), .off)
        XCTAssertEqual(HabitDay.state(of: ended, on: at(1), entries: [], now: at(5), calendar: utc), .missed)
        let totals = HabitDay.totals(habit, entries: [entry(0, 20), entry(1, 8), entry(1, 20, .gaveUp)], now: at(2), calendar: utc)
        XCTAssertEqual(totals.done, 2); XCTAssertEqual(totals.days, 3)
    }
}

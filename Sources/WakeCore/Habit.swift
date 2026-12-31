import Foundation

/// Something to do at the same times on some days. Every time is an alarm of its own that carries the habit's id.
public struct Habit: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var emoji: String
    /// What counts as done, such as "One glass of water".
    public var goal: String
    public var weekdays: Set<Int>
    /// Minutes after midnight.
    public var times: [Int]
    public var steps: [Step] = []
    public var created: Date
    /// Deleted habits stay in the history.
    public var ended: Date?
    /// Vacations in which the habit rested.
    public var pauses: [Pause]?
    public static let maxGoal = 25, maxTimes = 6
    /// Missions that work anywhere and need no preparation.
    public static let missions: [Mission] = [.hunt, .math, .memory, .typing, .tapping, .pairs, .colours]
    public init(title: String, emoji: String, goal: String, times: [Int], weekdays: Set<Int> = Set(1...7), created: Date = Date()) {
        self.title = title; self.emoji = emoji; self.goal = goal; self.times = times; self.weekdays = weekdays; self.created = created
    }
    /// One rule for each time.
    public var rules: [Rule] {
        Set(times).sorted().map { minutes in
            var rule = Rule()
            rule.title = title; rule.emoji = emoji; rule.goal = goal; rule.habit = id
            rule.hour = minutes / 60; rule.minute = minutes % 60; rule.weekdays = weekdays
            rule.steps = steps; rule.retryCount = 1
            return rule
        }
    }
}

public struct HabitEntry: Codable, Equatable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable { case started, done, gaveUp }
    public var id = UUID()
    public var habit: UUID
    /// When the alarm was set for.
    public var scheduled: Date
    public var state: State
    public init(habit: UUID, scheduled: Date, state: State) { self.habit = habit; self.scheduled = scheduled; self.state = state }
}

public enum HabitDay: Equatable, Sendable {
    /// Not planned, still to come, finished, or left undone.
    case off, pending, done, missed

    public static func state(of habit: Habit, on day: Date, entries: [HabitEntry], now: Date, calendar: Calendar = .current) -> HabitDay {
        let start = calendar.startOfDay(for: day), today = calendar.startOfDay(for: now)
        let done = entries.filter { $0.habit == habit.id && $0.state == .done && calendar.isDate($0.scheduled, inSameDayAs: start) }.count
        if done > 0, done >= habit.times.count { return .done }
        let rests = (habit.pauses ?? []).contains { $0.contains(start, calendar: calendar) }
        guard !rests, habit.weekdays.contains(calendar.component(.weekday, from: start)), start >= calendar.startOfDay(for: habit.created),
              habit.ended.map({ start < calendar.startOfDay(for: $0) }) ?? true else { return done > 0 ? .done : .off }
        if start > today { return .pending }
        guard start == today else { return .missed }
        // Times that had passed when the habit was made are not held against it.
        let passed = habit.times.compactMap { calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: start) }.filter { $0 >= habit.created || !calendar.isDate(habit.created, inSameDayAs: start) }
        if passed.isEmpty { return .off }
        let given = entries.contains { $0.habit == habit.id && $0.state == .gaveUp && calendar.isDate($0.scheduled, inSameDayAs: start) }
        return given ? .missed : .pending
    }
    /// Successful rings so far, and days since the start, counting the first.
    public static func totals(_ habit: Habit, entries: [HabitEntry], now: Date, calendar: Calendar = .current) -> (done: Int, days: Int) {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: habit.created), to: calendar.startOfDay(for: habit.ended ?? now)).day ?? 0
        return (entries.filter { $0.habit == habit.id && $0.state == .done }.count, max(0, days) + 1)
    }
}

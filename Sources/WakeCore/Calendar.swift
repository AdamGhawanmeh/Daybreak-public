import Foundation

/// A day on the calendar, the same in every time zone.
public struct CalendarDay: Codable, Hashable, Comparable, Sendable {
    public var year: Int, month: Int, day: Int
    public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 2001, month: c.month ?? 1, day: c.day ?? 1)
    }
    public static func < (a: CalendarDay, b: CalendarDay) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
    /// Midnight, or the first moment of a day whose midnight a clock change left out.
    public func start(calendar: Calendar = .current) -> Date? { calendar.date(from: DateComponents(year: year, month: month, day: day)).map(calendar.startOfDay(for:)) }
}

/// Days, first and last included, on which repeating alarms stay quiet.
public struct Pause: Codable, Hashable, Sendable {
    public var first: CalendarDay, last: CalendarDay
    public init(first: CalendarDay, last: CalendarDay) { self.first = min(first, last); self.last = max(first, last) }
    public func contains(_ day: CalendarDay) -> Bool { first <= day && day <= last }
    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool { contains(CalendarDay(date, calendar: calendar)) }
    public func isOver(at now: Date, calendar: Calendar = .current) -> Bool { last < CalendarDay(now, calendar: calendar) }
    /// The first moment after it.
    func end(calendar: Calendar) -> Date? { last.start(calendar: calendar).flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } }
    /// What remains when it is ended early. Nil when it had not begun.
    public func cut(at now: Date, calendar: Calendar = .current) -> Pause? {
        guard let before = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else { return nil }
        let day = CalendarDay(before, calendar: calendar)
        return day < first ? nil : Pause(first: first, last: min(day, last))
    }
}

public struct Vacation: Codable, Equatable, Sendable {
    public var days: Pause
    /// Habits rest as well.
    public var habits: Bool
    public init(days: Pause, habits: Bool) { self.days = days; self.habits = habits }
    /// Only alarms that repeat rest. An alarm for a single day was set on purpose.
    public func pause(for rule: Rule) -> Pause? { !rule.weekdays.isEmpty && (rule.habit == nil || habits) ? days : nil }
}

extension Occurrence {
    /// The same alarm with other days off. One that is being answered is left alone and comes round at its next day.
    public func resting(_ pause: Pause?, at now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.pause != pause, !phase(at: now).isLocked, early == nil else { return nil }
        var changed = rule; changed.pause = pause
        guard isRegular else { // A snooze or a check keeps its time. Only the days after it move.
            var same = self; same.rule = changed
            same.upcoming = Self.days(changed, after: max(due, skipped ?? due), count: Self.runway, calendar: calendar)
            return same
        }
        let kept = skipped.flatMap { $0 > now ? $0 : nil }
        guard let date = changed.next(after: kept ?? now, calendar: calendar) else { return nil }
        var next = Occurrence(changed, at: date, calendar: calendar)
        next.id = id; next.weekly = weekly ?? next.weekly; next.skipped = kept
        return next
    }
}

// MARK: Smart wake-up

/// Finds a light moment shortly before the alarm. People move in light sleep and hardly ever in deep sleep.
/// The alarm itself is never touched, so a wrong guess cannot make anyone late.
public enum EarlyWake {
    public static let choices = [10, 20, 30], standard = 30
    /// Closer to the alarm than this a gentle start is not worth it.
    static let shortest: TimeInterval = 120
    /// Seconds of movement within the last two minutes that count as light sleep.
    static let stirring = 3
    /// `movement` holds the seconds of movement of each minute, the running one last. Unmeasured minutes are negative.
    public static func begins(_ a: Occurrence, movement: [Int], at now: Date) -> Bool {
        guard let minutes = a.rule.earlyMinutes, minutes > 0, a.rule.enabled, a.early == nil, a.isRegular, a.engaged == nil else { return false }
        let left = a.due.timeIntervalSince(now)
        guard left >= shortest, left <= Double(minutes * 60) else { return false }
        let recent = movement.suffix(3).filter { $0 >= 0 }
        return recent.count >= 2 && recent.suffix(2).reduce(0, +) >= stirring
    }
}

// MARK: Morning routine

/// One thing to do after getting up.
public struct RoutineStep: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    /// The name of its drawing.
    public var picture: String
    public var name: String
    public var minutes: Int
    public static let limit = 12, longest = 90
    public init(picture: String, name: String, minutes: Int) { self.picture = picture; self.name = name; self.minutes = minutes }
}
/// A routine being done. Stored after every step, so closing the app does not lose it.
public struct RoutineRun: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var steps: [RoutineStep]
    public var started: Date
    /// When the current step began.
    public var since: Date
    public var step = 0
    public var ended: Date?
    /// Every step was reached and none was left out by giving up.
    public var isDone: Bool { ended != nil && step >= steps.count }
    public var current: RoutineStep? { steps.indices.contains(step) ? steps[step] : nil }
    /// Reminders after the app was left, in seconds.
    public static let reminders: [TimeInterval] = (1...12).map { Double($0) * 300 }
    /// A routine left this long is over.
    static let patience: TimeInterval = 3 * 3600
    public init?(_ rule: Rule, at now: Date) {
        guard let steps = rule.routine, !steps.isEmpty else { return nil }
        title = rule.name; self.steps = steps; started = now; since = now
    }
    public mutating func advance(at now: Date) {
        guard ended == nil else { return }
        step += 1; since = now
        if step >= steps.count { ended = now }
    }
    public mutating func back(at now: Date) { if ended == nil, step > 0 { step -= 1; since = now } }
    public mutating func giveUp(at now: Date) { if ended == nil { ended = now } }
    public func isStale(at now: Date) -> Bool { ended == nil && now.timeIntervalSince(since) > Self.patience }
}

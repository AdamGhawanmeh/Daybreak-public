import Foundation

/// One wake-up of one alarm, from its first ring to the end. Snoozes belong to the same record.
public struct WakeRecord: Codable, Equatable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable { case snoozed, completed, escaped, unfinished }
    public var id = UUID()
    public var alarm: UUID
    public var title: String
    /// When the alarm was set for, before any snooze.
    public var scheduled: Date
    public var finished: Date?
    public var outcome: Outcome
    public var snoozes = 0
    public init(alarm: UUID, title: String, scheduled: Date, finished: Date? = nil, outcome: Outcome, snoozes: Int = 0) {
        self.alarm = alarm; self.title = title; self.scheduled = scheduled
        self.finished = finished; self.outcome = outcome; self.snoozes = snoozes
    }
}

public enum WakeHistory {
    static let limit = 1500
    /// Alarms further apart than this are not the same wake-up.
    static let gap = 3.0 * 3600

    /// Adds what just happened to `a`, newest first.
    public static func recording(_ a: Occurrence, _ outcome: WakeRecord.Outcome, at now: Date, in records: [WakeRecord]) -> [WakeRecord] {
        var list = records
        let ended: Date? = outcome == .completed || outcome == .escaped ? now : nil
        let last = list.firstIndex { $0.alarm == a.rule.id }
        if a.checking {
            // The check that follows a wake-up. If it had to ring, that is when the person really got up.
            guard now >= a.due, let ended, let last, let before = list[last].finished, now.timeIntervalSince(before) < gap else { return list }
            list[last].finished = ended
            return list
        }
        let snoozes = a.snoozes + (outcome == .snoozed ? 1 : 0)
        if let last, a.snoozes > 0, list[last].outcome == .snoozed {
            list[last].outcome = outcome; list[last].finished = ended; list[last].snoozes = snoozes
            return list
        }
        list.insert(WakeRecord(alarm: a.rule.id, title: a.rule.title, scheduled: a.due, finished: ended, outcome: outcome, snoozes: snoozes), at: 0)
        return Array(list.prefix(limit))
    }
}

/// The first wake-up of a day.
public struct WakeDay: Equatable, Sendable, Identifiable {
    public var day: Date
    public var first: Date
    /// When the last alarm of this wake-up was finished. Nil if none was.
    public var up: Date?
    public var alarms: Int
    public var snoozes: Int
    public var id: Date { day }
    /// Minutes from the first ring until getting up.
    public var minutes: Int? { up.map { max(0, Int(($0.timeIntervalSince(first) / 60).rounded())) } }

    public static func days(_ records: [WakeRecord], in week: DateInterval, calendar: Calendar = .current) -> [WakeDay] {
        let inside = records.filter { $0.scheduled >= week.start && $0.scheduled < week.end }
        return Dictionary(grouping: inside) { calendar.startOfDay(for: $0.scheduled) }.map { day, list in
            let sorted = list.sorted { $0.scheduled < $1.scheduled }
            var group: [WakeRecord] = [], edge = sorted[0].scheduled
            // An evening reminder is an alarm too, but not part of getting up.
            for record in sorted {
                guard record.scheduled.timeIntervalSince(edge) <= WakeHistory.gap else { break }
                group.append(record)
                edge = max(edge, record.finished ?? record.scheduled)
            }
            return WakeDay(day: day, first: sorted[0].scheduled, up: group.compactMap(\.finished).max(), alarms: group.count, snoozes: group.map(\.snoozes).reduce(0, +))
        }.sorted { $0.day < $1.day }
    }
    /// Mean clock time of getting up in minutes after midnight, and mean minutes it took.
    public static func averages(_ days: [WakeDay], calendar: Calendar = .current) -> (up: Int, minutes: Int)? {
        let done = days.filter { $0.up != nil }, needed = done.compactMap(\.minutes)
        guard let rhythm = SleepAnalysis.rhythm(done.compactMap(\.up), calendar: calendar), !needed.isEmpty else { return nil }
        return (rhythm.minute, Int((Double(needed.reduce(0, +)) / Double(needed.count)).rounded()))
    }
}

/// Whole calendar weeks, none after the one that contains today.
public enum ReportWeek {
    public static func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: calendar.startOfDay(for: date), duration: 7 * 86400)
    }
    /// Nil when the week would lie in the future.
    public static func shifted(_ date: Date, by weeks: Int, now: Date, calendar: Calendar = .current) -> Date? {
        guard let next = calendar.date(byAdding: .weekOfYear, value: weeks, to: date),
              interval(containing: next, calendar: calendar).start <= now else { return nil }
        return min(next, now)
    }
}

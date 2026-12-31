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
    /// A mission was solved to end it.
    public var mission = false
    public init(alarm: UUID, title: String, scheduled: Date, finished: Date? = nil, outcome: Outcome, snoozes: Int = 0, mission: Bool = false) {
        self.alarm = alarm; self.title = title; self.scheduled = scheduled
        self.finished = finished; self.outcome = outcome; self.snoozes = snoozes; self.mission = mission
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
        let snoozes = a.snoozes + (outcome == .snoozed ? 1 : 0), mission = outcome == .completed && a.mission != .none
        if let last, a.snoozes > 0, list[last].outcome == .snoozed {
            list[last].outcome = outcome; list[last].finished = ended; list[last].snoozes = snoozes; list[last].mission = mission
            return list
        }
        list.insert(WakeRecord(alarm: a.rule.id, title: a.rule.name, scheduled: min(a.due, now), finished: ended, outcome: outcome, snoozes: snoozes, mission: mission), at: 0)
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
        mornings(records.filter { $0.scheduled >= week.start && $0.scheduled < week.end }, calendar: calendar).map { day, group in
            WakeDay(day: day, first: group[0].scheduled, up: group.compactMap(\.finished).max(), alarms: group.count, snoozes: group.map(\.snoozes).reduce(0, +))
        }.sorted { $0.day < $1.day }
    }
    /// The alarms of getting up on each day, earliest first.
    static func mornings(_ records: [WakeRecord], calendar: Calendar) -> [Date: [WakeRecord]] {
        Dictionary(grouping: records) { calendar.startOfDay(for: $0.scheduled) }.mapValues { list in
            let sorted = list.sorted { $0.scheduled < $1.scheduled }
            var group: [WakeRecord] = [], edge = sorted[0].scheduled
            // An evening reminder is an alarm too, but not part of getting up.
            for record in sorted {
                guard record.scheduled.timeIntervalSince(edge) <= WakeHistory.gap else { break }
                group.append(record)
                edge = max(edge, record.finished ?? record.scheduled)
            }
            return group
        }
    }
    /// Mean clock time of getting up in minutes after midnight, and mean minutes it took.
    public static func averages(_ days: [WakeDay], calendar: Calendar = .current) -> (up: Int, minutes: Int)? {
        let done = days.filter { $0.up != nil }, needed = done.compactMap(\.minutes)
        guard let rhythm = SleepAnalysis.rhythm(done.compactMap(\.up), calendar: calendar), !needed.isEmpty else { return nil }
        return (rhythm.minute, Int((Double(needed.reduce(0, +)) / Double(needed.count)).rounded()))
    }
}

/// How the wake-ups of one month went.
public struct WakeMonth: Equatable, Sendable {
    /// In the order they are tried.
    public enum Kind: String, CaseIterable, Sendable { case early, varied, steady, missions, slow, plain }
    /// Clock time of getting up on each day, in minutes after midnight, by day of the month.
    public let up: [Int: Int]
    public let finished: Int
    public let missions: Int
    /// Mean minutes from the first ring until getting up.
    public let minutes: Int?
    public let kind: Kind
    /// Mean clock time, minutes after midnight.
    public var average: Int? { up.isEmpty ? nil : Int((Double(up.values.reduce(0, +)) / Double(up.count)).rounded()) }

    public init(_ records: [WakeRecord], containing date: Date, calendar: Calendar = .current) {
        let month = calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
        let done = records.filter { $0.finished != nil && $0.scheduled >= month.start && $0.scheduled < month.end }.sorted { $0.finished! < $1.finished! }
        var up: [Int: Int] = [:]
        for record in done { // The last one of a day counts.
            let c = calendar.dateComponents([.day, .hour, .minute], from: record.finished!)
            up[calendar.component(.day, from: record.scheduled)] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        self.up = up
        finished = done.count
        missions = done.filter(\.mission).count
        let spent = done.map { max(0, $0.finished!.timeIntervalSince($0.scheduled) / 60) }, mean = spent.isEmpty ? nil : spent.reduce(0, +) / Double(spent.count)
        minutes = mean.map { Int($0.rounded()) }
        let middle = up.isEmpty ? 0 : Double(up.values.reduce(0, +)) / Double(up.count)
        if up.values.filter({ $0 <= 360 }).count >= 4 { kind = .early }
        else if up.count >= 12 { kind = up.values.contains { abs(Double($0) - middle) >= 30 } ? .varied : .steady }
        else if missions >= 10 { kind = .missions }
        else if let mean, mean >= 20 { kind = .slow }
        else { kind = .plain }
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

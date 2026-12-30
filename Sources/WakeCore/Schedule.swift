import Foundation

/// A later scheduled day of a repeating alarm. Registered in advance and adopted, alerts included, when it arrives.
public struct Day: Codable, Sendable {
    public var signals: [Signal]
    public var due: Date { signals[0].date }
}

extension Occurrence {
    /// Days registered beyond the current one, so they do not depend on the app being opened.
    public static let runway = 7
    public static let reserveCount = 8
    static let reserveSpacing: TimeInterval = 300

    static func alerts(_ rule: Rule, at date: Date) -> [Signal] {
        let count = rule.missions.isEmpty ? 0 : rule.retryCount
        return (0...count).map { Signal(date.addingTimeInterval(Double($0 * rule.retrySeconds))) }
    }
    static func reserves(_ rule: Rule, after date: Date, count: Int) -> [Signal] {
        guard !rule.missions.isEmpty, count > 0 else { return [] }
        let spacing = max(reserveSpacing, Double(rule.retrySeconds))
        return (1...count).map { Signal(date.addingTimeInterval(Double($0) * spacing), reserve: true) }
    }
    /// The nearest day carries quick retries. Later days carry only the alarm itself until they move up.
    static func days(_ rule: Rule, after date: Date, count: Int, calendar: Calendar) -> [Day]? {
        guard !rule.weekdays.isEmpty else { return nil }
        var result: [Day] = [], cursor = date
        while result.count < count, let next = rule.next(after: cursor, calendar: calendar) {
            result.append(Day(signals: result.isEmpty ? alerts(rule, at: next) : [Signal(next)]))
            cursor = next
        }
        return result
    }

    /// The scheduled day at `date`, reusing alerts already registered for it.
    private func adopting(_ date: Date, calendar: Calendar) -> Occurrence {
        var next = Occurrence(rule, at: date, calendar: calendar)
        guard let days = upcoming, let i = days.firstIndex(where: { abs($0.due.timeIntervalSince(date)) < 1 }) else { return next }
        next.signals = Self.reuse(days[i].signals, in: next.signals)
        next.upcoming = next.upcoming?.map { day in
            guard let known = days.first(where: { abs($0.due.timeIntervalSince(day.due)) < 1 }) else { return day }
            return Day(signals: Self.reuse(known.signals, in: day.signals))
        }
        return next
    }
    private static func reuse(_ known: [Signal], in planned: [Signal]) -> [Signal] {
        planned.map { signal in known.first { abs($0.date.timeIntervalSince(signal.date)) < 1 } ?? signal }
    }

    /// What follows once this occurrence is completed or escaped.
    public func successor(after now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard !rule.weekdays.isEmpty, let date = rule.next(after: now, calendar: calendar) else { return nil }
        return adopting(date, calendar: calendar)
    }

    /// An unfinished day ends when the next scheduled day arrives, or 24 hours after it was due, whichever is first.
    /// Returns the occurrence that replaces it: today's, still to be answered, or the next one in the future.
    public func rolled(at now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.enabled, !rule.weekdays.isEmpty, now >= due else { return nil }
        // Every weekday recurs within 8 days, so a longer absence does not need a longer search.
        var cursor = max(due, now.addingTimeInterval(-8 * 86400)), latest: Date?
        while let next = rule.next(after: cursor, calendar: calendar), next <= now { latest = next; cursor = next }
        let start = latest ?? due
        if let end = calendar.date(byAdding: .day, value: 1, to: start), now >= end { return successor(after: now, calendar: calendar) }
        return latest.map { adopting($0, calendar: calendar) }
    }

    /// Fills in advance alerts that are missing: a day used up, or an alarm saved by an older version.
    public func stocked(at now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.enabled else { return nil }
        var next = self, changed = false
        if now < due, !rule.missions.isEmpty, !signals.contains(where: { $0.reserve == true }) {
            next.signals += Self.reserves(rule, after: signals.map(\.date).max()!, count: Self.reserveCount)
            changed = true
        }
        if !rule.weekdays.isEmpty, (upcoming ?? []).filter({ $0.due > now }).count < Self.runway {
            next.upcoming = adopting(due, calendar: calendar).upcoming
            changed = true
        }
        return changed ? next : nil
    }
}

/// Decides which alerts are registered. AlarmKit's capacity is not published and varies with the state of the phone,
/// so alerts are ranked and the least important give way.
public enum Roster {
    /// Our own ceiling. iOS can still refuse earlier.
    public static let ceiling = 48

    public enum Tier: Int, Sendable, Comparable {
        case answering, alarm, answeringReserve, nextDay, retry, nextDayRetry, laterDay, reserve
        public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }
    public struct Alert: Sendable {
        public var signal: Signal
        public var alarm: Occurrence
        public var tier: Tier
        /// The first alert of its day, as opposed to a backup.
        public var isPrimary: Bool
    }

    /// Every alert that may exist in the system. Anything else is a stray.
    public static func owned(_ alarms: [Occurrence]) -> Set<UUID> {
        Set(alarms.filter(\.rule.enabled).flatMap { a in (a.signals + (a.upcoming ?? []).flatMap(\.signals)).map(\.id) })
    }
    /// Future alerts, most important first.
    public static func ranked(_ alarms: [Occurrence], at now: Date) -> [Alert] {
        var result: [Alert] = []
        for a in alarms where a.rule.enabled {
            let answering = a.phase(at: now).isLocked
            for (i, signal) in a.signals.enumerated() {
                let tier: Tier = signal.reserve == true ? (answering ? .answeringReserve : .reserve) : answering ? .answering : i == 0 ? .alarm : .retry
                result.append(Alert(signal: signal, alarm: a, tier: tier, isPrimary: i == 0))
            }
            for (n, day) in (a.upcoming ?? []).enumerated() {
                for (i, signal) in day.signals.enumerated() {
                    result.append(Alert(signal: signal, alarm: a, tier: i > 0 ? .nextDayRetry : n == 0 ? .nextDay : .laterDay, isPrimary: i == 0))
                }
            }
        }
        return result.filter { $0.signal.date > now }.sorted { ($0.tier, $0.signal.date) < ($1.tier, $1.signal.date) }
    }
}

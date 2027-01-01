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
        (0...rule.retryCount).map { Signal(date.addingTimeInterval(Double($0 * rule.retrySeconds))) }
    }
    static func reserves(_ rule: Rule, after date: Date, count: Int) -> [Signal] {
        guard count > 0 else { return [] }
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
        next.weekly = weekly ?? next.weekly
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
        let past = settled(at: now)
        guard !rule.weekdays.isEmpty, let date = rule.next(after: past, calendar: calendar) else { return nil }
        var next = adopting(date, calendar: calendar)
        if past > now { next.skipped = past }
        return next
    }
    /// Got up before the alarm rang.
    public func isEarly(_ now: Date) -> Bool { early.map { $0 <= now } == true && now < due }
    /// Nothing up to here rings any more. Later than now when today's alarm was finished before its time.
    private func settled(at now: Date) -> Date { [now, isEarly(now) ? due : now, skipped ?? now].max()! }
    /// Today's alarm was finished before its time, so neither the weekly alert nor a single one may sound then.
    mutating func leaveOut(_ date: Date, calendar: Calendar) {
        skipped = date
        upcoming = Self.days(rule, after: max(date, due), count: Self.runway, calendar: calendar)
    }

    /// What remains when it is over: the next day, a one-time alarm switched off, or nothing for a quick alarm.
    public func concluded(at now: Date, calendar: Calendar = .current) -> Occurrence? {
        if let next = successor(after: now, calendar: calendar) { return next }
        guard !rule.quick, rule.weekdays.isEmpty else { return nil }
        var off = rule; off.enabled = false; off.day = nil // Its day is over. Switched on again, it rings the next time it can.
        guard let date = off.next(after: settled(at: now), calendar: calendar) else { return nil }
        return Occurrence(off, at: date, calendar: calendar)
    }
    /// Nobody reacted and the last alert is over. Asking for the mission hours later would help nobody.
    public func isMissed(at now: Date) -> Bool {
        guard rule.enabled, now >= due else { return false }
        if mission == .none { return now > due.addingTimeInterval(1800) }
        guard engaged == nil, (departures ?? 0) == 0 else { return false }
        return now > max(due.addingTimeInterval(1800), signals.map(\.date).max()!.addingTimeInterval(60))
    }

    /// The weekly alert stands in for the first alert of every day. It cannot leave out a single day, so a skipped day or a pause falls back to dates.
    public func repeatsWeekly(at now: Date) -> Bool { weekly != nil && !rule.weekdays.isEmpty && (skipped ?? .distantPast) <= now && rule.pause?.isOver(at: now) != false }
    /// Whether `due` is a scheduled time, not a snooze or a Wake Up Check.
    var isRegular: Bool { !checking && snoozes == 0 }
    /// The alert that must exist for this alarm to ring.
    public func mainAlert(at now: Date) -> UUID { if let hush { return hush.id }; return repeatsWeekly(at: now) && isRegular ? weekly! : signals[0].id }
    /// Every alert of the day being answered, for recognising one that is sounding.
    public var alertIDs: Set<UUID> { Set(signals.map(\.id)).union([weekly, hush?.id].compactMap { $0 }) }
    /// Withdrawn for today because a silent alert stands in for it. Comes back for the following weeks.
    func restsWeekly(at now: Date) -> Bool { hush != nil && now < due.addingTimeInterval(5) }

    /// Clock times stay clock times. After a move to another time zone the dates are worked out again.
    public func rezoned(at now: Date, calendar: Calendar = .current) -> Occurrence? {
        let identifier = calendar.timeZone.identifier
        guard zone != nil, zone != identifier else { return nil }
        var same = self
        same.zone = identifier
        guard isRegular, !rule.quick, engaged == nil, (departures ?? 0) == 0, let next = rule.next(after: now, calendar: calendar), next != due else { return same }
        // The weekly alert may have brought the app here just now.
        let date = rule.next(after: now.addingTimeInterval(-1800), calendar: calendar) ?? next
        var moved = Occurrence(rule, at: date, calendar: calendar)
        moved.id = id
        moved.weekly = weekly ?? moved.weekly
        return moved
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
        if now < due, !signals.contains(where: { $0.reserve == true }) {
            // Before 0.12 an alarm without a mission had a single alert.
            if signals.count == 1 { next.signals += Self.alerts(rule, at: due).dropFirst() }
            next.signals += Self.reserves(rule, after: next.signals.map(\.date).max()!, count: Self.reserveCount)
            changed = true
        }
        if !rule.weekdays.isEmpty, (upcoming ?? []).filter({ $0.due > now }).count < Self.runway {
            next.upcoming = adopting(max(due, skipped ?? due), calendar: calendar).upcoming
            changed = true
        }
        if !rule.weekdays.isEmpty, weekly == nil { next.weekly = UUID(); changed = true }
        if zone == nil { next.zone = calendar.timeZone.identifier; changed = true }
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
        /// Registered once for all scheduled weekdays.
        public var isWeekly = false
        /// The app plays the sound. iOS only shows the alert.
        public var isSilent = false
        public init(signal: Signal, alarm: Occurrence, tier: Tier, isPrimary: Bool, isWeekly: Bool = false, isSilent: Bool = false) {
            self.signal = signal; self.alarm = alarm; self.tier = tier; self.isPrimary = isPrimary; self.isWeekly = isWeekly; self.isSilent = isSilent
        }
    }

    /// Every alert that may exist in the system. Anything else is a stray.
    public static func owned(_ alarms: [Occurrence], at now: Date) -> Set<UUID> {
        Set(alarms.filter(\.rule.enabled).flatMap { a in
            (a.signals.dropFirst(a.hush == nil ? 0 : 1) + [a.hush].compactMap { $0 } + (a.upcoming ?? []).flatMap(\.signals)).map(\.id)
                + (a.repeatsWeekly(at: now) && !a.restsWeekly(at: now) ? [a.weekly!] : [])
        })
    }
    /// Future alerts, most important first.
    public static func ranked(_ alarms: [Occurrence], at now: Date, calendar: Calendar = .current) -> [Alert] {
        var result: [Alert] = []
        for a in alarms where a.rule.enabled {
            let answering = a.phase(at: now).isLocked, weekly = a.repeatsWeekly(at: now)
            if let hush = a.hush { result.append(Alert(signal: hush, alarm: a, tier: .alarm, isPrimary: true, isSilent: true)) }
            if weekly, !a.restsWeekly(at: now), let date = a.rule.next(after: now, calendar: calendar) {
                result.append(Alert(signal: Signal(date, id: a.weekly!), alarm: a, tier: answering || !a.isRegular ? .nextDay : .alarm, isPrimary: true, isWeekly: true))
            }
            for (i, signal) in a.signals.enumerated() where i > 0 || (a.hush == nil && (!weekly || !a.isRegular)) {
                let tier: Tier = signal.reserve == true ? (answering ? .answeringReserve : .reserve) : answering ? .answering : i == 0 ? .alarm : .retry
                result.append(Alert(signal: signal, alarm: a, tier: tier, isPrimary: i == 0))
            }
            for (n, day) in (a.upcoming ?? []).enumerated() {
                for (i, signal) in day.signals.enumerated() where i > 0 || !weekly {
                    result.append(Alert(signal: signal, alarm: a, tier: i > 0 ? .nextDayRetry : n == 0 ? .nextDay : .laterDay, isPrimary: i == 0))
                }
            }
        }
        return result.filter { $0.signal.date > now }.sorted { ($0.tier, $0.signal.date) < ($1.tier, $1.signal.date) }
    }
}

/// Evenings after which nothing rings for a day.
public enum Evenings {
    public static func without(_ alarms: [Occurrence], minutes: Int, from now: Date, count: Int, calendar: Calendar = .current) -> [(index: Int, date: Date)] {
        let active = alarms.filter(\.rule.enabled), today = calendar.startOfDay(for: now)
        return (0..<count).compactMap { n in
            guard let day = calendar.date(byAdding: .day, value: n, to: today),
                  let evening = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), evening > now else { return nil }
            let end = evening.addingTimeInterval(86400)
            let covered = active.contains { a in
                if a.due > evening && a.due <= end { return true }
                // `due` is only the nearest ring. Later days follow from the rule, and never before the nearest one.
                guard !a.rule.weekdays.isEmpty, a.due <= end, let next = a.rule.next(after: evening, calendar: calendar) else { return false }
                return next <= end
            }
            return covered ? nil : (n, evening)
        }
    }
}

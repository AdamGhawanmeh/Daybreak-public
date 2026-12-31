import Foundation

/// Mornings in a row on which every alarm was finished in time. Days without an alarm are passed over.
public struct Streak: Equatable, Sendable {
    /// Whole minutes from the first ring, as the report shows them: 10 min 20 s are ten minutes.
    public static let limit = 10
    public private(set) var current = 0
    public private(set) var best = 0
    /// Whether each day with an alarm was in time, by start of day. A morning still under way is missing.
    public private(set) var days: [Date: Bool] = [:]

    public init(_ records: [WakeRecord], now: Date, calendar: Calendar = .current) {
        for (day, list) in WakeDay.mornings(records, calendar: calendar) {
            // Snoozing at this moment. It counts once the time is up.
            let open = list.contains { $0.outcome == .snoozed && Self.minutes(from: $0.scheduled, to: now) <= Self.limit }
            if !open { days[day] = list.allSatisfy(Self.inTime) }
        }
        for (_, good) in days.sorted(by: { $0.key < $1.key }) {
            current = good ? current + 1 : 0
            best = max(best, current)
        }
    }
    static func inTime(_ r: WakeRecord) -> Bool {
        r.outcome == .completed && r.finished.map { minutes(from: r.scheduled, to: $0) <= limit } == true
    }
    private static func minutes(from start: Date, to end: Date) -> Int { Int((end.timeIntervalSince(start) / 60).rounded(.down)) }
}

/// Things reached at least once. All of them follow from the history, so earlier mornings count.
public enum Badge: String, CaseIterable, Sendable {
    case first, days3, days7, days30, days100, early, calm, quick, weekend, brain, routine, nights
    public var goal: Int {
        switch self {
        case .first: return 1
        case .days3: return 3
        case .days7: return 7
        case .days30: return 30
        case .days100: return 100
        case .early, .weekend: return 5
        case .calm, .quick, .routine, .nights: return 10
        case .brain: return 50
        }
    }
    /// How far each one is, never above its goal.
    public static func progress(_ records: [WakeRecord], routines: Int, nights: Int, now: Date, calendar: Calendar = .current) -> [Badge: Int] {
        let done = records.filter { $0.outcome == .completed && $0.finished != nil }, best = Streak(records, now: now, calendar: calendar)
        let mornings = WakeDay.mornings(records, calendar: calendar).sorted { $0.key < $1.key }
        var calm = 0, calmest = 0
        for (_, list) in mornings {
            calm = list.allSatisfy { $0.outcome == .completed && $0.snoozes == 0 } ? calm + 1 : 0
            calmest = max(calmest, calm)
        }
        let early = mornings.filter { $0.value.compactMap(\.finished).max().map { calendar.component(.hour, from: $0) < 6 } == true && $0.value.allSatisfy { $0.outcome == .completed } }.count
        let values: [Badge: Int] = [.first: done.count, .days3: best.best, .days7: best.best, .days30: best.best, .days100: best.best, .early: early, .calm: calmest,
            .quick: done.filter { $0.finished!.timeIntervalSince($0.scheduled) <= 60 }.count, .weekend: best.days.filter { $0.value && calendar.isDateInWeekend($0.key) }.count,
            .brain: done.filter(\.mission).count, .routine: routines, .nights: nights]
        return values.reduce(into: [:]) { $0[$1.key] = min($1.key.goal, $1.value) }
    }
}

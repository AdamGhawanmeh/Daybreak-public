import Foundation

/// One finished alarm as plain values, so the score does not depend on how history is stored.
public struct WakeInput: Equatable, Sendable {
    /// When it rang first.
    public var scheduled: Date
    /// When it was finally over, after snoozes, missions and checks.
    public var ended: Date
    public var rings: Int
    public var usedMission: Bool
    public init(scheduled: Date, ended: Date, rings: Int = 1, usedMission: Bool = false) {
        self.scheduled = scheduled; self.ended = ended; self.rings = rings; self.usedMission = usedMission
    }
}

/// All morning alarms of one day, taken together.
public struct ScoredMorning: Equatable, Sendable {
    /// Start of the day.
    public var day: Date
    public var first: Date, last: Date
    public var rings: Int
    public var usedMission: Bool
    public init(day: Date, first: Date, last: Date, rings: Int, usedMission: Bool) {
        self.day = day; self.first = first; self.last = last; self.rings = rings; self.usedMission = usedMission
    }
    public var minutesSpent: Double { max(0, last.timeIntervalSince(first) / 60) }

    public static let morning = 5...11
    /// Alarms at other hours are naps, reminders or night shifts and say nothing about getting up. Oldest day first.
    public static func mornings(_ records: [WakeInput], calendar: Calendar = .current) -> [ScoredMorning] {
        let days = Dictionary(grouping: records.filter { morning.contains(calendar.component(.hour, from: $0.scheduled)) }) { calendar.startOfDay(for: $0.scheduled) }
        return days.map { day, list in
            ScoredMorning(day: day, first: list.map(\.scheduled).min()!, last: list.map { max($0.ended, $0.scheduled) }.max()!,
                    rings: list.map { max(1, $0.rings) }.reduce(0, +), usedMission: list.contains(where: \.usedMission))
        }.sorted { $0.day < $1.day }
    }
    /// Hours since the start of the first alarm's day, by the clock on the wall.
    func hour(_ date: Date, _ calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: date)).day ?? 0
        return Double(days * 24 + (c.hour ?? 0)) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }
}

public struct WakeScore: Equatable, Sendable {
    public enum Part: CaseIterable, Sendable {
        case time, rings, early, regularity
        public var weight: Double {
            switch self {
            case .time: return 35
            case .rings: return 15
            case .early, .regularity: return 25
            }
        }
    }
    /// Each 0...1.
    public var time, rings, early, regularity: Double
    public init(time: Double, rings: Double, early: Double, regularity: Double) {
        self.time = time; self.rings = rings; self.early = early; self.regularity = regularity
    }
    public subscript(part: Part) -> Double {
        switch part {
        case .time: return time
        case .rings: return rings
        case .early: return early
        case .regularity: return regularity
        }
    }
    private func mean(_ parts: [Part]) -> Double { parts.map { self[$0] * $0.weight }.reduce(0, +) / parts.map(\.weight).reduce(0, +) * 100 }
    /// 0...100.
    public var value: Double { mean(Part.allCases) }
    public var points: Int { Int(value.rounded()) }
    /// How directly this morning went, whatever the hour.
    public var efficiency: Int { Int(mean([.time, .rings]).rounded()) }

    public static func time(minutes: Double) -> Double { exp(-0.01 * max(0, minutes)) }
    public static func rings(_ count: Int) -> Double { exp(-0.06 * Double(max(1, count) - 1)) }
    /// Hours after midnight, with minutes as a fraction so that a minute never costs a whole step.
    public static func early(hour: Double) -> Double { hour < 5 ? 1 : exp(-0.1 * (hour - 5)) }
    /// `deviation` is in minutes. Missing mornings only count once the app has been there for a week.
    public static func regularity(deviation: Double, mornings: Int, daysInstalled: Int) -> Double {
        let presence = daysInstalled < 7 ? 1 : min(1, Double(mornings + 5) / 12)
        return presence * exp(-0.4 * max(0, deviation) / 60)
    }
    /// Mean distance from the average clock time in minutes, for the first alarm and the end of the last one together.
    static func deviation(_ days: [ScoredMorning], _ calendar: Calendar) -> Double {
        guard !days.isEmpty else { return 0 }
        func spread(_ hours: [Double]) -> Double {
            let mean = hours.reduce(0, +) / Double(hours.count)
            return hours.map { abs($0 - mean) }.reduce(0, +) / Double(hours.count) * 60
        }
        return (spread(days.map { $0.hour($0.first, calendar) }) + spread(days.map { $0.hour($0.last, calendar) })) / 2
    }
    /// The score of the morning of `date`, or nil without a morning alarm. Regularity looks at the seven days that end with it.
    public static func score(on date: Date, days: [ScoredMorning], installed: Date, calendar: Calendar = .current) -> WakeScore? {
        let today = calendar.startOfDay(for: date)
        guard let day = days.first(where: { $0.day == today }), let from = calendar.date(byAdding: .day, value: -6, to: today) else { return nil }
        let week = days.filter { $0.day >= from && $0.day <= today }
        let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: installed), to: today).day ?? 0
        return WakeScore(time: time(minutes: day.minutesSpent), rings: rings(day.rings), early: early(hour: day.hour(day.last, calendar)),
                         regularity: regularity(deviation: deviation(week, calendar), mornings: week.count, daysInstalled: age))
    }
}

/// How a morning feels on paper: mostly how one got up, partly how one slept.
public enum MorningEnergy {
    public static func duration(hours: Double) -> Double {
        hours < 7 ? exp(0.25 * (hours - 7)) : hours > 9 ? exp(-0.15 * (hours - 9)) : 1
    }
    public static func settling(minutes: Double) -> Double { minutes <= 20 ? 1 : exp(-0.03 * (minutes - 20)) }
    /// 0...100. Without a settling time only the duration counts.
    public static func sleep(hours: Double, settling minutes: Double?) -> Double {
        guard let minutes else { return duration(hours: hours) * 100 }
        return duration(hours: hours) * 60 + settling(minutes: minutes) * 40
    }
    /// 0 without a morning alarm, and `sleep` is nil without sleep data.
    public static func points(wake: Double?, sleep: Double?, usedMission: Bool) -> Int {
        guard let wake else { return 0 }
        let base = sleep.map { 0.6 * wake + 0.4 * $0 } ?? wake
        return min(100, Int(base.rounded()) + (usedMission ? 5 : 0))
    }
}

public enum WakeGrade: Sendable {
    case none, rough, steady, bright
    public init(_ points: Int) {
        switch points {
        case ..<1: self = .none
        case ..<50: self = .rough
        case ..<80: self = .steady
        default: self = .bright
        }
    }
}

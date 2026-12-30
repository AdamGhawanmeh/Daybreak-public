import Foundation

/// How much and how loudly a night was snored.
public struct Snoring: Equatable, Sendable {
    /// Seconds of snoring that make a minute count.
    public static let seconds = 6
    /// Loudness above the background of the night.
    public enum Grade: Int, CaseIterable, Sendable {
        case low = 1, moderate, loud, veryLoud
        public init(above decibels: Int) { self = decibels < 20 ? .low : decibels < 30 ? .moderate : decibels < 40 ? .loud : .veryLoud }
    }
    public enum Severity: String, CaseIterable, Sendable { case none, slight, mild, marked, heavy }
    public var minutes: Int
    /// Percent of the time asleep.
    public var share: Double
    public var grades: [Grade: Int]
    public var severity: Severity

    /// `above` holds the loudest snore of each snored minute, in dB above the background.
    public init(above: [Int], asleep: Int) {
        minutes = above.count
        share = asleep > 0 ? min(100, Double(minutes) / Double(asleep) * 100) : 0
        grades = above.reduce(into: [:]) { $0[Grade(above: $1), default: 0] += 1 }
        severity = Self.severity(grades: grades, share: share)
    }
    static func severity(grades: [Grade: Int], share: Double) -> Severity {
        let minutes = grades.values.reduce(0, +)
        guard minutes > 0 else { return .none }
        let average = Double(grades.reduce(0) { $0 + $1.key.rawValue * $1.value }) / Double(minutes)
        let intensity = average < 2 ? 2 : average < 3 ? 3 : 4
        let extent = share < 5 ? 1 : share < 15 ? 2 : share < 40 ? 3 : 4
        switch intensity * extent {
        case ...2: return .slight
        case ...7: return .mild
        case ...11: return .marked
        default: return .heavy
        }
    }
}

/// Four parts from 0 to 100 and their weighted total.
public struct SleepScore: Equatable, Sendable {
    public var latency, duration, efficiency, snoring: Int
    public var total: Int { (2 * latency + 4 * duration + 2 * efficiency + 2 * snoring) / 10 }

    /// `latency` is nil when sleep never began. Unknown snoring does not lower the score.
    public init(latency: Int?, asleep: Int, efficiency: Int, snoring: Snoring.Severity?) {
        self.latency = latency.map { Self.curve([(0, 85), (10, 100), (20, 85), (60, 55), (120, 0)], $0) } ?? 0
        duration = Self.curve([(0, 0), (300, 50), (420, 80), (480, 100), (540, 80), (660, 50), (900, 0)], asleep)
        self.efficiency = Self.curve([(0, 0), (65, 50), (90, 80), (100, 100)], efficiency)
        switch snoring ?? .none {
        case .none: self.snoring = 100
        case .slight: self.snoring = 85
        case .mild: self.snoring = 55
        case .marked: self.snoring = 35
        case .heavy: self.snoring = 15
        }
    }
    /// Straight lines between points. Nothing past the last one.
    static func curve(_ points: [(x: Int, y: Int)], _ x: Int) -> Int {
        guard let next = points.firstIndex(where: { x <= $0.x }) else { return 0 }
        guard next > 0 else { return points[0].y }
        let a = points[next - 1], b = points[next]
        return Int((Double(a.y) + Double(b.y - a.y) * Double(x - a.x) / Double(b.x - a.x)).rounded())
    }
}

public enum SleepLength: Sendable {
    case short, recommended, long
    public init(minutes: Int) { self = minutes < 420 ? .short : minutes <= 540 ? .recommended : .long }
}
public enum EfficiencyGrade: Sendable { case low, normal, high }

extension SleepSummary {
    /// How much of a report the data supports.
    public enum Report: Equatable, Sendable {
        case tooShort, timeOnly, complete
        /// Some of the night is missing.
        case partial(scored: Bool)
        case insufficient
        public var isScored: Bool { self == .complete || self == .partial(scored: true) }
    }
    /// `recovered` marks a session that was cut off because the app was closed.
    public func report(recovered: Bool) -> Report {
        guard inBed >= Double(SleepAnalysis.minimum * 60) else { return .tooShort }
        guard asleep != nil else { return .timeOnly }
        guard recovered || coverage < 0.5 else { return .complete }
        guard recorded >= 90, coverage >= 0.15 else { return .insufficient }
        return .partial(scored: coverage >= 0.5)
    }
    public func score(recovered: Bool) -> SleepScore? {
        guard report(recovered: recovered).isScored, let asleep, let efficiency else { return nil }
        return SleepScore(latency: latency, asleep: asleep, efficiency: efficiency, snoring: snoring?.severity)
    }
    public var efficiencyGrade: EfficiencyGrade? {
        guard let efficiency else { return nil }
        // A short night with a normal time to fall asleep and no other waking is still a good one.
        if efficiency >= 90 || (latency.map { $0 < 20 && $0 == minutes(.awake) } ?? false) { return .high }
        return efficiency >= 65 ? .normal : .low
    }
}

/// All sessions that ended on one day.
public struct SleepDay: Equatable, Sendable {
    public var inBed = 0
    public var awake = 0, light = 0, deep = 0
    /// Nil when no session has an estimate.
    public var asleep: Int?
    /// Of the first session of the day.
    public var latency: Int?
    /// Nil when snoring was not measured.
    public var snoring: Int?
    /// Time in bed without an estimate.
    public var unmeasured: Int { max(0, inBed - awake - light - deep) }

    /// Expects the sessions in the order they began.
    public init(_ sessions: [SleepSummary]) {
        for s in sessions where s.report(recovered: false) != .tooShort {
            inBed += Int(s.inBed / 60)
            awake += s.minutes(.awake); light += s.minutes(.light); deep += s.minutes(.deep)
            if let minutes = s.asleep { asleep = (asleep ?? 0) + minutes }
            if let minutes = s.snoring?.minutes { snoring = (snoring ?? 0) + minutes }
        }
        latency = sessions.first { $0.report(recovered: false) != .tooShort }?.latency
    }
}

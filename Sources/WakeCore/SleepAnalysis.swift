import Foundation

/// An estimate from sound and, when the phone lies on the mattress, movement.
/// It separates quiet from disturbed minutes and does not identify sleep stages or snoring.
public struct SleepSummary: Equatable, Sendable {
    public enum Kind: String, Sendable { case settling, quiet, restless, unmeasured }
    public struct Segment: Equatable, Sendable, Identifiable {
        public var kind: Kind
        public var start: Int
        public var minutes: Int
        public var id: Int { start }
    }
    public var inBed: TimeInterval
    /// Minutes before the first sustained quiet stretch. Nil without enough data.
    public var settling: Int?
    public var quiet: Int?
    public var restless: Int?
    /// Minutes with any movement. Nil when movement was not measured, 0 when the phone never felt any.
    public var moved: Int?
    public var segments: [Segment] = []
    /// Share of measured minutes after settling that were quiet.
    public var calm: Double? {
        guard let quiet, let restless, quiet + restless > 0 else { return nil }
        return Double(quiet) / Double(quiet + restless)
    }
}

public enum SleepAnalysis {
    public static let missing = -1
    static let minimum = 30, rise = 12, sustained = 10, stirring = 3

    /// Maps average power in dBFS to 0...100.
    public static func level(decibels: Float) -> Int {
        guard decibels.isFinite else { return 0 }
        return Int((min(0, max(-60, decibels)) + 60) / 60 * 100)
    }

    /// `levels` holds the loudest reading of each minute since `start`, `movement` the seconds of movement in it. Either may be `missing`.
    public static func summarize(start: Date, end: Date, levels: [Int], movement: [Int] = []) -> SleepSummary {
        var result = SleepSummary(inBed: max(0, end.timeIntervalSince(start)))
        let measured = levels.filter { $0 >= 0 }.sorted()
        let still = movement.filter { $0 >= 0 }
        if still.count >= minimum { result.moved = still.filter { $0 > 0 }.count }
        // A phone on a nightstand feels nothing all night. That says nothing about sleep, so it is not counted as quiet.
        let sound = measured.count >= minimum, motion = (result.moved ?? 0) > 0
        guard sound || motion else { return result }
        let floor = sound ? measured[measured.count / 5] : 0
        let minutes = 0..<max(sound ? levels.count : 0, motion ? movement.count : 0)
        let heard = minutes.map { sound && $0 < levels.count ? levels[$0] : missing }
        let felt = minutes.map { motion && $0 < movement.count ? movement[$0] : missing }
        let known = minutes.map { heard[$0] >= 0 || felt[$0] >= 0 }
        let noisy = minutes.map { heard[$0] > floor + rise || felt[$0] >= stirring }
        // One isolated disturbance is not a restless spell: need two such minutes within a five minute window.
        let active = minutes.map { i in
            noisy[max(0, i - 2)...min(minutes.count - 1, i + 2)].filter { $0 }.count >= 2
        }
        var run = 0, onset: Int?
        for i in minutes {
            run = known[i] && !active[i] ? run + 1 : 0
            if run == sustained { onset = i - sustained + 1; break }
        }
        let kinds: [SleepSummary.Kind] = minutes.map { i in
            if !known[i] { return .unmeasured }
            guard let onset, i >= onset else { return .settling }
            return active[i] ? .restless : .quiet
        }
        for (i, kind) in kinds.enumerated() {
            if result.segments.last?.kind == kind { result.segments[result.segments.count - 1].minutes += 1 }
            else { result.segments.append(.init(kind: kind, start: i, minutes: 1)) }
        }
        result.settling = onset ?? minutes.count
        result.quiet = kinds.filter { $0 == .quiet }.count
        result.restless = kinds.filter { $0 == .restless }.count
        return result
    }

    /// Average clock time across midnight, in minutes after midnight, and the mean distance from it.
    public static func rhythm(_ dates: [Date], calendar: Calendar = .current) -> (minute: Int, spread: Int)? {
        guard !dates.isEmpty else { return nil }
        let minutes = dates.map { Double(calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)) }
        let angles = minutes.map { $0 / 1440 * 2 * Double.pi }
        let mean = atan2(angles.map(sin).reduce(0, +), angles.map(cos).reduce(0, +))
        let center = (mean / (2 * Double.pi) * 1440 + 1440).truncatingRemainder(dividingBy: 1440)
        let spread = minutes.map { value -> Double in
            let gap = abs(value - center)
            return min(gap, 1440 - gap)
        }.reduce(0, +) / Double(minutes.count)
        return (Int(center.rounded()) % 1440, Int(spread.rounded()))
    }
}

/// Reduces accelerometer samples to seconds of movement per minute. Raw samples are never stored.
public struct MovementMeter: Sendable {
    /// Change between samples, in g. A resting phone stays well below it.
    static let threshold = 0.02
    private var last: (x: Double, y: Double, z: Double)?
    private var marked: Int?
    public private(set) var samples = 0
    public private(set) var seconds = 0
    public init() {}
    public mutating func add(x: Double, y: Double, z: Double, second: Int) {
        samples += 1
        defer { last = (x, y, z) }
        guard let last, marked != second else { return }
        let change = ((x-last.x)*(x-last.x) + (y-last.y)*(y-last.y) + (z-last.z)*(z-last.z)).squareRoot()
        if change > Self.threshold { seconds += 1; marked = second }
    }
    /// Closes the minute. `missing` when the sensor delivered nothing.
    public mutating func take() -> Int {
        defer { samples = 0; seconds = 0 }
        return samples == 0 ? SleepAnalysis.missing : min(60, seconds)
    }
}

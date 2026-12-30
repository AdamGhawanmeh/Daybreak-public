import Foundation

/// What a minute of the night probably was. Daybreak has no trained stage model, so it never names REM or deep sleep.
public enum SleepStage: String, CaseIterable, Codable, Sendable {
    /// Before falling asleep, in a long disturbed spell, or stirring at the end.
    case awake
    /// Asleep, but close to a disturbance.
    case light
    /// Well inside a long stretch without movement or disturbing sound.
    case deep
    case unmeasured
    public var isAsleep: Bool { self == .light || self == .deep }
}

/// An estimate from sound and, when the phone lies on the mattress, movement.
public struct SleepSummary: Equatable, Sendable {
    public enum Kind: String, Sendable { case settling, quiet, restless, unmeasured }
    public struct Segment: Equatable, Sendable, Identifiable {
        public var kind: Kind
        public var start: Int
        public var minutes: Int
        public var id: Int { start }
    }
    public struct Phase: Equatable, Sendable, Identifiable {
        public var stage: SleepStage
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
    /// One per minute. Empty without enough data for an estimate.
    public var stages: [SleepStage] = []
    /// Nil when the night has too little sound data to say anything.
    public var snoring: Snoring?
    /// Share of measured minutes after settling that were quiet.
    public var calm: Double? {
        guard let quiet, let restless, quiet + restless > 0 else { return nil }
        return Double(quiet) / Double(quiet + restless)
    }

    public func minutes(_ stage: SleepStage) -> Int { stages.filter { $0 == stage }.count }
    public var recorded: Int { stages.count - minutes(.unmeasured) }
    /// Share of the time in bed that was measured.
    public var coverage: Double { stages.isEmpty ? 0 : Double(recorded) / Double(stages.count) }
    public var asleep: Int? { stages.isEmpty ? nil : stages.filter(\.isAsleep).count }
    /// Minutes until sleep began. Nil when it never did.
    public var latency: Int? { stages.firstIndex(where: \.isAsleep) }
    /// Percent of the measured time in bed. Gaps count neither for nor against it.
    public var efficiency: Int? { recorded > 0 ? Int((Double(asleep ?? 0) / Double(recorded) * 100).rounded()) : nil }
    public var phases: [Phase] {
        stages.enumerated().reduce(into: []) { list, next in
            if list.last?.stage == next.element { list[list.count - 1].minutes += 1 }
            else { list.append(.init(stage: next.element, start: next.offset, minutes: 1)) }
        }
    }
}

public enum SleepAnalysis {
    public static let missing = -1
    /// Shortest session that gets a report, in minutes.
    public static let minimum = 30
    static let rise = 12, sustained = 10, stirring = 3
    /// Disturbed minutes in a row that count as being awake, and undisturbed ones that count as a still stretch.
    static let awakening = 7, stretch = 20, easing = 10

    /// Maps average power in dBFS to 0...100.
    public static func level(decibels: Float) -> Int {
        guard decibels.isFinite else { return 0 }
        return Int((min(0, max(-60, decibels)) + 60) / 60 * 100)
    }
    /// Loudness with 1 dB steps and a deeper range than `level`: dBFS + 100, 0...100.
    public static func loudness(decibels: Double) -> Int {
        guard decibels.isFinite else { return 0 }
        return Int((min(0, max(-100, decibels)) + 100).rounded())
    }
    /// The room without its disturbances, as `loudness`.
    public static func background(floors: [Int]) -> Int? { background(floors) }
    static func loudness(level: Int) -> Int { Int((Double(level) * 0.6 + 40).rounded()) }
    /// A value low enough to be the background, but not a single odd minute.
    static func background(_ values: [Int]) -> Int? {
        let known = values.filter { $0 >= 0 }.sorted()
        return known.isEmpty ? nil : known[known.count / 5]
    }

    /// `levels` holds the loudest reading of each minute since `start`, `movement` the seconds of movement in it, `snoring` the seconds
    /// of snoring, `loudness` its loudest second and `floors` the background of that minute. Any of them may be `missing` or shorter.
    public static func summarize(start: Date, end: Date, levels: [Int], movement: [Int] = [], snoring: [Int] = [], loudness: [Int] = [], floors: [Int] = []) -> SleepSummary {
        var result = SleepSummary(inBed: max(0, end.timeIntervalSince(start)))
        let measured = levels.filter { $0 >= 0 }
        let still = movement.filter { $0 >= 0 }
        if still.count >= minimum { result.moved = still.filter { $0 > 0 }.count }
        // A phone on a nightstand feels nothing all night. That says nothing about sleep, so it is not counted as quiet.
        let sound = measured.count >= minimum, motion = (result.moved ?? 0) > 0
        guard sound || motion else { return result }
        let floor = sound ? background(levels) ?? 0 : 0
        let minutes = 0..<max(sound ? levels.count : 0, motion ? movement.count : 0, Int(result.inBed / 60))
        func value(_ list: [Int], _ i: Int) -> Int { i < list.count ? list[i] : missing }
        let heard = minutes.map { sound ? value(levels, $0) : missing }
        let felt = minutes.map { motion ? value(movement, $0) : missing }
        let known = minutes.map { heard[$0] >= 0 || felt[$0] >= 0 }
        let noisy = minutes.map { i -> Bool in
            if felt[i] >= stirring { return true }
            guard heard[i] > floor + rise else { return false }
            // Snoring is loud but not a disturbance, and neither is a steady fan or sleep sound.
            if value(snoring, i) >= Snoring.seconds { return false }
            let steady = value(floors, i)
            return steady < 0 || self.loudness(level: heard[i]) >= steady + 8
        }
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
        result.stages = stages(result.segments, still: minutes.map { known[$0] && !active[$0] && !noisy[$0] && felt[$0] <= 0 })
        if snoring.filter({ $0 >= 0 }).count >= minimum {
            let base = background(floors) ?? self.loudness(level: floor)
            let heard = minutes.filter { result.stages[$0].isAsleep && value(snoring, $0) >= Snoring.seconds }
            result.snoring = Snoring(above: heard.map { max(0, value(loudness, $0) - base) }, asleep: result.asleep ?? 0)
        }
        return result
    }

    private static func stages(_ segments: [SleepSummary.Segment], still: [Bool]) -> [SleepStage] {
        let last = segments.last { $0.kind != .unmeasured }
        var stages = segments.flatMap { part -> [SleepStage] in
            let stage: SleepStage
            switch part.kind {
            case .settling: stage = .awake
            case .unmeasured: stage = .unmeasured
            case .quiet: stage = .light
            case .restless: stage = part.minutes >= awakening || part == last ? .awake : .light
            }
            return Array(repeating: stage, count: part.minutes)
        }
        var i = 0
        while i < stages.count {
            guard stages[i] == .light, still[i] else { i += 1; continue }
            var end = i
            while end < stages.count, stages[end] == .light, still[end] { end += 1 }
            if end - i >= stretch { for k in (i + easing)..<end { stages[k] = .deep } }
            i = end
        }
        return stages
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

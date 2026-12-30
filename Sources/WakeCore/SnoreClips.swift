import Foundation

/// A short recording kept for a night. The file lives in the app's documents.
public struct SnoreClip: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var file: String
    /// The loudest moment.
    public var date: Date
    /// dBFS of the loudest second.
    public var decibels: Double
    /// The classifier's confidence, 0...1.
    public var confidence: Double
    /// Seconds between the loudest moment and the middle of the clip.
    public var offset: Double
    public var length: Double
    public init(id: UUID = UUID(), file: String, date: Date, decibels: Double, confidence: Double, offset: Double = 0, length: Double = 10) {
        self.id = id; self.file = file; self.date = date; self.decibels = decibels
        self.confidence = confidence; self.offset = offset; self.length = length
    }

    static func outranks(_ a: SnoreClip, _ b: SnoreClip) -> Bool {
        let x = min(60, max(-60, a.decibels)), y = min(60, max(-60, b.decibels))
        if x != y { return x > y }
        if a.confidence != b.confidence { return a.confidence > b.confidence }
        if abs(a.offset) != abs(b.offset) { return abs(a.offset) < abs(b.offset) }
        return a.date < b.date
    }
    /// The three loudest and the two at the other end, so that a night is not only represented by its worst moments.
    /// Dropping clips one by one gives the same result as choosing at the end.
    public static func kept(_ clips: [SnoreClip]) -> [SnoreClip] {
        let ranked = clips.sorted(by: outranks)
        return ranked.count <= 5 ? ranked : Array(ranked.prefix(3) + ranked.suffix(2))
    }
}

/// Turns one loudness value per second and the classifier's windows into minutes and moments worth keeping.
/// Seconds count from the start of listening and never go back.
public struct SoundMeter: Sendable {
    public struct Minute: Equatable, Sendable {
        public var level, floor, snoring, loudness: Int
    }
    public struct Peak: Equatable, Sendable {
        public var second: Int
        public var decibels: Double
        public var confidence: Double
    }
    public static let confidence = 0.6
    /// A sound has to rise this far above the background to be worth a later check.
    static let prominence = 8.0, reach = 5, span = 10
    /// False while the classifier cannot run. Loud moments are then reported unchecked.
    public var classifies = true
    private var values: [Double] = []
    private var recent: [Int: Double] = [:]
    private var snored = Set<Int>()
    private var loudest: Double?
    private var calm: Double?
    private var pending: (peak: Peak, first: Int)?
    private var blocked = -1
    public init() {}

    public mutating func hear(_ decibels: Double, second: Int) {
        let value = decibels.isFinite ? decibels : -100
        values.append(value)
        recent[second] = value
        recent = recent.filter { $0.key > second - 20 }
        if !classifies, value >= (calm ?? Self.quiet(values)) + Self.prominence { notice(second, value, 0) }
    }
    /// One analysis window. Overlapping windows are fine.
    public mutating func classify(_ seconds: Range<Int>, confidence: Double) {
        guard confidence >= Self.confidence else { return }
        for second in seconds {
            guard let value = recent[second] else { continue }
            snored.insert(second)
            loudest = max(loudest ?? value, value)
            notice(second, value, confidence)
        }
    }
    private mutating func notice(_ second: Int, _ decibels: Double, _ confidence: Double) {
        guard second > blocked else { return }
        let peak = Peak(second: second, decibels: decibels, confidence: confidence)
        guard let held = pending else { pending = (peak, second); return }
        if second <= held.first + Self.span, (decibels, confidence) > (held.peak.decibels, held.peak.confidence) { pending = (peak, held.first) }
    }
    /// The loudest moment of a spell, once everything that belongs in its clip has been heard.
    public mutating func settled(at second: Int) -> Peak? {
        guard let held = pending, second > held.peak.second + Self.reach else { return nil }
        pending = nil
        blocked = held.peak.second + 2 * Self.reach
        return held.peak
    }
    /// Closes the minute.
    public mutating func take() -> Minute {
        defer {
            if !values.isEmpty { calm = Self.quiet(values) }
            values = []; snored = []; loudest = nil
        }
        guard let top = values.max() else {
            return Minute(level: SleepAnalysis.missing, floor: SleepAnalysis.missing, snoring: SleepAnalysis.missing, loudness: SleepAnalysis.missing)
        }
        return Minute(level: SleepAnalysis.level(decibels: Float(top)), floor: SleepAnalysis.loudness(decibels: Self.quiet(values)),
            snoring: classifies ? min(60, snored.count) : SleepAnalysis.missing, loudness: loudest.map { SleepAnalysis.loudness(decibels: $0) } ?? SleepAnalysis.missing)
    }
    private static func quiet(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 5]
    }
}

/// The last seconds of sound, addressed by their position since listening began.
public struct SoundRing: Sendable {
    private var buffer: [Float]
    public private(set) var end = 0
    public init(capacity: Int) { buffer = Array(repeating: 0, count: capacity) }
    public mutating func append(_ samples: some Sequence<Float>) {
        for value in samples { buffer[end % buffer.count] = value; end += 1 }
    }
    /// The part of `range` that was heard and is still held, and where it begins.
    public func slice(_ range: Range<Int>) -> (start: Int, samples: [Float]) {
        let low = max(range.lowerBound, 0, end - buffer.count), high = min(range.upperBound, end)
        guard low < high else { return (low, []) }
        return (low, (low..<high).map { buffer[$0 % buffer.count] })
    }
}

/// When to restart a microphone that went silent. Quick tries first, then a long pause so a taken microphone costs no battery.
public struct RestartPolicy: Sendable {
    static let patience = 3.0, tries = 5, spacing = 2.0, cooldown = 300.0
    private var attempts = 0
    private var next = Date.distantPast
    public init() {}
    /// True after the quick tries failed.
    public var isCoolingDown: Bool { attempts == 0 && next != .distantPast }
    public mutating func reset() { self = Self() }
    /// Another app holds the microphone. Asking again at once would fail.
    public mutating func hold(at now: Date) { attempts = 0; next = now.addingTimeInterval(Self.cooldown) }
    public mutating func isDue(silentFor seconds: TimeInterval, at now: Date) -> Bool {
        guard seconds >= Self.patience, now >= next else { return false }
        attempts += 1
        if attempts >= Self.tries { hold(at: now) } else { next = now.addingTimeInterval(Self.spacing * Double(attempts)) }
        return true
    }
}

/// Sessions cut off because the app was closed.
public enum SleepRecovery {
    /// After this long the night is over and tracking cannot be continued.
    static let limit = 12.0 * 3600
    /// When to close a cut-off session, or nil while it can still be continued. `minutes` is the number of saved minutes.
    public static func end(start: Date, minutes: Int, now: Date) -> Date? {
        let last = start.addingTimeInterval(Double(minutes * 60))
        return now.timeIntervalSince(last) > limit ? max(last, start) : nil
    }
}

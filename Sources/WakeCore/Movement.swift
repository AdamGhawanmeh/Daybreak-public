import Foundation

/// Counts steps from raw accelerometer samples, in g. Each step lifts the total acceleration above its average once.
/// Shaking the phone instead costs steps.
public struct StepCounter: Sendable {
    public enum Event: Equatable, Sendable { case none, step, caught }
    public static let interval: TimeInterval = 0.05
    static let rise = 0.05, fall = 0.0, shortest: TimeInterval = 0.27
    /// This many jolts within the window are shaking, not walking.
    static let jolt = 0.25, jolts = 10, window: TimeInterval = 3
    public static let penalty = 10
    static let rest: TimeInterval = 2
    /// Can fall below zero after a penalty.
    public private(set) var count = 0
    /// When the last step was made.
    public private(set) var moved = -Double.infinity
    private var average = 1.0, smooth = 1.0, lifted = false
    private var last: (x: Double, y: Double, z: Double)?
    private var shaken: [TimeInterval] = []
    private var resting = -Double.infinity
    public init() {}

    public mutating func add(x: Double, y: Double, z: Double, at time: TimeInterval) -> Event {
        defer { last = (x, y, z) }
        let total = (x * x + y * y + z * z).squareRoot()
        average += (total - average) * 0.03
        smooth += (total - smooth) * 0.35
        guard time >= resting else { return .none }
        if let last, (abs(x - last.x) + abs(y - last.y) + abs(z - last.z)) / 3 > Self.jolt {
            shaken = shaken.filter { time - $0 < Self.window } + [time]
            if shaken.count >= Self.jolts {
                shaken = []; resting = time + Self.rest; count -= Self.penalty
                return .caught
            }
        }
        let height = smooth - average
        if lifted { if height < Self.fall { lifted = false } } else if height > Self.rise, time - moved >= Self.shortest {
            lifted = true; moved = time; count += 1
            return .step
        }
        return .none
    }
}

/// Words to say, one on each beat, and how many were heard.
public struct BeatScore: Equatable, Sendable {
    public static let cells = 8
    public let cues: [String]
    public init(cues: [String]) { self.cues = cues }
    public init<G: RandomNumberGenerator>(words: [String], rounds: Int, using g: inout G) {
        // Four words, each twice a round, never the same one twice in a row.
        var cues: [String] = []
        for _ in 0..<max(1, rounds) {
            let four = Array(words.shuffled(using: &g).prefix(4))
            for _ in 0..<2 {
                var half = four.shuffled(using: &g)
                if half.first == cues.last, half.count > 1 { half.swapAt(0, half.count - 1) }
                cues += half
            }
        }
        self.cues = cues
    }
    /// Which cues were answered by the words heard so far, in order. Extra words in between do no harm.
    public func hits(heard: [String], reached: Int) -> Set<Int> {
        let open = Array(cues.prefix(max(0, reached))), said = heard.map { $0.lowercased() }
        guard !open.isEmpty, !said.isEmpty else { return [] }
        var best = Array(repeating: Array(repeating: 0, count: said.count + 1), count: open.count + 1)
        for i in stride(from: open.count - 1, through: 0, by: -1) {
            for j in stride(from: said.count - 1, through: 0, by: -1) {
                best[i][j] = open[i] == said[j] ? best[i + 1][j + 1] + 1 : max(best[i + 1][j], best[i][j + 1])
            }
        }
        var result = Set<Int>(), i = 0, j = 0
        while i < open.count, j < said.count {
            if open[i] == said[j] { result.insert(i); i += 1; j += 1 } else if best[i][j + 1] >= best[i + 1][j] { j += 1 } else { i += 1 }
        }
        return result
    }
    /// The share of words that is enough. It drops with every failed try, so a noisy room cannot keep anybody in the mission.
    public static func needed(failures: Int) -> Double { max(0.10, 0.25 - 0.05 * Double(failures)) }
    public func passes(hits: Int, failures: Int) -> Bool { Double(hits) + 1e-9 >= Self.needed(failures: failures) * Double(cues.count) }
}

/// How different a photo may be from the reference. Each failed try allows a little more.
public enum PhotoMatch {
    public static func tolerance(failures: Int) -> Float { min(0.5 + 0.05 * Float(failures), 0.9) }
}

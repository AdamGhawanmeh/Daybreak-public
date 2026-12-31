import Foundation

public enum Mission: String, Codable, CaseIterable, Sendable {
    case none, math, typing, memory, shake, steps, squat, barcode, photo, hunt, beat, symbol, tapping, pairs, puzzle, colours

    public enum Group: String, CaseIterable, Sendable {
        case popular, actions, quizzes
        public var missions: [Mission] {
            switch self {
            case .popular: return [.hunt, .beat]
            case .actions: return [.steps, .barcode, .shake, .photo, .squat, .tapping]
            case .quizzes: return [.pairs, .memory, .puzzle, .colours, .math, .symbol, .typing]
            }
        }
    }

    /// What the number in the settings stands for.
    public enum Unit: Sendable { case rounds, times, steps, seconds, none }
    public var unit: Unit {
        switch self {
        case .math, .typing, .memory, .symbol, .beat, .tapping, .pairs, .puzzle, .colours: return .rounds
        case .shake, .squat: return .times
        case .steps: return .steps
        case .hunt: return .seconds
        case .barcode, .photo, .none: return .none
        }
    }
    public var counts: ClosedRange<Int> {
        switch self {
        case .math, .memory, .symbol: return 1...99
        case .typing, .beat: return 1...20
        case .tapping, .pairs, .puzzle: return 1...10
        case .colours: return 3...50
        case .shake: return 5...160
        case .steps: return 15...990
        case .squat: return 5...990
        case .hunt: return 10...120
        case .barcode, .photo, .none: return 1...1
        }
    }
    public var countStep: Int {
        switch self {
        case .steps, .squat: return 5
        case .hunt: return 10
        default: return 1
        }
    }
    public var defaultCount: Int {
        switch self {
        case .math: return 2
        case .memory, .symbol: return 3
        case .shake: return 30
        case .steps, .squat: return 20
        case .hunt: return 40
        case .colours: return 8
        default: return 1
        }
    }
    /// Number of difficulty levels. 1 means there is no choice.
    public var levels: Int {
        switch self {
        case .math: return 7
        case .memory, .symbol, .shake: return 5
        case .pairs: return 4
        case .tapping, .puzzle, .colours: return 3
        default: return 1
        }
    }
    public var defaultLevel: Int { self == .shake || self == .pairs ? 1 : 0 }
}

/// One mission of an alarm, with its own settings.
public struct Step: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var mission: Mission
    /// Rounds, repetitions, steps or seconds. See `Mission.unit`.
    public var count: Int
    /// 0 is the easiest.
    public var level: Int
    public var phrases: [String] = []
    /// Codes that finish a barcode mission. Any of them counts.
    public var codes: [String] = []
    /// Things to look for, as image classification labels.
    public var targets: [String] = []
    /// Volume of the music in the beat mission. Quiet music is easier to be heard over.
    public var music = Step.musicLevels[0]
    /// The built-in picture of a puzzle. Nil draws one for each round. A photo stored under the step's id comes first.
    public var scene: String?
    public static let musicLevels = [0.2, 0.5, 0.8]

    public init(_ mission: Mission, count: Int? = nil, level: Int? = nil) {
        self.mission = mission
        self.count = count ?? mission.defaultCount
        self.level = level ?? mission.defaultLevel
        clamp()
    }
    public mutating func clamp() {
        count = min(mission.counts.upperBound, max(mission.counts.lowerBound, count))
        level = min(mission.levels - 1, max(0, level))
    }
    /// Separate questions to answer. A movement goal or a single match is one round however large its count is, and
    /// the beat mission judges all of its rounds together.
    public var rounds: Int { mission.unit == .rounds && mission != .beat ? count : 1 }

    private enum CodingKeys: String, CodingKey { case id, mission, count, level, phrases, codes, targets, music, scene }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try c.decode(Mission.self, forKey: .mission), count: try c.decodeIfPresent(Int.self, forKey: .count), level: try c.decodeIfPresent(Int.self, forKey: .level))
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        phrases = try c.decodeIfPresent([String].self, forKey: .phrases) ?? []
        codes = try c.decodeIfPresent([String].self, forKey: .codes) ?? []
        targets = try c.decodeIfPresent([String].self, forKey: .targets) ?? []
        music = try c.decodeIfPresent(Double.self, forKey: .music) ?? music
        scene = try c.decodeIfPresent(String.self, forKey: .scene)
    }
}

/// The way out of a mission that cannot be done, such as a photo of a place one is not at. Every use in a month makes the next one longer.
public enum EmergencyExit {
    public static let taps = 10
    /// Missions that depend on a place, a thing, the body or a skill. The others can always be finished.
    public static func isOffered(for step: Step) -> Bool {
        switch step.mission {
        case .photo, .barcode, .squat, .hunt, .beat: return true
        case .math: return step.level >= 5
        case .tapping: return step.level >= 2
        default: return false
        }
    }
    /// Sentences to type, given earlier uses this month.
    public static func rounds(used: Int) -> Int { used < 3 ? used + 1 : used == 3 ? 3 : used + 1 }
    /// Sentences get longer: 0 short, 1 medium, 2 long.
    public static func length(used: Int) -> Int { used == 0 ? 0 : used < 4 ? 1 : 2 }
}

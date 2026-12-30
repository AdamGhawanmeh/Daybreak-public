import Foundation

public struct MathProblem: Equatable, Sendable {
    public let text: String
    public let answer: Int
    /// Offered at the easiest level only. Otherwise the answer is typed.
    public let choices: [Int]

    public init(level: Int) { var g = SystemRandomNumberGenerator(); self.init(level: level, using: &g) }
    public init<G: RandomNumberGenerator>(level: Int, using g: inout G) {
        func pick(_ range: ClosedRange<Int>) -> Int { .random(in: range, using: &g) }
        let digit = 1...9, tens = 10...99, hundreds = 100...999
        var options: [Int] = []
        switch level {
        case ..<2:
            let a = pick(digit), b = pick(digit)
            (text, answer) = ("\(a) + \(b)", a + b)
            if level < 1 { options = Self.options(a, b, using: &g) }
        case 2, 3:
            let terms = (0..<level).map { _ in pick(tens) }
            (text, answer) = (terms.map(String.init).joined(separator: " + "), terms.reduce(0, +))
        default:
            let (a, b, c) = level == 4 ? (pick(tens), pick(digit), pick(tens)) : level == 5 ? (pick(tens), pick(tens), pick(hundreds)) : (pick(hundreds), pick(tens), pick(1000...9999))
            (text, answer) = ("\(a) × \(b) + \(c)", a * b + c)
        }
        choices = options
    }
    /// The answer and two plausible mistakes.
    private static func options<G: RandomNumberGenerator>(_ a: Int, _ b: Int, using g: inout G) -> [Int] {
        let answer = a + b
        let slips = [abs(a - b), a * b, 2 * a, 2 * b].shuffled(using: &g), near = [answer + 10, answer - 10, answer + 20, answer + 30]
        var result = [answer]
        for value in (Bool.random(using: &g) ? slips + near : near + slips) where value > 0 && !result.contains(value) && result.count < 3 { result.append(value) }
        return result.shuffled(using: &g)
    }
    /// A fixed illustration of each level for the settings.
    public static func example(level: Int) -> String {
        ["3 + 4", "7 + 8", "36 + 47", "28 + 51 + 34", "43 × 7 + 58", "38 × 24 + 316", "427 × 36 + 2851"][min(6, max(0, level))]
    }
}

/// An equation whose operators were removed.
public struct SymbolProblem: Equatable, Sendable {
    public enum Operator: String, CaseIterable, Sendable { case plus = "+", minus = "−", times = "×", divide = "÷" }
    public let numbers: [Int]
    public let target: Int
    public let offered: [Operator]
    let solution: [Operator]
    public var blanks: Int { numbers.count - 1 }

    public init(level: Int) { var g = SystemRandomNumberGenerator(); self.init(level: level, using: &g) }
    public init<G: RandomNumberGenerator>(level: Int, using g: inout G) {
        let level = min(4, max(0, level)), count = [1, 2, 2, 2, 3][level]
        let offered = level < 2 ? [Operator.plus, .minus] : Operator.allCases
        while true {
            let numbers = (0...count).map { Int.random(in: $0 == 0 && level == 3 ? 10...99 : 1...9, using: &g) }
            let operators = (0..<count).map { _ in offered.randomElement(using: &g)! }
            guard let value = Self.evaluate(numbers, operators), value >= 0 else { continue }
            (self.numbers, target, self.offered, solution) = (numbers, value, offered, operators)
            return
        }
    }
    /// Any operators that give the target are right, not only the ones it was made from.
    public func accepts(_ operators: [Operator]) -> Bool { operators.count == blanks && Self.evaluate(numbers, operators) == target }

    /// Multiplication and division first. Nil when a division leaves a remainder.
    static func evaluate(_ numbers: [Int], _ operators: [Operator]) -> Int? {
        var terms = [numbers[0]]
        for (op, n) in zip(operators, numbers.dropFirst()) {
            switch op {
            case .plus: terms.append(n)
            case .minus: terms.append(-n)
            case .times: terms[terms.count - 1] *= n
            case .divide:
                guard terms[terms.count - 1] % n == 0 else { return nil }
                terms[terms.count - 1] /= n
            }
        }
        return terms.reduce(0, +)
    }
}

/// A board of squares to remember.
public struct MemoryBoard: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable { case hit, solved, miss, failed, ignored }
    /// Wrong squares that end a board.
    public static let misses = 2
    public let width: Int
    public let seconds: Int
    public let targets: Set<Int>
    public private(set) var found = Set<Int>()
    public private(set) var missed = Set<Int>()

    public init(level: Int) { var g = SystemRandomNumberGenerator(); self.init(level: level, using: &g) }
    public init<G: RandomNumberGenerator>(level: Int, using g: inout G) {
        let level = min(4, max(0, level))
        width = 3 + level
        seconds = [1, 2, 3, 3, 3][level]
        targets = Set((0..<width * width).shuffled(using: &g).prefix([3, 5, 8, 9, 9][level]))
    }
    public mutating func tap(_ square: Int) -> Outcome {
        guard found.count < targets.count, missed.count < Self.misses, !found.contains(square), !missed.contains(square) else { return .ignored }
        guard targets.contains(square) else {
            missed.insert(square)
            return missed.count < Self.misses ? .miss : .failed
        }
        found.insert(square)
        return found == targets ? .solved : .hit
    }
}

/// Counts shakes from raw accelerometer samples, in g.
public struct ShakeCounter: Sendable {
    static let thresholds = [0.25, 0.5, 0.83, 1.15, 1.5]
    /// At most five shakes a second. Slightly under 0.2 s, because samples arrive on that grid and jitter around it.
    static let pause: TimeInterval = 0.19
    public let threshold: Double
    public private(set) var count = 0
    private var last: (x: Double, y: Double, z: Double)?
    private var counted = -Double.infinity
    public init(level: Int, count: Int = 0) {
        threshold = Self.thresholds[min(4, max(0, level))]
        self.count = count
    }
    /// True when this sample completes a shake.
    public mutating func add(x: Double, y: Double, z: Double, at time: TimeInterval) -> Bool {
        defer { last = (x, y, z) }
        guard let last, (abs(x - last.x) + abs(y - last.y) + abs(z - last.z)) / 3 > threshold, time - counted >= Self.pause else { return false }
        counted = time; count += 1
        return true
    }
}

/// Counts squats from vertical acceleration in g, upwards positive and without gravity.
/// Going down starts with a drop, the turn at the bottom pushes up, and standing ends with a second drop.
public struct SquatCounter: Sendable {
    public static let interval: TimeInterval = 0.05
    static let drop = -0.05, push = 0.06, shortest: TimeInterval = 0.8, longest: TimeInterval = 6
    private enum Phase { case standing, lowering, rising }
    private var phase = Phase.standing
    private var began: TimeInterval = 0
    private var smooth = 0.0
    public private(set) var count = 0
    public init() {}
    /// True when this sample completes a squat.
    public mutating func add(_ vertical: Double, at time: TimeInterval) -> Bool {
        smooth += (vertical - smooth) * 0.25 // Steps and tremor are faster than a squat.
        if phase != .standing, time - began > Self.longest { phase = .standing }
        switch phase {
        case .standing: if smooth < Self.drop { phase = .lowering; began = time }
        case .lowering: if smooth > Self.push { phase = .rising }
        case .rising:
            guard smooth < Self.drop else { break }
            phase = .standing
            if time - began >= Self.shortest { count += 1; return true }
        }
        return false
    }
}

import Foundation

/// So many taps in ten seconds. The first tap starts the time.
public struct TapRace: Equatable, Sendable {
    public enum State: Equatable, Sendable { case ready, running, won, lost }
    public static let goals = [30, 50, 70], seconds: TimeInterval = 10
    public let goal: Int
    public private(set) var count = 0
    public private(set) var began: Date?
    public init(level: Int) { goal = Self.goals[min(Self.goals.count - 1, max(0, level))] }
    public func state(at now: Date) -> State {
        if count >= goal { return .won }
        guard let began else { return .ready }
        return now.timeIntervalSince(began) < Self.seconds ? .running : .lost
    }
    public func left(at now: Date) -> TimeInterval { began.map { min(Self.seconds, max(0, Self.seconds - now.timeIntervalSince($0))) } ?? Self.seconds }
    public mutating func tap(at now: Date) {
        guard [.ready, .running].contains(state(at: now)) else { return }
        if began == nil { began = now }
        count += 1
    }
}

/// Cards face down, two of each picture.
public struct PairBoard: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable { case turned, pair, differs, solved, ignored }
    static let sizes = [6, 8, 12, 16]
    public let cards: [Int]
    public private(set) var found = Set<Int>()
    /// Face up and not yet settled. Two different ones stay up until `cover()`.
    public private(set) var open: [Int] = []
    public var columns: Int { cards.count == 6 || cards.count == 12 ? 3 : 4 }
    /// `pictures` is how many different ones there are to choose from.
    public init(level: Int, pictures: Int) { var g = SystemRandomNumberGenerator(); self.init(level: level, pictures: pictures, using: &g) }
    public init<G: RandomNumberGenerator>(level: Int, pictures: Int, using g: inout G) {
        let pairs = min(pictures, Self.sizes[min(Self.sizes.count - 1, max(0, level))] / 2)
        let chosen = (0..<pictures).shuffled(using: &g).prefix(pairs)
        cards = (chosen + chosen).shuffled(using: &g)
    }
    public mutating func turn(_ i: Int) -> Outcome {
        guard cards.indices.contains(i), open.count < 2, !open.contains(i), !found.contains(i) else { return .ignored }
        open.append(i)
        guard open.count == 2 else { return .turned }
        guard cards[open[0]] == cards[open[1]] else { return .differs }
        found.formUnion(open); open = []
        return found.count == cards.count ? .solved : .pair
    }
    public mutating func cover() { open = [] }
}

/// A picture cut into squares that were mixed up. Tapping two swaps them.
public struct PicturePuzzle: Equatable, Sendable {
    static let widths = [3, 4, 5]
    public let width: Int
    /// The piece that lies at each place.
    public private(set) var pieces: [Int]
    public private(set) var picked: Int?
    public var isSolved: Bool { pieces.enumerated().allSatisfy { $0 == $1 } }
    public init(level: Int) { var g = SystemRandomNumberGenerator(); self.init(level: level, using: &g) }
    public init<G: RandomNumberGenerator>(level: Int, using g: inout G) {
        width = Self.widths[min(Self.widths.count - 1, max(0, level))]
        // One long ring, so that no piece starts in its place.
        let order = (0..<width * width).shuffled(using: &g)
        pieces = Array(repeating: 0, count: order.count)
        for (i, place) in order.enumerated() { pieces[place] = order[(i + 1) % order.count] }
    }
    public func isHome(_ place: Int) -> Bool { pieces[place] == place }
    /// True when two pieces changed places.
    public mutating func tap(_ place: Int) -> Bool {
        guard pieces.indices.contains(place), !isSolved else { return false }
        guard let first = picked else { if !isHome(place) { picked = place }; return false }
        picked = nil
        guard first != place, !isHome(place) else { return false }
        pieces.swapAt(first, place)
        return true
    }
}

/// The name of one colour printed in another. Every colour also has a shape, so it can be told without seeing colours.
public struct ColourTrap: Equatable, Sendable {
    public enum Tint: String, CaseIterable, Sendable { case red, blue, green, yellow, purple, orange }
    public let word: Tint, ink: Tint
    /// The word itself is asked for, not its colour.
    public let asksWord: Bool
    public let choices: [Tint]
    public var answer: Tint { asksWord ? word : ink }
    public init(level: Int) { var g = SystemRandomNumberGenerator(); self.init(level: level, using: &g) }
    public init<G: RandomNumberGenerator>(level: Int, using g: inout G) {
        let tints = Array(Tint.allCases.prefix(level < 2 ? 4 : 6))
        word = tints.randomElement(using: &g)!
        let given = word
        ink = tints.filter { $0 != given }.randomElement(using: &g)!
        asksWord = level > 0 && Bool.random(using: &g)
        choices = tints.shuffled(using: &g)
    }
}

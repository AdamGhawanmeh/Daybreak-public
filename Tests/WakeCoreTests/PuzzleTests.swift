import XCTest
@testable import WakeCore

final class PuzzleTests: XCTestCase {
    /// Splits "12 × 3 + 45" and works it out independently of the generator.
    private func value(_ text: String) -> Int {
        text.components(separatedBy: " + ").map { $0.components(separatedBy: " × ").map { Int($0)! }.reduce(1, *) }.reduce(0, +)
    }
    func testMathLevels() {
        let shapes = [[1, 1], [1, 1], [2, 2], [2, 2, 2], [2, 1, 2], [2, 2, 3], [3, 2, 4]]
        for level in 0..<7 {
            for _ in 0..<300 {
                let p = MathProblem(level: level)
                XCTAssertEqual(value(p.text), p.answer)
                XCTAssertEqual(p.text.split(whereSeparator: { !$0.isNumber }).map(\.count), shapes[level], p.text)
                XCTAssertEqual(p.choices.isEmpty, level > 0)
                XCTAssertLessThanOrEqual(String(p.answer).count, 6, "fits the keypad")
                if level == 0 {
                    XCTAssertEqual(Set(p.choices).count, 3)
                    XCTAssertTrue(p.choices.contains(p.answer) && p.choices.allSatisfy { $0 > 0 })
                }
            }
            XCTAssertFalse(MathProblem.example(level: level).isEmpty)
        }
    }
    func testSymbols() {
        for level in 0..<5 {
            for _ in 0..<300 {
                let p = SymbolProblem(level: level)
                XCTAssertEqual(p.blanks, [1, 2, 2, 2, 3][level])
                XCTAssertEqual(p.offered.count, level < 2 ? 2 : 4)
                XCTAssertTrue(p.accepts(p.solution))
                XCTAssertFalse(p.accepts([]))
                XCTAssertEqual(p.numbers[0] >= 10, level == 3)
                XCTAssertGreaterThanOrEqual(p.target, 0)
            }
        }
        XCTAssertEqual(SymbolProblem.evaluate([2, 3, 4], [.plus, .times]), 14, "multiplication comes first")
        XCTAssertEqual(SymbolProblem.evaluate([9, 8, 4], [.minus, .divide]), 7)
        XCTAssertNil(SymbolProblem.evaluate([9, 4], [.divide]))
        XCTAssertEqual(SymbolProblem.evaluate([2, 2], [.plus]), SymbolProblem.evaluate([2, 2], [.times]), "two answers can both be right")
    }
    func testMemoryBoard() {
        for level in 0..<5 {
            var board = MemoryBoard(level: level)
            XCTAssertEqual(board.width, 3 + level)
            XCTAssertEqual(board.targets.count, [3, 5, 8, 9, 9][level])
            let targets = board.targets.sorted(), wrong = Set(0..<board.width * board.width).subtracting(targets).sorted()
            XCTAssertEqual(board.tap(wrong[0]), .miss)
            XCTAssertEqual(board.tap(wrong[0]), .ignored, "the same mistake counts once")
            for square in targets.dropLast() { XCTAssertEqual(board.tap(square), .hit) }
            var other = board
            XCTAssertEqual(board.tap(targets.last!), .solved)
            XCTAssertEqual(board.tap(wrong[1]), .ignored)
            XCTAssertEqual(other.tap(wrong[1]), .failed)
            XCTAssertEqual(other.tap(targets.last!), .ignored)
        }
    }
    func testShakes() {
        var gentle = ShakeCounter(level: 4), easy = ShakeCounter(level: 0)
        for i in 0..<50 { // Five seconds of 0.4 g changes at 10 Hz.
            let x = i % 2 == 0 ? 0.6 : -0.6
            _ = gentle.add(x: x, y: 0, z: 1, at: Double(i) / 10)
            _ = easy.add(x: x, y: 0, z: 1, at: Double(i) / 10)
        }
        XCTAssertEqual(gentle.count, 0, "too weak for the hardest level")
        XCTAssertTrue((24...26).contains(easy.count), "at most five a second, got \(easy.count)")
        XCTAssertFalse(easy.add(x: 0.6, y: 0, z: 1, at: 9.0) && easy.add(x: 0.6, y: 0, z: 1, at: 9.5), "a phone at rest does not count")
    }
    /// Height of a body doing squats, differentiated twice, against walking and a phone being waved.
    func testSquats() {
        func count(seconds: Double, _ acceleration: (Double) -> Double) -> Int {
            var counter = SquatCounter()
            for i in 0..<Int(seconds / SquatCounter.interval) { let t = Double(i) * SquatCounter.interval; _ = counter.add(acceleration(t), at: t) }
            return counter.count
        }
        // 40 cm deep, 2.5 s each: height = -0.2 (1 - cos wt).
        let w = 2 * Double.pi / 2.5, squat = { (t: Double) in -0.2 * w * w * cos(w * t) / 9.81 }
        XCTAssertTrue((9...10).contains(count(seconds: 25.5, squat)), "got \(count(seconds: 25.5, squat))")
        XCTAssertEqual(count(seconds: 25, { _ in 0 }), 0)
        XCTAssertEqual(count(seconds: 25, { 0.25 * sin(2 * .pi * 2 * $0) }), 0, "walking at two steps a second")
        XCTAssertEqual(count(seconds: 25, { 0.8 * sin(2 * .pi * 4 * $0) }), 0, "shaking the phone")
    }
}

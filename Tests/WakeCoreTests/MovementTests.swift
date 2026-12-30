import XCTest
@testable import WakeCore

final class MovementTests: XCTestCase {
    /// Walking as an upright bounce with a weaker heel strike, `rate` steps a second.
    private func walk(_ counter: inout StepCounter, seconds: Double, rate: Double, size: Double = 0.18, from start: Double = 0) -> [StepCounter.Event] {
        stride(from: 0, to: seconds, by: StepCounter.interval).map { t in
            let bounce = size * sin(2 * .pi * rate * t) + size * 0.25 * sin(4 * .pi * rate * t)
            return counter.add(x: 0.1, y: -(1 + bounce) * 0.8, z: -(1 + bounce) * 0.6, at: start + t)
        }
    }
    func testWalkingCounts() {
        for rate in [1.4, 1.8, 2.3] {
            var counter = StepCounter()
            let events = walk(&counter, seconds: 20, rate: rate)
            XCTAssertEqual(Double(counter.count), 20 * rate, accuracy: 3, "at \(rate) steps a second")
            XCTAssertFalse(events.contains(.caught))
        }
    }
    func testLyingStillCountsNothing() {
        var counter = StepCounter(), g = SystemRandomNumberGenerator()
        for t in stride(from: 0.0, to: 30, by: StepCounter.interval) {
            _ = counter.add(x: .random(in: -0.01...0.01, using: &g), y: .random(in: -0.01...0.01, using: &g), z: -1, at: t)
        }
        XCTAssertEqual(counter.count, 0)
    }
    func testShakingCostsSteps() {
        var counter = StepCounter()
        _ = walk(&counter, seconds: 10, rate: 1.8)
        let before = counter.count
        var caught = 0
        for i in 0..<20 where counter.add(x: i % 2 == 0 ? 1.5 : -1.5, y: 0, z: -1, at: 10 + Double(i) * StepCounter.interval) == .caught { caught += 1 }
        XCTAssertEqual(caught, 1)
        XCTAssertLessThan(counter.count, before)
        let after = counter.count
        _ = walk(&counter, seconds: 1, rate: 1.8, from: 11)
        XCTAssertEqual(counter.count, after, "a short rest follows")
        _ = walk(&counter, seconds: 10, rate: 1.8, from: 14)
        XCTAssertGreaterThan(counter.count, after + 12)
    }
    func testBeatScore() {
        var g = SystemRandomNumberGenerator()
        for rounds in [1, 3, 20] {
            let score = BeatScore(words: ["apple", "window", "yellow", "morning", "river"], rounds: rounds, using: &g)
            XCTAssertEqual(score.cues.count, rounds * BeatScore.cells)
            XCTAssertFalse(zip(score.cues, score.cues.dropFirst()).contains(where: ==))
        }
        let score = BeatScore(cues: ["a", "b", "c", "a", "b", "c", "a", "b"])
        XCTAssertEqual(score.hits(heard: ["A", "um", "c", "b"], reached: 8), [0, 2, 4])
        XCTAssertEqual(score.hits(heard: ["a", "b", "c"], reached: 2), [0, 1], "words said ahead of time do not count yet")
        XCTAssertEqual(score.hits(heard: [], reached: 8), [])
        XCTAssertFalse(score.passes(hits: 1, failures: 0)); XCTAssertTrue(score.passes(hits: 2, failures: 0))
        XCTAssertTrue(score.passes(hits: 1, failures: 3)); XCTAssertFalse(score.passes(hits: 0, failures: 50))
        XCTAssertEqual(BeatScore.needed(failures: 9), 0.1)
    }
    func testPhotoTolerance() {
        XCTAssertEqual(PhotoMatch.tolerance(failures: 0), 0.5); XCTAssertEqual(PhotoMatch.tolerance(failures: 4), 0.7, accuracy: 0.001)
        XCTAssertEqual(PhotoMatch.tolerance(failures: 30), 0.9)
    }
}

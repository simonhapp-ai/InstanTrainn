import XCTest
@testable import InstanTrainKit

final class SetGoalTests: XCTestCase {
    private let bench = ExerciseLibrary.exercise(named: "Bench Press")!
    private let pullUp = ExerciseLibrary.exercise(named: "Pull-Up")!

    private func sets(_ values: [(Double, Int)]) -> [LoggedSet] {
        values.enumerated().map { LoggedSet(setNumber: $0.offset + 1, weight: $0.element.0, reps: $0.element.1) }
    }

    func testComparesWithTheSameSetOfLastTime() {
        let last = sets([(65, 10), (65, 9), (65, 8)])
        XCTAssertEqual(SetGoalEngine.sameSet(2, in: last)?.reps, 9)
        // More sets today than last time → the last one.
        XCTAssertEqual(SetGoalEngine.sameSet(5, in: last)?.reps, 8)
        XCTAssertNil(SetGoalEngine.sameSet(1, in: []))
    }

    func testInsideTheRangeOneMoreRep() {
        let range = 8...12
        let goal = SetGoalEngine.goal(setNumber: 1, lastSets: sets([(65, 10), (65, 9)]), bestRecent: LoggedSet(setNumber: 1, weight: 65, reps: 10),
                                      exercise: bench, repRange: range)!
        XCTAssertEqual(goal.weight, 65)
        XCTAssertEqual(goal.reps, 11)
        XCTAssertEqual(goal.previous.reps, 10)
        XCTAssertTrue(goal.isNewBest, "65 × 11 beats the best 65 × 10")
        XCTAssertEqual(goal.changeText(exercise: bench), "+1 Wdh.")
    }

    func testLaterSetGoalIsATargetNotARecord() {
        let goal = SetGoalEngine.goal(setNumber: 3, lastSets: sets([(65, 10), (65, 9), (65, 8)]),
                                      bestRecent: LoggedSet(setNumber: 1, weight: 65, reps: 10), exercise: bench, repRange: 8...12)!
        XCTAssertEqual(goal.reps, 9)
        XCTAssertFalse(goal.isNewBest, "65 × 9 does not beat 65 × 10")
    }

    func testTopOfTheRangeAddsTheNextStep() {
        let goal = SetGoalEngine.goal(setNumber: 1, lastSets: sets([(60, 12)]), bestRecent: nil, exercise: bench, repRange: 8...12)!
        XCTAssertEqual(goal.weight, 60 + bench.progressionStepKg)
        XCTAssertEqual(goal.reps, 8)
        XCTAssertTrue(goal.isNewBest)
        XCTAssertTrue(goal.changeText(exercise: bench).hasPrefix("+"))
        XCTAssertTrue(goal.changeText(exercise: bench).hasSuffix("kg"))
    }

    func testBodyweightAddsReps() {
        let goal = SetGoalEngine.goal(setNumber: 1, lastSets: sets([(0, 8)]), bestRecent: LoggedSet(setNumber: 1, weight: 0, reps: 10),
                                      exercise: pullUp)!
        XCTAssertEqual(goal.weight, 0)
        XCTAssertEqual(goal.reps, 9)
        XCTAssertFalse(goal.isNewBest)
    }

    func testHigherEstimatedOneRepMaxCountsAsABest() {
        let best = LoggedSet(setNumber: 1, weight: 70, reps: 5)
        XCTAssertTrue(SetGoalEngine.beats(LoggedSet(setNumber: 1, weight: 65, reps: 11), best: best, exercise: bench))
        XCTAssertFalse(SetGoalEngine.beats(LoggedSet(setNumber: 1, weight: 50, reps: 6), best: best, exercise: bench))
    }
}

import XCTest
@testable import InstanTrainKit

/// Golden checks: estimates for typical people must land in realistic gym numbers.
/// "8–12" is the weight you manage for 8–12 reps for sure (12-rep max on a real step).
final class StrengthRealismTests: XCTestCase {
    private func ex(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    private func profile(_ sex: Sex, _ weight: Double, _ experience: ExperienceLevel,
                         benchmarks: [StrengthBenchmark] = [], history: [ExercisePerformance] = []) -> StrengthProfile {
        StrengthProfileBuilder.build(performances: history, benchmarks: benchmarks, endurance: nil,
                                     bodyWeight: weight, sex: sex, experience: experience)
    }

    private func assertRange(_ profile: StrengthProfile, _ expectations: [(String, ClosedRange<Double>)],
                             file: StaticString = #filePath, line: UInt = #line) {
        for (name, range) in expectations {
            let value = profile.rangeWeight(for: ex(name))
            XCTAssertNotNil(value, name, file: file, line: line)
            if let value { XCTAssertTrue(range.contains(value), "\(name): \(value) kg not in \(range)", file: file, line: line) }
        }
    }

    func testBeginnerWomanGetsRealGymWeights() {
        assertRange(profile(.female, 62, .underOneYear), [
            ("Bench Press", 20...30), ("Dumbbell Bench Press", 6...10), ("Lat Pulldown", 15...30), ("Squat", 25...45),
            ("Leg Press", 50...100), ("Dumbbell Curl", 3...6), ("Lateral Raise", 2...4), ("Triceps Pushdown", 7.5...15),
            ("Leg Curl", 10...25),
        ])
    }

    func testIntermediateManWithoutValues() {
        assertRange(profile(.male, 82, .oneToThreeYears), [
            ("Bench Press", 55...70), ("Dumbbell Bench Press", 20...28), ("Overhead Press", 35...45), ("Lat Pulldown", 50...65),
            ("Squat", 75...95), ("Leg Press", 140...190), ("Dumbbell Curl", 10...14), ("Lateral Raise", 8...12),
            ("Triceps Pushdown", 27.5...40), ("Leg Curl", 35...50), ("Reverse Fly", 6...10),
        ])
    }

    func testBeginnerMan() {
        assertRange(profile(.male, 75, .new), [
            ("Bench Press", 20...35), ("Dumbbell Curl", 4...8), ("Lateral Raise", 3...6), ("Squat", 30...50),
        ])
    }

    func testNothingBelowTheLightestRealLoad() {
        for person in [profile(.female, 50, .new), profile(.male, 60, .new)] {
            for exercise in ExerciseLibrary.exercises where exercise.isSelectable {
                guard let value = person.rangeWeight(for: exercise) else { continue }
                XCTAssertGreaterThanOrEqual(value, exercise.minimumLoad, exercise.name)
                if let working = person.workingWeight(for: exercise, reps: 10) {
                    XCTAssertGreaterThanOrEqual(working, exercise.minimumLoad, exercise.name)
                }
            }
        }
        XCTAssertEqual(ex("Bench Press").minimumLoad, 20)
        XCTAssertEqual(ex("Dumbbell Curl").minimumLoad, 2)
    }

    func testOneStrongLiftDoesNotSwingDistantFamilies() {
        let plain = profile(.male, 82, .oneToThreeYears)
        let strongBench = profile(.male, 82, .oneToThreeYears,
                                  benchmarks: [StrengthBenchmark(exerciseId: ex("Bench Press").id, weight: 120, reps: 3)])
        func change(_ name: String) -> Double {
            strongBench.estimatedOneRepMax(for: ex(name))! / plain.estimatedOneRepMax(for: ex(name))!
        }
        XCTAssertGreaterThan(change("Bench Press"), 1.4, "the lift itself is taken as it is")
        XCTAssertGreaterThan(change("Incline Dumbbell Press"), 1.2, "same family follows strongly")
        XCTAssertLessThan(change("Squat"), 1.2, "legs move only a little")
        XCTAssertLessThan(change("Squat"), change("Lat Pulldown"), "upper body follows more than legs")
    }

    func testRepsInReserveCountAsReps() {
        let bench = ex("Bench Press")
        let withReserve = profile(.male, 82, .oneToThreeYears, history: [
            ExercisePerformance(workoutId: UUID(), exerciseId: bench.id, date: .now,
                                sets: [LoggedSet(setNumber: 1, weight: 80, reps: 8, rir: 2)])])
        let toFailure = profile(.male, 82, .oneToThreeYears, history: [
            ExercisePerformance(workoutId: UUID(), exerciseId: bench.id, date: .now,
                                sets: [LoggedSet(setNumber: 1, weight: 80, reps: 10)])])
        XCTAssertEqual(withReserve.estimatedOneRepMax(for: bench)!, toFailure.estimatedOneRepMax(for: bench)!, accuracy: 0.01)
    }

    func testRoundingToRealSteps() {
        XCTAssertEqual(WorkoutMath.roundDownToStep(3.9, step: 2), 4)
        XCTAssertEqual(WorkoutMath.roundDownToStep(61, step: 2.5), 60)
        XCTAssertEqual(WorkoutMath.roundDownToStep(59.9, step: 2.5), 60)
    }
}

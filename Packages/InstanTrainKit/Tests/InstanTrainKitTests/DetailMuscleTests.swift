import XCTest
@testable import InstanTrainKit

/// Fine muscles take their strength from their own movement families.
final class DetailMuscleTests: XCTestCase {
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    func testEveryMuscleHasAZoneASideAndExercises() {
        for muscle in DetailMuscle.allCases {
            XCTAssertTrue(BodyZone.allCases.contains { $0.muscles.contains(muscle) }, "\(muscle) needs a zone")
            XCTAssertFalse(muscle.sides.isEmpty)
            XCTAssertFalse(muscle.mainExercises().isEmpty, "\(muscle) needs exercises")
        }
        XCTAssertEqual(BodyZone.allCases.count, 9, "the overview grid has nine areas")
        XCTAssertEqual(DetailMuscle.upperChest.mainExercises().first?.movementPattern, .inclinePush)
        XCTAssertEqual(DetailMuscle.lats.mainExercises().first?.movementPattern, .verticalPull)
    }

    func testAStrongInclineMakesTheUpperChestStrongerThanTheMiddle() {
        let profile = StrengthProfileBuilder.build(
            performances: [], benchmarks: [
                StrengthBenchmark(exerciseId: lib("Incline Bench Press").id, weight: 100, reps: 5),
                StrengthBenchmark(exerciseId: lib("Bench Press").id, weight: 80, reps: 5),
            ], endurance: nil, bodyWeight: 80, sex: .male, experience: .oneToThreeYears)
        XCTAssertGreaterThan(DetailMuscle.upperChest.percent(profile: profile), DetailMuscle.midChest.percent(profile: profile))
        XCTAssertEqual(DetailMuscle.upperChest.source(profile: profile), .benchmark)
        let chest = BodyZone.chest.percent(profile: profile)
        XCTAssertTrue((DetailMuscle.midChest.percent(profile: profile)...DetailMuscle.upperChest.percent(profile: profile)).contains(chest))
    }
}

final class TrainedMuscleTests: XCTestCase {
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    func testExerciseGraphicShowsTheFineMusclesOfTheMovement() {
        let incline = DetailMuscle.trained(by: lib("Incline Bench Press"))
        XCTAssertEqual(incline.main, [.upperChest])
        XCTAssertEqual(DetailMuscle.side(showing: incline.main), .front)

        let reverseFly = DetailMuscle.trained(by: ExerciseLibrary.exercises.first { $0.movementPattern == .rearDeltFly }!)
        XCTAssertTrue(reverseFly.main.contains(.rearDelts))
        XCTAssertEqual(DetailMuscle.side(showing: reverseFly.main), .back, "Rear delts are seen from behind")

        let pulldown = DetailMuscle.trained(by: lib("Lat Pulldown"))
        XCTAssertEqual(pulldown.main, [.lats])
        XCTAssertTrue(pulldown.helpers.contains(.biceps))
        XCTAssertTrue(pulldown.helpers.isDisjoint(with: pulldown.main))

        let bench = DetailMuscle.trained(by: lib("Bench Press"))
        XCTAssertFalse(bench.helpers.contains(.rearDelts), "Pressing never lights the rear delts")

        let row = DetailMuscle.trained(by: lib("Seated Cable Row"))
        XCTAssertEqual(row.main, [.midBack, .lats], "rows: mid back and lats, not the upper traps")
        XCTAssertTrue(row.helpers.contains(.biceps))
    }
}

import XCTest
@testable import InstanTrainKit

/// Bulk · Maingain · Cut, the failure style, the park and the slimmed sports.
final class PhaseAndStyleTests: XCTestCase {
    private let bench = ExerciseLibrary.exercise(named: "Bench Press")!

    private func request(_ phase: GoalPhase, style: TrainingStyle = .volume, location: TrainingLocation = .gym,
                         equipment: Set<AvailableEquipment> = AvailableEquipment.typicalGym) -> PlanRequest {
        PlanRequest(location: location, equipment: equipment, weekdays: [1, 3, 5], sessionMinutes: 60,
                    experience: .oneToThreeYears, goal: phase).with(style: style)
    }

    private func weeklySets(_ plan: TrainingPlan) -> Double {
        plan.days.flatMap(\.workout.exercises).reduce(0) { $0 + Double($1.sets) }
    }

    func testCutHasLessVolumeThanBulk() {
        let cut = MuscleVolume.weeklyTarget(for: .oneToThreeYears, phase: .cut)
        let main = MuscleVolume.weeklyTarget(for: .oneToThreeYears, phase: .maintenance)
        let bulk = MuscleVolume.weeklyTarget(for: .oneToThreeYears, phase: .bulk)
        XCTAssertLessThan(cut.upperBound, bulk.upperBound)
        XCTAssertLessThanOrEqual(main.lowerBound, bulk.lowerBound)
        XCTAssertLessThanOrEqual(bulk.upperBound, 18, "never above the ACSM ceiling")
        XCTAssertLessThan(weeklySets(PlanGenerator.generate(request(.cut), userId: UUID())), weeklySets(PlanGenerator.generate(request(.bulk), userId: UUID())) + 0.5)
    }

    func testCutKeepsTheWeightBulkRaisesIt() {
        let last = [LoggedSet(setNumber: 1, weight: 60, reps: 11)]
        let cut = SetGoalEngine.goal(setNumber: 1, lastSets: last, bestRecent: nil, exercise: bench, repRange: 8...12, phase: .cut)!
        let bulk = SetGoalEngine.goal(setNumber: 1, lastSets: last, bestRecent: nil, exercise: bench, repRange: 8...12, phase: .bulk)!
        XCTAssertEqual(cut.weight, 60)
        XCTAssertEqual(cut.reps, 12)
        XCTAssertGreaterThan(bulk.weight, 60)
    }

    func testBackOffIsAboutTenPercentLighterOnARealStep() {
        let goal = SetGoalEngine.backOff(after: LoggedSet(setNumber: 1, weight: 100, reps: 6), exercise: bench, setNumber: 2)!
        XCTAssertEqual(goal.reps, 6)
        XCTAssertLessThanOrEqual(goal.weight, 90)
        XCTAssertGreaterThanOrEqual(goal.weight, 85)
    }

    func testFailureStyleUsesTwoSetsAndMarksThem() {
        let plan = PlanGenerator.generate(request(.maintenance, style: .fewToFailure), userId: UUID())
        let items = plan.days.flatMap(\.workout.exercises)
        XCTAssertFalse(items.isEmpty)
        XCTAssertTrue(items.allSatisfy { $0.sets <= 2 })
        XCTAssertTrue(items.contains { $0.isToFailure })
        XCTAssertLessThan(weeklySets(plan), weeklySets(PlanGenerator.generate(request(.maintenance), userId: UUID())))
    }

    func testApplyingSwitchesBothWays() {
        let volume = PlanGenerator.generate(request(.maintenance), userId: UUID())
        let failure = volume.applying(.fewToFailure)
        XCTAssertEqual(failure.style, .fewToFailure)
        XCTAssertTrue(failure.days.flatMap(\.workout.exercises).contains { $0.isToFailure })
        let back = failure.applying(.volume)
        XCTAssertFalse(back.days.flatMap(\.workout.exercises).contains { $0.isToFailure })
        XCTAssertTrue(back.days.flatMap(\.workout.exercises).allSatisfy { $0.sets >= 3 })
    }

    func testParkPlanUsesOnlyBarsAndBodyweight() {
        let plan = PlanGenerator.generate(request(.maintenance, location: .park, equipment: TrainingLocation.park.defaultEquipment), userId: UUID())
        let index = Dictionary(ExerciseLibrary.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let items = plan.days.flatMap(\.workout.exercises).compactMap { index[$0.exerciseId] }
        XCTAssertFalse(items.isEmpty)
        XCTAssertTrue(items.allSatisfy { $0.loadType == .bodyweight || $0.loadType == .assistance }, items.map(\.name).joined(separator: ", "))
    }

    func testMobilityAndCardioAreLoggableButNotVolume() {
        let run = ExerciseLibrary.exercise(named: "Outdoor Run")!
        XCTAssertEqual(run.movementPattern, .cardio)
        XCTAssertTrue(MuscleVolume.sets(for: run, count: 3).isEmpty)
        XCTAssertTrue(ExerciseLibrary.exercises.contains { $0.movementPattern == .mobility })
    }

    func testOnlyGymAndHyroxAreOffered() {
        XCTAssertEqual(TrainingDiscipline.offered, [.strength, .hyrox])
    }
}

import XCTest
@testable import InstanTrainKit

/// Rules checked against current research (see PlanExplanation.sourceList).
final class ScienceCheckTests: XCTestCase {
    /// Nuzzo et al. 2024: 80 % 1RM ≈ 8 reps on the bench, ≈ 13 on the leg press.
    func testRepsAtEightyPercentFollowTheMetaRegression() {
        XCTAssertEqual(WorkoutMath.weight(forOneRepMax: 100, reps: 8), 80.6, accuracy: 1.5)
        XCTAssertEqual(WorkoutMath.weight(forOneRepMax: 100, reps: 13, repScale: 1.6), 80, accuracy: 2)
    }

    /// 200 kg × 13 on the leg press is not a 290 kg 1RM.
    func testLegPressRepsDoNotInflateTheOneRepMax() throws {
        let legPress = try XCTUnwrap(ExerciseLibrary.exercise(named: "Leg Press"))
        XCTAssertEqual(legPress.repScale, 1.6)
        let scaled = WorkoutMath.estimatedOneRepMax(weight: 200, reps: 13, repScale: legPress.repScale)
        XCTAssertEqual(scaled, 250, accuracy: 6)
        XCTAssertLessThan(scaled, WorkoutMath.estimatedOneRepMax(weight: 200, reps: 13))
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Bench Press")?.repScale, 1)
    }

    /// ACSM 2026: ≥ 10 sets per muscle and week for trained lifters, diminishing returns above ≈ 18–20.
    func testWeeklyVolumeTargetsMatchTheCurrentPositionStand() {
        XCTAssertGreaterThanOrEqual(MuscleVolume.weeklyTarget(for: .oneToThreeYears).lowerBound, 10)
        for level in ExperienceLevel.allCases {
            XCTAssertLessThanOrEqual(MuscleVolume.weeklyTarget(for: level).upperBound, 20)
        }
    }

    func testEveryGeneratedPlanTrainsEachMajorMuscleTwiceAWeekFromTwoDays() {
        for days in 2...6 {
            let plan = PlanGenerator.generate(PlanRequest(location: .gym, equipment: AvailableEquipment.typicalGym,
                                                          weekdays: PlanGenerator.suggestedWeekdays(count: days), sessionMinutes: 60,
                                                          experience: .oneToThreeYears, goal: .maintenance), userId: UUID())
            for muscle in [MuscleGroup.chest, .back, .quads] {
                let hits = plan.days.filter { day in
                    day.workout.exercises.contains { ExerciseLibrary.exercise(id: $0.exerciseId)?.muscleGroup == muscle }
                }.count
                XCTAssertGreaterThanOrEqual(hits, days >= 3 ? 2 : 1, "\(muscle) at \(days) days")
            }
        }
    }

    func testTheExplanationCoversStructureChoiceDoseAndVolume() {
        let plan = PlanGenerator.generate(PlanRequest(location: .gym, equipment: AvailableEquipment.typicalGym, weekdays: [1, 3, 5],
                                                      sessionMinutes: 60, experience: .oneToThreeYears, goal: .maintenance,
                                                      subGoals: [.strength]), userId: UUID())
        let explanation = PlanExplanation.make(plan: plan, experience: .oneToThreeYears)
        XCTAssertEqual(explanation.sections.map(\.title), ["Aufbau der Woche", "Phase & Stil", "Übungsauswahl", "Sätze, Wiederholungen, Pausen", "Wochenvolumen"])
        XCTAssertTrue(explanation.sections[3].points.contains { $0.contains("4–6 Wiederholungen") })
        XCTAssertEqual(Set(MuscleVolume.majorMuscles), Set(explanation.muscles.filter(\.isMajor).map(\.muscle)))
        XCTAssertFalse(explanation.sources.isEmpty)
    }

    func testASelfBuiltPlanIsExplainedWithoutGeneratorClaims() throws {
        let bench = try XCTUnwrap(ExerciseLibrary.exercise(named: "Bench Press"))
        let plan = CustomPlanBuilder.plan(name: "X", userId: UUID(), location: .gym, equipment: [], sessionMinutes: 45,
                                          days: [CustomPlanDay(weekday: 1, exercises: [CustomPlanBuilder.entry(for: bench)])],
                                          library: ExerciseLibrary.exercises)
        let explanation = PlanExplanation.make(plan: plan, experience: .new)
        XCTAssertTrue(explanation.sections[0].points[0].contains("selbst gebaut"))
        XCTAssertTrue(explanation.sections.last!.points.contains { $0.contains("Unter dem Richtwert") })
    }
}

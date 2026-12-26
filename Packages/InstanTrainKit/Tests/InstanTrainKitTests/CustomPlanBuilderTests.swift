import XCTest
@testable import InstanTrainKit

final class CustomPlanBuilderTests: XCTestCase {
    private let library = ExerciseLibrary.exercises
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    func testThePlanIsExactlyWhatTheUserBuilt() {
        let monday = CustomPlanDay(weekday: 1, title: "Push", exercises: [
            CustomPlanBuilder.entry(for: lib("Bench Press"), sets: 4),
            CustomPlanBuilder.entry(for: lib("Pec Deck")),
        ])
        let thursday = CustomPlanDay(weekday: 4, exercises: [CustomPlanBuilder.entry(for: lib("Squat")), CustomPlanBuilder.entry(for: lib("Leg Curl"))])
        let plan = CustomPlanBuilder.plan(name: "  ", userId: UUID(), location: .gym, equipment: TrainingLocation.gym.defaultEquipment,
                                          sessionMinutes: 60, days: [thursday, monday], library: library)
        XCTAssertEqual(plan.name, "Mein Plan")
        XCTAssertEqual(plan.days.map(\.weekday), [1, 4])
        XCTAssertEqual(plan.days[0].workout.title, "Push")
        XCTAssertEqual(plan.days[0].workout.exercises.map(\.exerciseId), [lib("Bench Press").id, lib("Pec Deck").id])
        XCTAssertEqual(plan.days[0].workout.exercises[0].sets, 4)
        XCTAssertFalse(plan.days[1].workout.title.isEmpty, "a title is derived when none was typed")
    }

    func testEmptyDaysAreNotSavedAndWeekdaysKeepTheirExercises() {
        let monday = CustomPlanDay(weekday: 1, exercises: [CustomPlanBuilder.entry(for: lib("Bench Press"))])
        let days = CustomPlanBuilder.days(for: [5, 1], keeping: [monday, CustomPlanDay(weekday: 3)])
        XCTAssertEqual(days.map(\.weekday), [1, 5])
        XCTAssertEqual(days[0].exercises.count, 1)
        XCTAssertFalse(CustomPlanBuilder.isComplete(days))
        let plan = CustomPlanBuilder.plan(name: "A", userId: UUID(), location: .home, equipment: [], sessionMinutes: 45,
                                          days: days, library: library)
        XCTAssertEqual(plan.days.map(\.weekday), [1])
    }

    func testEditingKeepsThePlanIdentity() {
        let original = CustomPlanBuilder.plan(name: "A", userId: UUID(), location: .gym, equipment: [], sessionMinutes: 60,
                                              days: [CustomPlanDay(weekday: 2, exercises: [CustomPlanBuilder.entry(for: lib("Deadlift"))])],
                                              library: library)
        var days = CustomPlanBuilder.days(from: original)
        days[0].exercises.append(CustomPlanBuilder.entry(for: lib("Lat Pulldown")))
        let edited = CustomPlanBuilder.plan(name: "A", userId: original.userId, location: .gym, equipment: [], sessionMinutes: 60,
                                            days: days, library: library, replacing: original)
        XCTAssertEqual(edited.id, original.id)
        XCTAssertEqual(edited.days[0].workout.exercises.count, 2)
    }

    func testSuggestedTitleUsesTheMostTrainedGroups() {
        let title = CustomPlanBuilder.suggestedTitle(for: [
            CustomPlanBuilder.entry(for: lib("Bench Press"), sets: 4),
            CustomPlanBuilder.entry(for: lib("Triceps Pushdown"), sets: 3),
            CustomPlanBuilder.entry(for: lib("Lateral Raise"), sets: 2),
        ], library: library)
        XCTAssertEqual(title, "\(MuscleGroup.chest.displayName) & \(MuscleGroup.triceps.displayName)")
    }

    func testTheLibraryIsLargeAndConsistent() {
        XCTAssertGreaterThanOrEqual(library.count, 130)
        XCTAssertEqual(Set(library.map(\.id)).count, library.count, "unique ids")
        XCTAssertEqual(Set(library.map(\.name)).count, library.count, "unique keys")
        for exercise in library {
            XCTAssertFalse(exercise.title.isEmpty)
            XCTAssertLessThanOrEqual(exercise.repRange.lowerBound, exercise.repRange.upperBound, exercise.name)
        }
        XCTAssertEqual(ExerciseCatalog().search("pulldown").first?.name, "Lat Pulldown")
        XCTAssertEqual(ExerciseCatalog().search("Butterfly").first?.name, "Pec Deck")
    }
}

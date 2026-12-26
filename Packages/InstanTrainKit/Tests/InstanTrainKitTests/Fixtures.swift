import Foundation
@testable import InstanTrainKit

enum Fixtures {
    static let bench = ExerciseLibrary.exercise(named: "Bench Press")!
    static let dbBench = ExerciseLibrary.exercise(named: "Dumbbell Bench Press")!
    static let machinePress = ExerciseLibrary.exercise(named: "Machine Chest Press")!
    static let latPulldown = ExerciseLibrary.exercise(named: "Lat Pulldown")!
    static let legPress = ExerciseLibrary.exercise(named: "Leg Press")!
    static let lateralRaise = ExerciseLibrary.exercise(named: "Lateral Raise")!
    static let assistedPullUp = ExerciseLibrary.exercise(named: "Assisted Pull-Up")!
    static let plank = ExerciseLibrary.exercise(named: "Plank")!

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(_ day: Int, month: Int = 11, hour: Int = 18) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    static func sets(_ values: [(Double, Int)], at date: Date = Fixtures.date(12)) -> [LoggedSet] {
        values.enumerated().map { LoggedSet(setNumber: $0.offset + 1, weight: $0.element.0, reps: $0.element.1, completedAt: date) }
    }

    static func performance(_ exercise: ExerciseDefinition, _ values: [(Double, Int)], day: Int, workoutId: UUID = UUID()) -> ExercisePerformance {
        ExercisePerformance(workoutId: workoutId, exerciseId: exercise.id, date: date(day), sets: sets(values, at: date(day)))
    }
}

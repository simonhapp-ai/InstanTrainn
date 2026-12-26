import Foundation

/// One training day the user puts together exercise by exercise.
public struct CustomPlanDay: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { weekday }
    public var weekday: Int
    /// Empty = a title is derived from the exercises ("Brust & Trizeps").
    public var title: String
    public var exercises: [PlannedExercise]

    public init(weekday: Int, title: String = "", exercises: [PlannedExercise] = []) {
        self.weekday = weekday
        self.title = title
        self.exercises = exercises
    }
}

/// Builds a plan exactly as the user put it together – no generator, nothing swapped or added.
/// Start weights still come from the strength profile when the workout starts (one strength source).
public enum CustomPlanBuilder {
    /// A new exercise in a self-built day: 3 sets in the exercise's usual rep range.
    public static func entry(for exercise: ExerciseDefinition, sets: Int = 3) -> PlannedExercise {
        let reps = exercise.repRange
        return PlannedExercise(exerciseId: exercise.id, sets: min(max(sets, 1), 10), repMin: reps.lowerBound, repMax: reps.upperBound)
    }

    /// The days for the chosen weekdays: kept where they exist, empty ones added, others dropped.
    public static func days(for weekdays: [Int], keeping existing: [CustomPlanDay]) -> [CustomPlanDay] {
        weekdays.sorted().map { weekday in existing.first { $0.weekday == weekday } ?? CustomPlanDay(weekday: weekday) }
    }

    /// The editable days of an existing plan (sport sessions without exercises start empty).
    public static func days(from plan: TrainingPlan) -> [CustomPlanDay] {
        plan.days.map { CustomPlanDay(weekday: $0.weekday, title: $0.workout.title, exercises: $0.workout.exercises) }
    }

    /// "Brust & Trizeps": the two muscle groups with the most sets, else "Training".
    public static func suggestedTitle(for exercises: [PlannedExercise], library: [ExerciseDefinition]) -> String {
        var sets: [MuscleGroup: Int] = [:]
        var order: [MuscleGroup] = []
        for planned in exercises {
            guard let exercise = library.first(where: { $0.id == planned.exerciseId }) else { continue }
            if sets[exercise.muscleGroup] == nil { order.append(exercise.muscleGroup) }
            sets[exercise.muscleGroup, default: 0] += planned.sets
        }
        let top = order.sorted { (sets[$0] ?? 0) > (sets[$1] ?? 0) }.prefix(2)
        return top.isEmpty ? "Training" : top.map(\.displayName).joined(separator: " & ")
    }

    /// Every chosen day has at least one exercise.
    public static func isComplete(_ days: [CustomPlanDay]) -> Bool {
        !days.isEmpty && days.allSatisfy { !$0.exercises.isEmpty }
    }

    public static func plan(
        name: String, userId: UUID, location: TrainingLocation, equipment: Set<AvailableEquipment>, sessionMinutes: Int,
        days: [CustomPlanDay], library: [ExerciseDefinition], replacing existing: TrainingPlan? = nil, now: Date = .now
    ) -> TrainingPlan {
        let planDays = days.filter { !$0.exercises.isEmpty }.map { day in
            let trimmed = day.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty ? suggestedTitle(for: day.exercises, library: library) : String(trimmed.prefix(40))
            return PlanDay(weekday: day.weekday, workout: PlannedWorkout(title: title, focus: .free, exercises: day.exercises))
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return TrainingPlan(
            id: existing?.id ?? UUID(), userId: userId, name: trimmedName.isEmpty ? "Mein Plan" : trimmedName,
            location: location, equipment: AvailableEquipment.allCases.filter(equipment.contains),
            sessionMinutes: sessionMinutes, subGoals: existing?.subGoals ?? [.muscle],
            preferredExerciseIds: Array(Set(planDays.flatMap { $0.workout.exercises.map(\.exerciseId) })).sorted { $0.uuidString < $1.uuidString },
            days: planDays, split: nil, disciplines: nil, weekOverrides: existing?.weekOverrides, isActive: true,
            startsOn: existing?.startsOn ?? now, createdAt: existing?.createdAt ?? now
        )
    }
}

public extension TrainingPlan {
    /// The plan's style: few sets to failure when every strength exercise is planned that way.
    var style: TrainingStyle {
        let exercises = days.flatMap(\.workout.exercises)
        return !exercises.isEmpty && exercises.allSatisfy(\.isToFailure) ? .fewToFailure : .volume
    }

    /// Switches every strength exercise to a style: few to failure = 2 sets (top + back-off), longer
    /// rest for compounds; back to volume = 3 sets (the generator's usual count).
    func applying(_ style: TrainingStyle, library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> TrainingPlan {
        var plan = self
        let index = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for dayIndex in plan.days.indices {
            for i in plan.days[dayIndex].workout.exercises.indices {
                var item = plan.days[dayIndex].workout.exercises[i]
                let exercise = index[item.exerciseId]
                guard exercise?.usesWeight == true || exercise == nil else { continue }
                switch style {
                case .fewToFailure:
                    item.toFailure = true
                    item.sets = 2
                    if exercise?.isCompound == true { item.restSeconds = max(item.restSeconds ?? 0, 180) }
                case .volume:
                    item.toFailure = nil
                    if item.sets < 3 { item.sets = 3 }
                }
                plan.days[dayIndex].workout.exercises[i] = item
            }
        }
        return plan
    }

    /// Put together by the user ("Selbst bauen"): never regenerated behind their back.
    var isSelfBuilt: Bool { !days.isEmpty && days.allSatisfy { $0.workout.focus == .free && $0.workout.blocks == nil } }
}

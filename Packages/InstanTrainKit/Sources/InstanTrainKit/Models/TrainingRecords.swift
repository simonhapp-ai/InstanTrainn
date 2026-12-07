import Foundation

// These value types are the app's domain model *and* the wire format for
// Supabase. Coding keys match the Postgres column names in supabase/migrations.

public enum WeightUnit: String, Codable, CaseIterable, Sendable, Hashable {
    case kg, lb

    public static let poundsPerKilogram = 2.204_622_621_8

    public func fromKilograms(_ kg: Double) -> Double {
        self == .kg ? kg : kg * Self.poundsPerKilogram
    }

    public func toKilograms(_ value: Double) -> Double {
        self == .kg ? value : value / Self.poundsPerKilogram
    }

    public var symbol: String { rawValue }
}

/// The one setting that shapes weights, reps and sets: bulk, maingain or cut (a slider, in this order).
/// Food belongs to InstanTrack – here the phase only changes how hard the plan pushes.
public enum GoalPhase: String, Codable, CaseIterable, Sendable, Hashable {
    case bulk, cut, maintenance

    /// Slider order: Bulk · Maingain · Cut.
    public static let sliderOrder: [GoalPhase] = [.bulk, .maintenance, .cut]

    public var displayName: String {
        switch self {
        case .bulk: "Bulk"
        case .cut: "Cut"
        case .maintenance: "Maingain"
        }
    }

    public var detail: String {
        switch self {
        case .bulk: "Muskeln und Kraft aufbauen – mit Kalorienüberschuss"
        case .cut: "Fett verlieren, Muskeln und Kraft halten"
        case .maintenance: "Bei gleichem Körpergewicht stärker werden"
        }
    }

    /// "Das heißt für dich: …" – what the plan does differently.
    public var planText: String {
        switch self {
        case .bulk: "Mehr Sätze pro Woche, und sobald du kurz vor dem oberen Wiederholungsziel bist, geht das Gewicht hoch."
        case .cut: "Weniger Sätze, schwere Gewichte bleiben. Ziel ist, dein Gewicht zu halten – Steigerung nur über Wiederholungen."
        case .maintenance: "Mittleres Volumen. Erst Wiederholungen sammeln, dann Gewicht erhöhen – nicht jedes Training muss schwerer sein."
        }
    }

    public var symbol: String {
        switch self {
        case .bulk: "arrow.up.right"
        case .cut: "scissors"
        case .maintenance: "equal"
        }
    }
}

public struct UserProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var email: String?
    public var displayName: String?
    public var units: WeightUnit
    public var goalPhase: GoalPhase
    public var goalPhaseStartedAt: Date?
    public var calorieTarget: Int?
    public var proteinTarget: Int?
    /// End of the current program (e.g. a 12-week cut).
    public var goalEndDate: Date?
    public var sex: Sex?
    public var birthYear: Int?
    public var heightCm: Double?
    /// The weight the user wants to reach – calories and macros are derived from it.
    public var targetWeightKg: Double?
    public var experience: ExperienceLevel?
    public var injuries: [Injury]?
    public var subGoals: [SubGoal]?
    public var strengthBenchmarks: [StrengthBenchmark]?
    public var endurance: EnduranceBenchmarks?
    /// The sports the user trains, most important first (nil = not asked yet → strength).
    public var disciplines: [TrainingDiscipline]?
    public var onboardingCompletedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID, email: String? = nil, displayName: String? = nil, units: WeightUnit = .kg,
        goalPhase: GoalPhase = .maintenance, goalPhaseStartedAt: Date? = nil,
        calorieTarget: Int? = nil, proteinTarget: Int? = nil,
        createdAt: Date = .now, updatedAt: Date = .now
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.units = units
        self.goalPhase = goalPhase
        self.goalPhaseStartedAt = goalPhaseStartedAt
        self.calorieTarget = calorieTarget
        self.proteinTarget = proteinTarget
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func age(now: Date = .now, calendar: Calendar = .current) -> Int? {
        birthYear.map { calendar.component(.year, from: now) - $0 }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, email, units, sex, experience, injuries, endurance, disciplines
        case displayName = "display_name"
        case goalPhase = "goal_phase"
        case goalPhaseStartedAt = "goal_phase_started_at"
        case calorieTarget = "calorie_target"
        case proteinTarget = "protein_target"
        case goalEndDate = "goal_end_date"
        case birthYear = "birth_year"
        case heightCm = "height_cm"
        case targetWeightKg = "target_weight_kg"
        case subGoals = "sub_goals"
        case strengthBenchmarks = "strength_benchmarks"
        case onboardingCompletedAt = "onboarding_completed_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

public struct WorkoutSession: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var durationSeconds: Int?
    public var pausedAt: Date?
    public var pausedSeconds: Int
    public var focus: WorkoutFocus
    public var notes: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, startedAt: Date, endedAt: Date? = nil, durationSeconds: Int? = nil,
        pausedAt: Date? = nil, pausedSeconds: Int = 0, focus: WorkoutFocus, notes: String? = nil,
        createdAt: Date? = nil, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.pausedAt = pausedAt
        self.pausedSeconds = pausedSeconds
        self.focus = focus
        self.notes = notes
        self.createdAt = createdAt ?? startedAt
        self.updatedAt = updatedAt ?? startedAt
        self.deletedAt = deletedAt
    }

    public var isActive: Bool { endedAt == nil && deletedAt == nil }

    /// Active training time, excluding pauses.
    public func elapsed(at date: Date = .now) -> TimeInterval {
        let end = endedAt ?? pausedAt ?? date
        return max(0, end.timeIntervalSince(startedAt) - TimeInterval(pausedSeconds))
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, focus, notes
        case userId = "user_id"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case durationSeconds = "duration_seconds"
        case pausedAt = "paused_at"
        case pausedSeconds = "paused_seconds"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

/// One exercise inside a workout.
public struct WorkoutExerciseEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var workoutId: UUID
    /// Set for system-library exercises.
    public var exerciseId: UUID?
    /// Set for user-created exercises.
    public var customExerciseId: UUID?
    public var position: Int
    /// The exercise the user switched away from, if this entry came from a switch.
    public var sourceExerciseId: UUID?
    public var conversionUsed: Bool
    public var conversionFactor: Double?
    public var plannedSets: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, workoutId: UUID, exercise: ExerciseDefinition, position: Int,
        sourceExerciseId: UUID? = nil, conversionUsed: Bool = false, conversionFactor: Double? = nil,
        plannedSets: Int = 3, createdAt: Date = .now, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.workoutId = workoutId
        self.exerciseId = exercise.isSystem ? exercise.id : nil
        self.customExerciseId = exercise.isSystem ? nil : exercise.id
        self.position = position
        self.sourceExerciseId = sourceExerciseId
        self.conversionUsed = conversionUsed
        self.conversionFactor = conversionFactor
        self.plannedSets = plannedSets
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    /// The id of the exercise regardless of whether it is a system or custom exercise.
    public var resolvedExerciseId: UUID { exerciseId ?? customExerciseId ?? id }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, position
        case userId = "user_id"
        case workoutId = "workout_id"
        case exerciseId = "exercise_id"
        case customExerciseId = "custom_exercise_id"
        case sourceExerciseId = "source_exercise_id"
        case conversionUsed = "conversion_used"
        case conversionFactor = "conversion_factor"
        case plannedSets = "planned_sets"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

public struct SetLog: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var workoutExerciseId: UUID
    public var setNumber: Int
    /// Kilograms, as logged (per hand for dumbbells).
    public var weight: Double
    /// Repetitions, or seconds for duration exercises.
    public var reps: Int
    public var rir: Int?
    public var completed: Bool
    public var performedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, workoutExerciseId: UUID, setNumber: Int, weight: Double, reps: Int,
        rir: Int? = nil, completed: Bool = true, performedAt: Date = .now,
        createdAt: Date? = nil, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.workoutExerciseId = workoutExerciseId
        self.setNumber = setNumber
        self.weight = weight
        self.reps = reps
        self.rir = rir
        self.completed = completed
        self.performedAt = performedAt
        self.createdAt = createdAt ?? performedAt
        self.updatedAt = updatedAt ?? performedAt
        self.deletedAt = deletedAt
    }

    public var asLoggedSet: LoggedSet {
        LoggedSet(setNumber: setNumber, weight: weight, reps: reps, rir: rir, completedAt: performedAt)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, weight, reps, rir, completed
        case userId = "user_id"
        case workoutExerciseId = "workout_exercise_id"
        case setNumber = "set_number"
        case performedAt = "performed_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

public struct CustomExercise: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var name: String
    public var muscleGroup: MuscleGroup
    public var movementPattern: MovementPattern
    public var equipment: Equipment
    public var conversionGroup: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, name: String, muscleGroup: MuscleGroup,
        movementPattern: MovementPattern = .other, equipment: Equipment, conversionGroup: String? = nil,
        createdAt: Date = .now, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.name = name
        self.muscleGroup = muscleGroup
        self.movementPattern = movementPattern
        self.equipment = equipment
        self.conversionGroup = conversionGroup
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    public var definition: ExerciseDefinition {
        .custom(id: id, name: name, muscleGroup: muscleGroup, equipment: equipment,
                movementPattern: movementPattern, conversionGroup: conversionGroup)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, equipment
        case userId = "user_id"
        case muscleGroup = "muscle_group"
        case movementPattern = "movement_pattern"
        case conversionGroup = "conversion_group"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

public struct BodyWeightEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var weightKg: Double
    public var measuredAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, weightKg: Double, measuredAt: Date,
        createdAt: Date? = nil, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.weightKg = weightKg
        self.measuredAt = measuredAt
        self.createdAt = createdAt ?? measuredAt
        self.updatedAt = updatedAt ?? measuredAt
        self.deletedAt = deletedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case userId = "user_id"
        case weightKg = "weight_kg"
        case measuredAt = "measured_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

/// A learned, per-user correction of a conversion factor.
public struct ConversionPreference: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var sourceExercise: UUID
    public var targetExercise: UUID
    public var personalFactor: Double
    public var sampleCount: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID, userId: UUID, sourceExercise: UUID, targetExercise: UUID, personalFactor: Double,
        sampleCount: Int, createdAt: Date = .now, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.sourceExercise = sourceExercise
        self.targetExercise = targetExercise
        self.personalFactor = personalFactor
        self.sampleCount = sampleCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case userId = "user_id"
        case sourceExercise = "source_exercise"
        case targetExercise = "target_exercise"
        case personalFactor = "personal_factor"
        case sampleCount = "sample_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

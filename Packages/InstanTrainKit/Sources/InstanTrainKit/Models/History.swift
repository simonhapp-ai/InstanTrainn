import Foundation

/// A completed set as used by the history and progression engines.
public struct LoggedSet: Codable, Hashable, Sendable {
    public var setNumber: Int
    /// Kilograms as logged (per hand for dumbbells).
    public var weight: Double
    public var reps: Int
    public var rir: Int?
    public var completedAt: Date

    public init(setNumber: Int, weight: Double, reps: Int, rir: Int? = nil, completedAt: Date = .now) {
        self.setNumber = setNumber
        self.weight = weight
        self.reps = reps
        self.rir = rir
        self.completedAt = completedAt
    }

    public var estimatedOneRepMax: Double { WorkoutMath.estimatedOneRepMax(weight: weight, reps: reps) }
    public var volume: Double { weight * Double(reps) }
}

/// Everything a user did for one exercise in one workout.
public struct ExercisePerformance: Hashable, Sendable, Identifiable {
    public var id: UUID { workoutExerciseId }
    public var workoutId: UUID
    public var workoutExerciseId: UUID
    public var exerciseId: UUID
    public var date: Date
    public var sets: [LoggedSet]

    public init(workoutId: UUID, workoutExerciseId: UUID = UUID(), exerciseId: UUID, date: Date, sets: [LoggedSet]) {
        self.workoutId = workoutId
        self.workoutExerciseId = workoutExerciseId
        self.exerciseId = exerciseId
        self.date = date
        self.sets = sets.sorted { $0.setNumber < $1.setNumber }
    }

    /// Heaviest set; ties are broken by more reps, then by earlier set number.
    public var topSet: LoggedSet? {
        sets.max { lhs, rhs in
            if lhs.weight != rhs.weight { return lhs.weight < rhs.weight }
            if lhs.reps != rhs.reps { return lhs.reps < rhs.reps }
            return lhs.setNumber > rhs.setNumber
        }
    }
}

public struct ExerciseUsage: Hashable, Sendable {
    public var sessionCount: Int
    public var lastUsed: Date

    public init(sessionCount: Int, lastUsed: Date) {
        self.sessionCount = sessionCount
        self.lastUsed = lastUsed
    }
}

public struct PersonalBests: Hashable, Sendable {
    /// Highest weight lifted for at least one rep.
    public var heaviestSet: LoggedSet?
    /// Set with the highest estimated 1RM (Epley). Kept separate from the heaviest set on purpose.
    public var bestEstimatedOneRepMax: LoggedSet?

    public var estimatedOneRepMax: Double? { bestEstimatedOneRepMax?.estimatedOneRepMax }
}

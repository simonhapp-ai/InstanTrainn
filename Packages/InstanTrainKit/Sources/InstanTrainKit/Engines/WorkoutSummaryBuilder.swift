import Foundation

public struct ExerciseProgressLine: Hashable, Sendable, Identifiable {
    public var id: UUID { exerciseId }
    public var exerciseId: UUID
    public var exerciseName: String
    public var topSet: String
    public var delta: ProgressDelta?
    public var nextTime: String?
}

public struct WorkoutSummary: Hashable, Sendable {
    public var workoutId: UUID
    public var focus: WorkoutFocus
    public var duration: TimeInterval
    public var exerciseCount: Int
    public var setCount: Int
    public var totalReps: Int
    /// kg (total load moved, see WorkoutMath).
    public var volume: Double
    public var lines: [ExerciseProgressLine]

    public var improvements: [ExerciseProgressLine] { lines.filter { $0.delta?.isImprovement == true } }
}

public enum WorkoutSummaryBuilder {
    /// - Parameters:
    ///   - performed: what was done in this workout, in workout order.
    ///   - history: all earlier performances (used for "vs. last time").
    public static func build(
        session: WorkoutSession,
        performed: [(exercise: ExerciseDefinition, performance: ExercisePerformance)],
        history: [ExercisePerformance],
        unit: WeightUnit = .kg,
        now: Date = .now
    ) -> WorkoutSummary {
        let withSets = performed.filter { !$0.performance.sets.isEmpty }
        let allSets = withSets.flatMap(\.performance.sets)
        let volume = withSets.reduce(0) { $0 + WorkoutMath.calculateVolume($1.performance.sets, loadType: $1.exercise.loadType) }

        let lines = withSets.map { item -> ExerciseProgressLine in
            let previous = HistoryEngine.lastPerformance(
                for: item.exercise.id, in: history, excludingWorkout: session.id, before: session.startedAt
            )
            let delta = HistoryEngine.progressDescription(today: item.performance, previous: previous, unit: unit)
            let next = ProgressionEngine.suggestNextWeight(lastSets: item.performance.sets, exercise: item.exercise)
            return ExerciseProgressLine(
                exerciseId: item.exercise.id,
                exerciseName: item.exercise.title,
                topSet: item.performance.topSet.map { SetFormatter.set($0, exercise: item.exercise, unit: unit) } ?? "",
                delta: delta,
                nextTime: next?.text(unit: unit, exercise: item.exercise)
            )
        }

        return WorkoutSummary(
            workoutId: session.id,
            focus: session.focus,
            duration: session.elapsed(at: session.endedAt ?? now),
            exerciseCount: withSets.count,
            setCount: allSets.count,
            totalReps: WorkoutMath.totalReps(allSets),
            volume: volume,
            lines: lines
        )
    }
}

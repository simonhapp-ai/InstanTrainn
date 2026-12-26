import Foundation

/// Answers "what did I do last time?" from a flat list of performances.
public enum HistoryEngine {
    /// The most recent performance of an exercise that has at least one set.
    /// - Parameters:
    ///   - excludingWorkout: usually the active workout, so today's sets don't replace "last time".
    ///   - before: only consider performances strictly before this date.
    public static func lastPerformance(
        for exerciseId: UUID,
        in performances: [ExercisePerformance],
        excludingWorkout: UUID? = nil,
        before: Date? = nil
    ) -> ExercisePerformance? {
        performances
            .filter { performance in
                performance.exerciseId == exerciseId
                    && !performance.sets.isEmpty
                    && performance.workoutId != excludingWorkout
                    && (before.map { performance.date < $0 } ?? true)
            }
            .max { $0.date < $1.date }
    }

    /// All performances of an exercise, newest first.
    public static func history(for exerciseId: UUID, in performances: [ExercisePerformance]) -> [ExercisePerformance] {
        performances
            .filter { $0.exerciseId == exerciseId && !$0.sets.isEmpty }
            .sorted { $0.date > $1.date }
    }

    /// Best set (highest estimated 1RM, ties → heavier weight) across the most recent sessions.
    public static func bestRecentSet(
        for exerciseId: UUID,
        in performances: [ExercisePerformance],
        sessionLimit: Int = 6,
        excludingWorkout: UUID? = nil
    ) -> LoggedSet? {
        let recent = history(for: exerciseId, in: performances)
            .filter { $0.workoutId != excludingWorkout }
            .prefix(sessionLimit)
        return recent.flatMap(\.sets).max { lhs, rhs in
            let l = lhs.estimatedOneRepMax, r = rhs.estimatedOneRepMax
            if abs(l - r) > 0.0001 { return l < r }
            return lhs.weight < rhs.weight
        }
    }

    public static func personalBests(for exerciseId: UUID, in performances: [ExercisePerformance]) -> PersonalBests {
        let sets = history(for: exerciseId, in: performances).flatMap(\.sets).filter { $0.reps >= 1 }
        let heaviest = sets.max { lhs, rhs in
            lhs.weight != rhs.weight ? lhs.weight < rhs.weight : lhs.reps < rhs.reps
        }
        let bestE1RM = sets.max { $0.estimatedOneRepMax < $1.estimatedOneRepMax }
        return PersonalBests(heaviestSet: heaviest, bestEstimatedOneRepMax: bestE1RM)
    }

    /// How often and how recently each exercise was trained (one count per workout).
    public static func usageStats(_ performances: [ExercisePerformance]) -> [UUID: ExerciseUsage] {
        var result: [UUID: ExerciseUsage] = [:]
        var seen = Set<String>()
        for performance in performances where !performance.sets.isEmpty {
            let key = "\(performance.exerciseId)-\(performance.workoutId)"
            guard seen.insert(key).inserted else { continue }
            if var usage = result[performance.exerciseId] {
                usage.sessionCount += 1
                usage.lastUsed = max(usage.lastUsed, performance.date)
                result[performance.exerciseId] = usage
            } else {
                result[performance.exerciseId] = ExerciseUsage(sessionCount: 1, lastUsed: performance.date)
            }
        }
        return result
    }

    /// Compares today's top set with the previous one, e.g. "+2.5 kg" or "+1 rep".
    public static func progressDescription(
        today: ExercisePerformance,
        previous: ExercisePerformance?,
        unit: WeightUnit = .kg
    ) -> ProgressDelta? {
        guard let todayTop = today.topSet, let previousTop = previous?.topSet else { return nil }
        let weightDelta = todayTop.weight - previousTop.weight
        if abs(weightDelta) >= 0.01 {
            return .weight(weightDelta)
        }
        let repDelta = todayTop.reps - previousTop.reps
        if repDelta != 0 { return .reps(repDelta) }
        return .same
    }
}

public enum ProgressDelta: Hashable, Sendable {
    case weight(Double)
    case reps(Int)
    case same

    public var isImprovement: Bool {
        switch self {
        case .weight(let value): value > 0
        case .reps(let value): value > 0
        case .same: false
        }
    }

    public func text(unit: WeightUnit = .kg) -> String {
        switch self {
        case .weight(let kg):
            let sign = kg > 0 ? "+" : "−"
            return "\(sign)\(SetFormatter.weight(abs(kg), unit: unit)) \(unit.symbol)"
        case .reps(let reps):
            let sign = reps > 0 ? "+" : "−"
            return "\(sign)\(abs(reps)) Wdh."
        case .same:
            return "Wie letztes Mal"
        }
    }
}

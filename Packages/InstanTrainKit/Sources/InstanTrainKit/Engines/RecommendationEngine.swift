import Foundation

/// Deterministic exercise ranking. No AI involved.
///
/// Priority (highest first): personal history (frequency), recency,
/// muscle-group priority of the focus, compound lifts, library order.
/// A light diversity pass avoids suggesting five chest presses in a row.
public enum RecommendationEngine {
    public struct Weights: Sendable {
        public var perSession: Double = 6
        public var maxSessionsCounted: Int = 15
        public var recencyMax: Double = 25
        public var recencyWindowDays: Double = 21
        public var muscleRankStep: Double = 4
        public var compound: Double = 8
        public var sameMusclePenalty: Double = 7
        public var samePatternPenalty: Double = 12

        public init() {}
    }

    public static func score(
        _ exercise: ExerciseDefinition,
        focus: WorkoutFocus,
        usage: ExerciseUsage?,
        libraryIndex: Int,
        now: Date,
        weights: Weights = Weights()
    ) -> Double {
        var score = 0.0
        if let usage {
            score += Double(min(usage.sessionCount, weights.maxSessionsCounted)) * weights.perSession
            let days = max(0, now.timeIntervalSince(usage.lastUsed) / 86_400)
            score += max(0, 1 - days / weights.recencyWindowDays) * weights.recencyMax
        }
        let groups = focus.muscleGroups
        if let rank = groups.firstIndex(of: exercise.muscleGroup) {
            score += Double(groups.count - rank) * weights.muscleRankStep
        }
        if exercise.isCompound { score += weights.compound }
        score -= Double(libraryIndex) * 0.01 // stable tie-break by library order
        return score
    }

    public static func rankExercises(
        for focus: WorkoutFocus,
        library: [ExerciseDefinition],
        usage: [UUID: ExerciseUsage],
        excluding excluded: Set<UUID> = [],
        now: Date = .now,
        diversify: Bool = true,
        weights: Weights = Weights()
    ) -> [ExerciseDefinition] {
        let candidates = library.enumerated()
            .filter { $0.element.isSelectable && focus.includes($0.element) && !excluded.contains($0.element.id) }
            .map { (exercise: $0.element, score: score($0.element, focus: focus, usage: usage[$0.element.id],
                                                        libraryIndex: $0.offset, now: now, weights: weights)) }

        guard diversify else {
            return candidates.sorted(by: Self.ordered).map(\.exercise)
        }

        // Greedy diversity pass: each pick penalises remaining exercises with the same
        // muscle group / movement pattern. Personal favourites still win because their
        // history bonus is much larger than the penalty.
        var remaining = candidates
        var result: [ExerciseDefinition] = []
        var muscleCounts: [MuscleGroup: Int] = [:]
        var patternCounts: [MovementPattern: Int] = [:]
        while !remaining.isEmpty {
            let adjusted = remaining.map { item -> (exercise: ExerciseDefinition, score: Double) in
                let penalty = Double(muscleCounts[item.exercise.muscleGroup, default: 0]) * weights.sameMusclePenalty
                    + Double(patternCounts[item.exercise.movementPattern, default: 0]) * weights.samePatternPenalty
                let hasHistory = usage[item.exercise.id] != nil
                return (item.exercise, item.score - (hasHistory ? penalty * 0.3 : penalty))
            }
            guard let best = adjusted.sorted(by: Self.ordered).first else { break }
            result.append(best.exercise)
            muscleCounts[best.exercise.muscleGroup, default: 0] += 1
            patternCounts[best.exercise.movementPattern, default: 0] += 1
            remaining.removeAll { $0.exercise.id == best.exercise.id }
        }
        return result
    }

    /// Alternatives for switching: same conversion group, then same movement pattern,
    /// then same muscle group. Exercises the user knows come first within each tier.
    public static func alternatives(
        for exercise: ExerciseDefinition,
        library: [ExerciseDefinition],
        usage: [UUID: ExerciseUsage],
        limit: Int = 8
    ) -> [ExerciseDefinition] {
        func tier(_ candidate: ExerciseDefinition) -> Int? {
            if let group = exercise.conversionGroup, candidate.conversionGroup == group { return 0 }
            if candidate.movementPattern == exercise.movementPattern, exercise.movementPattern != .other { return 1 }
            if candidate.muscleGroup == exercise.muscleGroup { return 2 }
            return nil
        }
        return library
            .filter { $0.id != exercise.id && $0.isSelectable }
            .compactMap { candidate in tier(candidate).map { (candidate, $0) } }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                let l = usage[lhs.0.id]?.sessionCount ?? 0, r = usage[rhs.0.id]?.sessionCount ?? 0
                if l != r { return l > r }
                return lhs.0.name < rhs.0.name
            }
            .prefix(limit)
            .map(\.0)
    }

    private static func ordered(
        _ lhs: (exercise: ExerciseDefinition, score: Double),
        _ rhs: (exercise: ExerciseDefinition, score: Double)
    ) -> Bool {
        if abs(lhs.score - rhs.score) > 0.000_1 { return lhs.score > rhs.score }
        return lhs.exercise.name < rhs.exercise.name
    }
}

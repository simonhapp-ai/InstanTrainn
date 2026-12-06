import Foundation

/// Effective weekly sets per muscle – the unit the training plan and the body map share.
///
/// A set counts fully for the exercise's primary muscle and half for each secondary muscle
/// (bench press: 1 chest, 0.5 triceps, 0.5 shoulders). Counting secondaries fully would
/// double-count compound lifts and make the week look bigger than it is.
public enum MuscleVolume {
    public static let secondaryWeight = 0.5

    public static func sets(for exercise: ExerciseDefinition, count: Int) -> [MuscleGroup: Double] {
        guard count > 0 else { return [:] }
        var result: [MuscleGroup: Double] = [exercise.muscleGroup: Double(count)]
        for muscle in exercise.secondaryMuscles where muscle != exercise.muscleGroup {
            result[muscle, default: 0] += Double(count) * secondaryWeight
        }
        return result
    }

    public static func total(_ items: [(exercise: ExerciseDefinition, sets: Int)]) -> [MuscleGroup: Double] {
        items.reduce(into: [:]) { result, item in
            for (muscle, value) in sets(for: item.exercise, count: item.sets) { result[muscle, default: 0] += value }
        }
    }

    /// Weekly effective sets per muscle that build muscle without junk volume
    /// (roughly 8–16 hard sets; beginners respond to less, advanced lifters need more).
    public static func weeklyTarget(for experience: ExperienceLevel) -> ClosedRange<Double> {
        switch experience {
        // ACSM 2026 position stand: ≥ 10 sets per muscle and week for hypertrophy, diminishing
        // returns above ≈ 18–20 (fractional counting, Pelland et al. 2024). Beginners grow on less.
        case .new: 6...10
        case .underOneYear: 8...12
        case .oneToThreeYears: 10...16
        case .moreThanThreeYears: 12...18
        }
    }

    /// Muscles a balanced plan must cover. Calves, arms and core get their volume mostly from
    /// compounds and a little direct work, so they are only capped, never filled up.
    public static let majorMuscles: [MuscleGroup] = [.chest, .back, .shoulders, .quads, .hamstrings, .glutes]
}

import Foundation

/// Plain workout arithmetic. Definitions:
/// - Set volume = logged weight × reps (× 2 for per-hand loads, i.e. total load moved).
/// - Workout / exercise volume = sum of set volumes.
/// - Estimated 1RM = Brzycki up to 10 reps, Epley from 11 reps (both give 1.33 × weight at 10,
///   so the curve is continuous). Reps above 15 count as 15: very long sets say little about
///   maximal strength, so the estimate stays conservative. Always an estimate.
public enum WorkoutMath {
    public static func calculateVolume(_ sets: [LoggedSet], loadType: LoadType = .total) -> Double {
        let multiplier = loadType == .perHand ? 2.0 : 1.0
        return sets.reduce(0) { $0 + $1.weight * Double($1.reps) * multiplier }
    }

    /// Reps above this count as this many for 1RM estimates.
    public static let maxRepsForEstimate = 15

    public static func estimatedOneRepMax(weight: Double, reps: Int) -> Double {
        estimatedOneRepMax(weight: weight, reps: reps, repScale: 1)
    }

    /// `repScale` > 1: the exercise allows more reps at the same %1RM (leg press ≈ 1.6 – Nuzzo et al.
    /// 2024: 13 instead of 8 reps at 80 %), so its reps count as fewer "bench-like" reps.
    public static func estimatedOneRepMax(weight: Double, reps: Int, repScale: Double) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        if reps == 1 { return weight }
        let r = max(1, Double(min(reps, maxRepsForEstimate)) / max(1, repScale))
        return r <= 10 ? weight * 36 / (37 - r) : weight * (1 + r / 30)
    }

    /// The inverse: the weight that matches `oneRepMax` for `reps` reps (same hybrid formula).
    public static func weight(forOneRepMax oneRepMax: Double, reps: Int) -> Double {
        weight(forOneRepMax: oneRepMax, reps: reps, repScale: 1)
    }

    public static func weight(forOneRepMax oneRepMax: Double, reps: Int, repScale: Double) -> Double {
        guard oneRepMax > 0, reps > 0 else { return 0 }
        if reps == 1 { return oneRepMax }
        let r = max(1, Double(reps) / max(1, repScale))
        return r <= 10 ? oneRepMax * (37 - r) / 36 : oneRepMax / (1 + r / 30)
    }

    public static func totalReps(_ sets: [LoggedSet]) -> Int {
        sets.reduce(0) { $0 + $1.reps }
    }

    /// Rounds down to the nearest multiple of `step` (conservative starting weights).
    public static func roundDown(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        let rounded = (value / step + 1e-9).rounded(.down) * step
        return (rounded * 1000).rounded() / 1000
    }

    /// Rounds to the nearest multiple of `step`.
    /// Rounds down to a real step, but a value less than a quarter step below the next step counts
    /// as that step (3,9 kg → 4 kg dumbbell; 61 kg → 60 kg; 59,9 kg → 60 kg).
    public static func roundDownToStep(_ value: Double, step: Double) -> Double {
        guard step > 0, value > 0 else { return max(0, value) }
        let up = (value / step).rounded(.up) * step
        return up - value <= step * 0.25 ? (up * 1000).rounded() / 1000 : roundDown(value, step: step)
    }

    public static func roundNearest(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        let rounded = (value / step).rounded() * step
        return (rounded * 1000).rounded() / 1000
    }
}

/// Compact, user-facing description of a set such as "82.5 × 10".
public enum SetFormatter {
    public static func weight(_ kg: Double, unit: WeightUnit = .kg) -> String {
        let value = unit.fromKilograms(kg)
        let rounded = unit == .kg ? (value * 100).rounded() / 100 : (value * 2).rounded() / 2
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        // The UI is German: decimal comma ("82,5"). All input parsers accept both.
        return text.replacingOccurrences(of: ".", with: ",")
    }

    public static func set(_ set: LoggedSet, exercise: ExerciseDefinition? = nil, unit: WeightUnit = .kg) -> String {
        let reps = exercise?.unitType == .duration ? "\(set.reps) s" : "\(set.reps)"
        if let exercise, !exercise.usesWeight || (exercise.loadType == .bodyweight && set.weight == 0) {
            return exercise.unitType == .duration ? reps : "\(set.reps) Wdh."
        }
        return "\(weight(set.weight, unit: unit)) × \(reps)"
    }
}

import Foundation

public struct ProgressionSuggestion: Hashable, Sendable {
    public enum Reason: String, Hashable, Sendable {
        /// Every working set reached the top of the range → next weight step, back to the bottom.
        case increaseWeight
        /// Inside the range → same weight, one more rep.
        case addRep
        /// Clearly below the range → a bit lighter to get back into it.
        case reduceWeight
        /// Assisted exercise → less assistance.
        case reduceAssistance
        /// Duration exercise → a few more seconds.
        case addTime
    }

    public var weight: Double
    public var reps: Int
    public var repRange: ClosedRange<Int>
    public var reason: Reason
    /// Weight change compared to last time (kg, positive = heavier).
    public var weightChange: Double

    public init(weight: Double, reps: Int, repRange: ClosedRange<Int>, reason: Reason, weightChange: Double = 0) {
        self.weight = weight
        self.reps = reps
        self.repRange = repRange
        self.reason = reason
        self.weightChange = weightChange
    }

    public func text(unit: WeightUnit = .kg, exercise: ExerciseDefinition? = nil) -> String {
        if exercise?.unitType == .duration { return "\(reps) s" }
        let range = repRange.lowerBound == repRange.upperBound
            ? "\(repRange.upperBound)" : "\(repRange.lowerBound)–\(repRange.upperBound)"
        if let exercise, exercise.loadType == .bodyweight, weight == 0 { return "\(range) Wdh." }
        return "\(SetFormatter.weight(weight, unit: unit)) × \(range)"
    }

    /// One short German line that explains the suggestion.
    public func reasonText(unit: WeightUnit = .kg) -> String {
        let change = SetFormatter.weight(abs(weightChange), unit: unit) + " " + unit.symbol
        switch reason {
        case .increaseWeight: return "Oberes Ende geschafft – +\(change)"
        case .addRep: return "Gleiches Gewicht, eine Wiederholung mehr"
        case .reduceWeight: return "Etwas leichter (−\(change)), damit du wieder im Bereich bist"
        case .reduceAssistance: return "Weniger Unterstützung (−\(change))"
        case .addTime: return "Ein paar Sekunden länger halten"
        }
    }
}

/// Double progression – simple, transparent and the same for beginners and advanced lifters.
/// The user can always override.
///
/// 1. Work inside a rep range (compounds ≈ 6–10, isolation ≈ 8–15).
/// 2. Only when **every working set** (the sets at the top weight) reached the top of the range,
///    add one step (`progressionStepKg`: 5 kg for lower-body barbell/machine compounds,
///    2,5 kg for other barbell/machine lifts, 1–2 kg per hand for dumbbells) and start again
///    at the bottom of the range.
/// 3. Otherwise keep the weight and aim for one more rep.
/// 4. Clearly below the range (2+ reps short) → about 10 % lighter.
public enum ProgressionEngine {
    public static func suggestNextWeight(
        lastSets: [LoggedSet],
        exercise: ExerciseDefinition,
        targetReps: Int? = nil,
        repRange: ClosedRange<Int>? = nil
    ) -> ProgressionSuggestion? {
        let sets = lastSets.filter { $0.reps > 0 }
        let performance = ExercisePerformance(workoutId: UUID(), exerciseId: exercise.id, date: .now, sets: sets)
        guard let top = performance.topSet else { return nil }
        let range = repRange ?? targetReps.map(exercise.repRange(upTo:)) ?? exercise.repRange

        if exercise.unitType == .duration {
            return ProgressionSuggestion(weight: top.weight, reps: top.reps + 5, repRange: range, reason: .addTime)
        }

        // Working sets = the sets done at the top weight (warm-ups and back-off sets don't count).
        let working = sets.filter { abs($0.weight - top.weight) < 0.001 }
        let bestReps = working.map(\.reps).max() ?? top.reps
        let allAtTop = working.allSatisfy { $0.reps >= range.upperBound }
        let step = exercise.progressionStepKg

        switch exercise.loadType {
        case .assistance:
            guard allAtTop, step > 0 else { break }
            let weight = max(0, top.weight - step)
            return ProgressionSuggestion(weight: weight, reps: range.lowerBound, repRange: range,
                                         reason: .reduceAssistance, weightChange: weight - top.weight)
        case .bodyweight where top.weight == 0:
            // Body weight only: more reps is the progression.
            return ProgressionSuggestion(weight: 0, reps: bestReps + 1, repRange: range, reason: .addRep)
        default:
            if allAtTop && step > 0 {
                let weight = top.weight + step
                return ProgressionSuggestion(weight: weight, reps: range.lowerBound, repRange: range,
                                             reason: .increaseWeight, weightChange: step)
            }
            if bestReps <= range.lowerBound - 2, top.weight > exercise.weightStep {
                let weight = max(exercise.weightStep, WorkoutMath.roundDown(top.weight * 0.9, step: exercise.weightStep))
                return ProgressionSuggestion(weight: weight, reps: range.lowerBound, repRange: range,
                                             reason: .reduceWeight, weightChange: weight - top.weight)
            }
        }

        return ProgressionSuggestion(
            weight: top.weight,
            reps: min(max(bestReps + 1, range.lowerBound), range.upperBound),
            repRange: range,
            reason: .addRep
        )
    }

    /// The draft for the next set inside the same workout: repeat what was just done.
    /// If the set was far above the range (3+ reps over the top), nudge the weight up by one step.
    public static func nextSetDraft(
        after completed: LoggedSet,
        exercise: ExerciseDefinition,
        repRange: ClosedRange<Int>? = nil
    ) -> LoggedSet {
        var next = completed
        next.setNumber = completed.setNumber + 1
        let range = repRange ?? exercise.repRange
        if exercise.unitType == .weightReps,
           exercise.loadType != .assistance,
           completed.reps >= range.upperBound + 3 {
            next.weight = completed.weight + exercise.weightStep
            next.reps = range.upperBound
        }
        return next
    }
}

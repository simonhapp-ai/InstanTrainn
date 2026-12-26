import Foundation

/// The goal for one set today, taken from **the same set of the last workout** (set 2 with set 2) –
/// double progression per set: inside the rep range one more rep, at the top of the range the next
/// weight step at the bottom of the range. `isNewBest` when the goal beats the best recent set, so the
/// logger can call it "Neuer PR-Vorschlag" instead of "Ziel heute".
public struct SetGoal: Hashable, Sendable {
    public var weight: Double
    public var reps: Int
    /// The same set last time – what the goal is compared with ("Vorher").
    public var previous: LoggedSet
    public var isNewBest: Bool

    public init(weight: Double, reps: Int, previous: LoggedSet, isNewBest: Bool) {
        self.weight = weight
        self.reps = reps
        self.previous = previous
        self.isNewBest = isNewBest
    }

    public var weightChange: Double { weight - previous.weight }
    public var repChange: Int { reps - previous.reps }

    public var asLoggedSet: LoggedSet { LoggedSet(setNumber: previous.setNumber, weight: weight, reps: reps) }

    /// "+1 Wdh." · "+2,5 kg" · "−5 kg Hilfe" · "+5 s".
    public func changeText(unit: WeightUnit = .kg, exercise: ExerciseDefinition) -> String {
        if exercise.unitType == .duration { return "+\(max(0, repChange)) s" }
        if abs(weightChange) > 0.001 {
            let amount = SetFormatter.weight(abs(weightChange), unit: unit) + " " + unit.symbol
            if exercise.loadType == .assistance { return "−\(amount) Hilfe" }
            return (weightChange > 0 ? "+" : "−") + amount
        }
        return repChange >= 0 ? "+\(repChange) Wdh." : "\(repChange) Wdh."
    }
}

public enum SetGoalEngine {
    /// The set with the same number last time, else the last one (more sets today than last time).
    public static func sameSet(_ number: Int, in sets: [LoggedSet]) -> LoggedSet? {
        let valid = sets.filter { $0.reps > 0 }
        return valid.first { $0.setNumber == number } ?? valid.last
    }

    public static func goal(
        setNumber: Int,
        lastSets: [LoggedSet],
        bestRecent: LoggedSet?,
        exercise: ExerciseDefinition,
        repRange: ClosedRange<Int>? = nil,
        phase: GoalPhase = .maintenance
    ) -> SetGoal? {
        guard let previous = sameSet(setNumber, in: lastSets) else { return nil }
        let range = repRange ?? exercise.repRange
        let step = exercise.progressionStepKg
        var weight = previous.weight
        var reps = previous.reps

        if exercise.unitType == .duration {
            reps += 5
        } else {
            switch exercise.loadType {
            case .bodyweight where previous.weight == 0:
                reps += 1
            case .assistance:
                if previous.reps >= range.upperBound, step > 0, previous.weight > 0 {
                    weight = max(0, previous.weight - step)
                    reps = range.lowerBound
                } else {
                    reps += 1
                }
            default:
                switch phase {
                case .cut:
                    // Keep the weight – more reps only up to the top of the range, then hold.
                    reps = min(previous.reps + 1, max(previous.reps, range.upperBound))
                case .bulk, .maintenance:
                    // Bulk pushes: one rep short of the top already earns the next weight.
                    let threshold = phase == .bulk ? range.upperBound - 1 : range.upperBound
                    if previous.reps >= threshold, step > 0 {
                        weight = previous.weight + step
                        reps = range.lowerBound
                    } else {
                        reps += 1
                    }
                }
            }
        }

        let candidate = LoggedSet(setNumber: previous.setNumber, weight: weight, reps: reps)
        return SetGoal(weight: weight, reps: reps, previous: previous,
                       isNewBest: beats(candidate, best: bestRecent ?? previous, exercise: exercise))
    }

    /// "Wenige Sätze bis zum Versagen": the back-off set after today's top set – about 10 % lighter
    /// (rounded down to a real step), aiming for the top set's reps again.
    public static func backOff(after top: LoggedSet, exercise: ExerciseDefinition, setNumber: Int) -> SetGoal? {
        guard top.reps > 0, exercise.unitType == .weightReps, top.weight > 0 else { return nil }
        let weight = max(exercise.minimumLoad, WorkoutMath.roundDownToStep(top.weight * 0.9, step: exercise.weightStep))
        return SetGoal(weight: weight, reps: top.reps, previous: LoggedSet(setNumber: setNumber, weight: top.weight, reps: top.reps),
                       isNewBest: false)
    }

    /// Heavier (less assistance), or the same load for more reps, or a higher estimated 1RM.
    static func beats(_ set: LoggedSet, best: LoggedSet, exercise: ExerciseDefinition) -> Bool {
        let sameLoad = abs(set.weight - best.weight) < 0.001
        if exercise.unitType == .duration || (exercise.loadType == .bodyweight && set.weight == 0 && best.weight == 0) {
            return set.reps > best.reps
        }
        if exercise.loadType == .assistance {
            return set.weight < best.weight - 0.001 || (sameLoad && set.reps > best.reps)
        }
        if set.weight > best.weight + 0.001 || (sameLoad && set.reps > best.reps) { return true }
        return WorkoutMath.estimatedOneRepMax(weight: set.weight, reps: set.reps)
            > WorkoutMath.estimatedOneRepMax(weight: best.weight, reps: best.reps) + 0.001
    }
}

import Foundation

/// Rest between sets. Longer rests after heavy compounds keep the next set strong
/// (≈ 2–3 min); isolation and core recover faster. Only a guide – the timer never blocks.
public enum RestTimer {
    public static func recommendedSeconds(for exercise: ExerciseDefinition) -> Int {
        if exercise.unitType == .duration || exercise.muscleGroup == .core { return 60 }
        guard exercise.isCompound else { return 90 }
        let lowerBody: Set<MuscleGroup> = [.quads, .hamstrings, .glutes]
        if lowerBody.contains(exercise.muscleGroup), exercise.loadType == .total { return 180 }
        return 120
    }
}

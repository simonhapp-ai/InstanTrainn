import Foundation

/// Primary muscle groups used for focus selection, recommendations and display.
public enum MuscleGroup: String, Codable, CaseIterable, Sendable, Identifiable, Hashable {
    case chest, back, shoulders, quads, hamstrings, glutes, calves, biceps, triceps, core

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .chest: "Brust"
        case .back: "Rücken"
        case .shoulders: "Schultern"
        case .quads: "Oberschenkel"
        case .hamstrings: "Beinbeuger"
        case .glutes: "Po"
        case .calves: "Waden"
        case .biceps: "Bizeps"
        case .triceps: "Trizeps"
        case .core: "Core"
        }
    }

    public var symbolName: String {
        switch self {
        case .chest, .back, .shoulders: "figure.strengthtraining.traditional"
        case .quads, .hamstrings, .glutes, .calves: "figure.strengthtraining.functional"
        case .biceps, .triceps: "dumbbell.fill"
        case .core: "figure.core.training"
        }
    }
}

public enum MovementPattern: String, Codable, CaseIterable, Sendable, Hashable {
    case horizontalPush = "horizontal_push"
    case inclinePush = "incline_push"
    case verticalPush = "vertical_push"
    case horizontalPull = "horizontal_pull"
    case verticalPull = "vertical_pull"
    case squat
    case hinge
    case lunge
    case hipExtension = "hip_extension"
    case kneeFlexion = "knee_flexion"
    case kneeExtension = "knee_extension"
    case calfRaise = "calf_raise"
    case elbowFlexion = "elbow_flexion"
    case elbowExtension = "elbow_extension"
    case shoulderAbduction = "shoulder_abduction"
    case chestFly = "chest_fly"
    case rearDeltFly = "rear_delt_fly"
    case coreFlexion = "core_flexion"
    case antiExtension = "anti_extension"
    /// Stretches and mobility drills – logged in seconds, never counted as hard sets.
    case mobility
    /// Treadmill, rower, bike, rope … – logged in seconds, never counted as hard sets.
    case cardio
    case other

    /// Mobility and cardio are logged but don't build strength volume.
    public var countsAsStrengthVolume: Bool { self != .mobility && self != .cardio }
}

public enum Equipment: String, Codable, CaseIterable, Sendable, Hashable {
    case barbell, dumbbell, machine, cable, bodyweight, other

    public var displayName: String {
        switch self {
        case .barbell: "Langhantel"
        case .dumbbell: "Kurzhantel"
        case .machine: "Maschine"
        case .cable: "Kabel"
        case .bodyweight: "Körpergewicht"
        case .other: "Sonstiges"
        }
    }
}

/// How the logged weight relates to the real load.
public enum LoadType: String, Codable, Sendable, Hashable {
    /// The logged weight is the full load (barbell incl. bar, machine stack).
    case total
    /// The logged weight is per hand / per side (dumbbells, single-arm cables).
    case perHand = "per_hand"
    /// The logged weight is extra load on top of body weight (0 = body weight only).
    case bodyweight
    /// The logged weight is assistance; less is harder.
    case assistance

    /// Multiplier to go from the logged weight to the total external load.
    public var totalLoadMultiplier: Double {
        switch self {
        case .perHand: 2
        case .total, .bodyweight: 1
        case .assistance: 0
        }
    }
}

/// What the "reps" field of a set means for an exercise.
public enum ExerciseUnitType: String, Codable, Sendable, Hashable {
    case weightReps = "weight_reps"
    case bodyweightReps = "bodyweight_reps"
    /// Reps hold seconds (e.g. plank).
    case duration
}

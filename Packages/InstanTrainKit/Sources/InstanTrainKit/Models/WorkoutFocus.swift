import Foundation

/// What the user chose to train when starting a workout.
public enum WorkoutFocus: Hashable, Sendable, Identifiable {
    case push, pull, legs, upper, lower, fullBody
    case muscle(MuscleGroup)
    /// A running, endurance, Hyrox, mobility or athletics session (no muscle focus).
    case sport(TrainingDiscipline)
    case free

    public var id: String { rawValue }

    /// The options shown on the "What are you training?" screen (muscle choice is separate).
    public static let quickOptions: [WorkoutFocus] = [.push, .pull, .legs, .upper, .lower, .fullBody]

    public var displayName: String {
        switch self {
        case .push: "Push"
        case .pull: "Pull"
        case .legs: "Beine"
        case .upper: "Oberkörper"
        case .lower: "Unterkörper"
        case .fullBody: "Ganzkörper"
        case .muscle(let group): group.displayName
        case .sport(let discipline): discipline.displayName
        case .free: "Freies Training"
        }
    }

    public var subtitle: String {
        switch self {
        case .push: "Brust · Schultern · Trizeps"
        case .pull: "Rücken · Bizeps · hintere Schulter"
        case .legs: "Oberschenkel · Po · Waden"
        case .upper: "Brust · Rücken · Schultern · Arme"
        case .lower: "Beine · Po · Core"
        case .fullBody: "Große Grundübungen"
        case .muscle: "Eine Muskelgruppe"
        case .sport(let discipline): discipline.detail
        case .free: "Wähle frei"
        }
    }

    public var symbolName: String {
        switch self {
        case .push: "arrow.up.forward"
        case .pull: "arrow.down.backward"
        case .legs, .lower: "figure.walk"
        case .upper: "figure.arms.open"
        case .fullBody: "figure.strengthtraining.traditional"
        case .muscle(let group): group.symbolName
        case .sport(let discipline): discipline.symbol
        case .free: "sparkles"
        }
    }

    /// Muscle groups in priority order. Empty means "everything".
    public var muscleGroups: [MuscleGroup] {
        switch self {
        case .push: [.chest, .shoulders, .triceps]
        case .pull: [.back, .biceps, .shoulders]
        case .legs: [.quads, .hamstrings, .glutes, .calves]
        case .upper: [.chest, .back, .shoulders, .biceps, .triceps]
        case .lower: [.quads, .hamstrings, .glutes, .calves, .core]
        case .fullBody: [.quads, .chest, .back, .hamstrings, .shoulders, .glutes, .core]
        case .muscle(let group): [group]
        case .sport, .free: []
        }
    }

    /// Movement patterns that count as relevant for a focus even if the primary muscle differs.
    /// Pull days include rear-delt work; push days exclude it.
    public func includes(_ exercise: ExerciseDefinition) -> Bool {
        switch self {
        case .free, .sport:
            return true
        case .push:
            if exercise.movementPattern == .rearDeltFly { return false }
            return muscleGroups.contains(exercise.muscleGroup)
        case .pull:
            if exercise.muscleGroup == .shoulders { return exercise.movementPattern == .rearDeltFly }
            return muscleGroups.contains(exercise.muscleGroup)
        case .fullBody:
            return exercise.isCompound && muscleGroups.contains(exercise.muscleGroup)
        default:
            return muscleGroups.contains(exercise.muscleGroup)
        }
    }
}

extension WorkoutFocus: RawRepresentable {
    public init?(rawValue: String) {
        switch rawValue {
        case "push": self = .push
        case "pull": self = .pull
        case "legs": self = .legs
        case "upper": self = .upper
        case "lower": self = .lower
        case "full_body": self = .fullBody
        case "free": self = .free
        default:
            if rawValue.hasPrefix("sport:") {
                guard let discipline = TrainingDiscipline(rawValue: String(rawValue.dropFirst("sport:".count))) else { return nil }
                self = .sport(discipline)
                return
            }
            guard rawValue.hasPrefix("muscle:"),
                  let group = MuscleGroup(rawValue: String(rawValue.dropFirst("muscle:".count)))
            else { return nil }
            self = .muscle(group)
        }
    }

    public var rawValue: String {
        switch self {
        case .push: "push"
        case .pull: "pull"
        case .legs: "legs"
        case .upper: "upper"
        case .lower: "lower"
        case .fullBody: "full_body"
        case .muscle(let group): "muscle:\(group.rawValue)"
        case .sport(let discipline): "sport:\(discipline.rawValue)"
        case .free: "free"
        }
    }
}

extension WorkoutFocus: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = WorkoutFocus(rawValue: raw) ?? .free
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

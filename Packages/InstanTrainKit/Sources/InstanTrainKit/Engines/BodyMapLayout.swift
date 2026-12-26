import Foundation

/// Which side of the 2D athlete is shown.
public enum BodyMapSide: String, CaseIterable, Sendable, Hashable {
    case front, back

    public var displayName: String { self == .front ? "Vorne" : "Hinten" }
    public var flipped: BodyMapSide { self == .front ? .back : .front }
}

/// Every drawn region of the 2D body map. Interactive regions map to exactly one
/// `MuscleGroup`; anatomical detail without its own group (forearms, adductors) is drawn
/// but not tappable. Left and right halves share one region (tapping either selects the group).
public enum BodyMapRegion: String, CaseIterable, Sendable, Hashable {
    // Front
    case chest, frontDelts, biceps, forearmsFront, abs, obliques, quads, adductors, shins
    // Back
    case traps, rearDelts, lats, triceps, forearmsBack, lowerBack, glutes, hamstrings, calves

    public var side: BodyMapSide {
        switch self {
        case .chest, .frontDelts, .biceps, .forearmsFront, .abs, .obliques, .quads, .adductors, .shins: .front
        case .traps, .rearDelts, .lats, .triceps, .forearmsBack, .lowerBack, .glutes, .hamstrings, .calves: .back
        }
    }

    /// The muscle group a tap selects (nil = anatomical detail only).
    public var muscleGroup: MuscleGroup? {
        switch self {
        case .chest: .chest
        case .frontDelts, .rearDelts: .shoulders
        case .biceps: .biceps
        case .triceps: .triceps
        case .abs, .obliques: .core
        case .quads: .quads
        case .shins, .calves: .calves
        case .traps, .lats, .lowerBack: .back
        case .glutes: .glutes
        case .hamstrings: .hamstrings
        case .forearmsFront, .forearmsBack, .adductors: nil
        }
    }

    /// German name for VoiceOver / labels.
    public var displayName: String {
        switch self {
        case .forearmsFront, .forearmsBack: "Unterarme"
        case .adductors: "Adduktoren"
        case .traps: "Trapez"
        case .lats: "Latissimus"
        case .lowerBack: "Unterer Rücken"
        case .frontDelts: "Vordere Schulter"
        case .rearDelts: "Hintere Schulter"
        case .obliques: "Seitliche Bauchmuskeln"
        case .shins: "Waden (vorne)"
        default: muscleGroup?.displayName ?? rawValue
        }
    }

    public static func regions(on side: BodyMapSide) -> [BodyMapRegion] { allCases.filter { $0.side == side } }

    /// Muscle groups that can be tapped on a side.
    public static func groups(on side: BodyMapSide) -> Set<MuscleGroup> {
        Set(regions(on: side).compactMap(\.muscleGroup))
    }

    /// The side that shows a group best (selecting it from a list flips the figure there).
    public static func preferredSide(for group: MuscleGroup) -> BodyMapSide {
        switch group {
        case .back, .triceps, .glutes, .hamstrings, .calves: .back
        case .chest, .shoulders, .biceps, .core, .quads: .front
        }
    }

    /// Upper or lower body focus for a group.
    public static func isUpperBody(_ group: MuscleGroup) -> Bool {
        switch group {
        case .chest, .shoulders, .biceps, .triceps, .back, .core: true
        case .quads, .hamstrings, .glutes, .calves: false
        }
    }
}

/// Four strength tiers for the body map colours.
public enum StrengthTier: Int, CaseIterable, Sendable, Hashable {
    case beginner, solid, advanced, strong

    public init(level: StrengthLevel) {
        switch level {
        case .starter: self = .beginner
        case .foundation: self = .solid
        case .intermediate: self = .advanced
        case .strong, .veryStrong: self = .strong
        }
    }

    public var label: String {
        switch self {
        case .beginner: "Einsteiger"
        case .solid: "Solide"
        case .advanced: "Fortgeschritten"
        case .strong: "Stark"
        }
    }

    public var intensity: Double { [0.35, 0.55, 0.78, 1][rawValue] }
}

/// How recovered a muscle is after its last training (simple 48–72 h rule).
public enum RecoveryStatus: Sendable, Hashable {
    case untrained, recovering, almostRecovered, ready

    public init(lastTrained: Date?, now: Date = .now) {
        guard let lastTrained else { self = .untrained; return }
        let hours = now.timeIntervalSince(lastTrained) / 3600
        switch hours {
        case ..<48: self = .recovering
        case ..<72: self = .almostRecovered
        default: self = .ready
        }
    }

    public var label: String {
        switch self {
        case .untrained: "Diese Woche noch nicht trainiert"
        case .recovering: "Erholt sich noch"
        case .almostRecovered: "Fast erholt"
        case .ready: "Erholt – bereit"
        }
    }
}

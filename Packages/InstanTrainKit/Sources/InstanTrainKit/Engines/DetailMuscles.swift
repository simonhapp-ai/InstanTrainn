import Foundation

/// The fine muscles of the body map. Each one maps to a coarse `MuscleGroup` (volume, plans)
/// and takes its strength from the movement families that train it most – the upper chest
/// from incline pressing, the side delts from lateral raises, the lats from pulldowns.
public enum DetailMuscle: String, CaseIterable, Sendable, Hashable, Identifiable {
    // Front
    case upperChest, midChest, lowerChest, frontDelts, sideDelts, biceps, forearms, abs, obliques, quads, adductors, shins
    // Back
    case upperTraps, midBack, rearDelts, lats, lowerBack, triceps, glutes, hamstrings, calves

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .upperChest: "Obere Brust"
        case .midChest: "Mittlere Brust"
        case .lowerChest: "Untere Brust"
        case .frontDelts: "Vordere Schulter"
        case .sideDelts: "Seitliche Schulter"
        case .rearDelts: "Hintere Schulter"
        case .biceps: "Bizeps"
        case .triceps: "Trizeps"
        case .forearms: "Unterarme"
        case .abs: "Gerader Bauch"
        case .obliques: "Seitlicher Bauch"
        case .quads: "Oberschenkel vorne"
        case .adductors: "Adduktoren"
        case .shins: "Schienbein"
        case .upperTraps: "Oberer Trapez"
        case .midBack: "Mittlerer Rücken"
        case .lats: "Latissimus"
        case .lowerBack: "Unterer Rücken"
        case .glutes: "Po"
        case .hamstrings: "Beinbeuger"
        case .calves: "Waden"
        }
    }

    /// The coarse group for volume, plans and recovery (nil = trained along, no own group).
    public var group: MuscleGroup? {
        switch self {
        case .upperChest, .midChest, .lowerChest: .chest
        case .frontDelts, .sideDelts, .rearDelts: .shoulders
        case .biceps: .biceps
        case .triceps: .triceps
        case .abs, .obliques: .core
        case .quads: .quads
        case .upperTraps, .midBack, .lats, .lowerBack: .back
        case .glutes: .glutes
        case .hamstrings: .hamstrings
        case .calves, .shins: .calves
        case .forearms, .adductors: nil
        }
    }

    /// Where the muscle is drawn (side delts and forearms are visible from both sides).
    public var sides: [BodyMapSide] {
        switch self {
        case .upperChest, .midChest, .lowerChest, .frontDelts, .biceps, .abs, .obliques, .quads, .adductors, .shins: [.front]
        case .upperTraps, .midBack, .rearDelts, .lats, .lowerBack, .triceps, .glutes, .hamstrings, .calves: [.back]
        case .sideDelts, .forearms: [.front, .back]
        }
    }

    public var preferredSide: BodyMapSide { sides[0] }

    /// Movement families (conversion groups) that carry this muscle's strength.
    public var domains: [String] {
        switch self {
        case .upperChest: ["incline_press"]
        case .midChest, .lowerChest: ["horizontal_press"]
        case .frontDelts: ["vertical_press"]
        case .sideDelts: ["lateral_raise", "vertical_press"]
        case .rearDelts: ["rear_delt", "horizontal_row"]
        case .biceps: ["curl"]
        case .forearms: ["curl", "vertical_pull"]
        case .triceps: ["triceps_extension"]
        case .abs, .obliques: ["core_flexion"]
        case .quads: ["squat", "leg_extension"]
        case .adductors: ["squat"]
        case .shins, .calves: ["calf_raise"]
        case .upperTraps: ["hinge", "horizontal_row"]
        case .midBack: ["horizontal_row"]
        case .lats: ["vertical_pull"]
        case .lowerBack: ["hinge"]
        case .glutes: ["hip_thrust", "hinge"]
        case .hamstrings: ["hinge", "leg_curl"]
        }
    }

    /// Movements whose exercises train this muscle most (for its main exercises).
    public var patterns: [MovementPattern] {
        switch self {
        case .upperChest: [.inclinePush]
        case .midChest: [.horizontalPush, .chestFly]
        case .lowerChest: [.horizontalPush, .verticalPush]
        case .frontDelts: [.verticalPush]
        case .sideDelts: [.shoulderAbduction, .verticalPush]
        case .rearDelts: [.rearDeltFly, .horizontalPull]
        case .biceps: [.elbowFlexion, .verticalPull]
        case .forearms: [.elbowFlexion, .verticalPull, .hinge]
        case .triceps: [.elbowExtension, .verticalPush]
        case .abs: [.coreFlexion, .antiExtension]
        case .obliques: [.antiExtension, .coreFlexion]
        case .quads: [.squat, .kneeExtension, .lunge]
        case .adductors: [.squat, .lunge]
        case .shins, .calves: [.calfRaise]
        // Rows: mid back and lats do the work – the upper traps only hold (hinge, shrugs).
        case .upperTraps: [.hinge]
        case .midBack: [.horizontalPull, .rearDeltFly]
        case .lats: [.verticalPull, .horizontalPull]
        case .lowerBack: [.hinge]
        case .glutes: [.hipExtension, .hinge, .lunge]
        case .hamstrings: [.hinge, .kneeFlexion]
        }
    }

    /// Strength relative to the intermediate standard (1.0): its own families, else its group.
    public func index(profile: StrengthProfile) -> Double {
        let values = domains.compactMap { profile.domains[$0]?.relativeToStandard }
        if !values.isEmpty { return values.reduce(0, +) / Double(values.count) }
        if let group { return StrengthMap.index(for: group, profile: profile) }
        return profile.strengthIndex
    }

    public func percent(profile: StrengthProfile) -> Int {
        Int(StrengthMap.percentOfLimit(index: index(profile: profile)).rounded())
    }

    public func level(profile: StrengthProfile) -> StrengthLevel { StrengthLevel(index: index(profile: profile)) }

    public func source(profile: StrengthProfile) -> StrengthSource {
        let sources = domains.compactMap { profile.domains[$0]?.source }
        if sources.contains(.history) { return .history }
        if sources.contains(.benchmark) { return .benchmark }
        return .estimated
    }

    /// Three exercises for this muscle: ones the user knows first, weighted compounds next.
    public func mainExercises(library: [ExerciseDefinition] = ExerciseLibrary.exercises,
                              usage: [UUID: ExerciseUsage] = [:]) -> [ExerciseDefinition] {
        let matching = library.filter { exercise in
            exercise.isSelectable && patterns.contains(exercise.movementPattern)
                && (group == nil || exercise.muscleGroup == group || exercise.secondaryMuscles.contains(group!))
        }
        func score(_ exercise: ExerciseDefinition) -> Double {
            var score = Double(usage[exercise.id]?.sessionCount ?? 0) * 10
            if exercise.unitType == .weightReps { score += 6 }
            if exercise.muscleGroup == group { score += 4 }
            if exercise.movementPattern == patterns.first { score += 5 }
            if exercise.isCompound { score += 2 }
            if exercise.relativeLoad == 1 { score += 1 }
            return score
        }
        return Array(matching.sorted { score($0) > score($1) || (score($0) == score($1) && $0.name < $1.name) }.prefix(3))
    }

    /// The fine muscles an exercise trains – for the exercise graphic in the workout.
    /// Main: the muscles of its main group that this movement trains most (reverse flys → rear delts,
    /// incline press → upper chest); a group without a matching muscle shows its first one.
    /// Helpers: the same for the secondary groups, plus forearms/adductors when the movement uses them.
    public static func trained(by exercise: ExerciseDefinition) -> (main: Set<DetailMuscle>, helpers: Set<DetailMuscle>) {
        func muscles(of group: MuscleGroup) -> Set<DetailMuscle> {
            let inGroup = allCases.filter { $0.group == group }
            let matching = inGroup.filter { $0.patterns.contains(exercise.movementPattern) }
            if !matching.isEmpty { return Set(matching) }
            return Set(inGroup.prefix(1))
        }
        let main = muscles(of: exercise.muscleGroup)
        var helpers = Set(exercise.secondaryMuscles.filter { $0 != exercise.muscleGroup }.flatMap { muscles(of: $0) })
        helpers.formUnion(allCases.filter { $0.group == nil && $0.patterns.contains(exercise.movementPattern) })
        return (main, helpers.subtracting(main))
    }

    /// The side that shows most of the main muscles.
    public static func side(showing muscles: Set<DetailMuscle>) -> BodyMapSide {
        let back = muscles.filter { $0.preferredSide == .back }.count
        return back > muscles.count - back ? .back : .front
    }

    /// The muscle that is drawn as `region` on the overview (coarse regions → their fine muscles).
    public static func muscles(on side: BodyMapSide) -> [DetailMuscle] { allCases.filter { $0.sides.contains(side) } }
}

/// The nine areas of the overview grid. A tap zooms into one and lists its fine muscles.
public enum BodyZone: String, CaseIterable, Sendable, Hashable, Identifiable {
    case shoulders, chest, arms, core, upperBack, lowerBack, glutes, thighs, calves

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shoulders: "Schultern"
        case .chest: "Brust"
        case .arms: "Arme"
        case .core: "Bauch"
        case .upperBack: "Oberer Rücken"
        case .lowerBack: "Unterer Rücken"
        case .glutes: "Po"
        case .thighs: "Oberschenkel"
        case .calves: "Waden"
        }
    }

    /// The side the zone is drawn on in the grid.
    public var side: BodyMapSide {
        switch self {
        case .shoulders, .chest, .arms, .core, .thighs: .front
        case .upperBack, .lowerBack, .glutes, .calves: .back
        }
    }

    public var isUpperBody: Bool {
        switch self {
        case .shoulders, .chest, .arms, .core, .upperBack, .lowerBack: true
        case .glutes, .thighs, .calves: false
        }
    }

    /// Fine muscles inside the zone (possibly from both sides – turn the body to see them).
    public var muscles: [DetailMuscle] {
        switch self {
        case .shoulders: [.frontDelts, .sideDelts, .rearDelts]
        case .chest: [.upperChest, .midChest, .lowerChest]
        case .arms: [.biceps, .triceps, .forearms]
        case .core: [.abs, .obliques]
        case .upperBack: [.upperTraps, .midBack, .lats]
        case .lowerBack: [.lowerBack]
        case .glutes: [.glutes]
        case .thighs: [.quads, .adductors, .hamstrings]
        case .calves: [.calves, .shins]
        }
    }

    public static func zones(on side: BodyMapSide) -> [BodyZone] { allCases.filter { $0.side == side } }

    public static func zone(of muscle: DetailMuscle) -> BodyZone { allCases.first { $0.muscles.contains(muscle) } ?? .core }

    /// Average share of the limit over the zone's muscles.
    public func percent(profile: StrengthProfile) -> Int {
        let values = muscles.map { $0.percent(profile: profile) }
        return values.isEmpty ? 0 : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }
}

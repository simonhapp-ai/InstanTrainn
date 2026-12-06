import Foundation

/// A single exercise, either from the seeded system library or created by the user.
public struct ExerciseDefinition: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    /// Stable English name (identity for seeds, rules and tests).
    public var name: String
    /// German name shown in the app.
    public var displayName: String?
    public var muscleGroup: MuscleGroup
    public var secondaryMuscles: [MuscleGroup]
    public var movementPattern: MovementPattern
    public var equipment: Equipment
    /// Equipment needed at the location (used to filter plans for home or gym).
    public var needs: [AvailableEquipment]?
    public var loadType: LoadType
    public var unitType: ExerciseUnitType
    public var instructions: String
    public var aliases: [String]
    /// Exercises in the same conversion group can be converted into each other.
    public var conversionGroup: String?
    /// Typical total load relative to the reference exercise of its conversion group (1.0).
    public var relativeLoad: Double?
    /// Default weight step in kg for quick actions and progression (per hand for dumbbells).
    public var incrementKg: Double
    /// Upper end of the default rep range; progression adds weight once it is reached.
    public var targetReps: Int
    public var isCompound: Bool
    public var symbol: String
    public var isSystem: Bool
    /// Retired system variants stay resolvable for history but are no longer offered.
    public var isRetired: Bool?

    public init(
        id: UUID,
        name: String,
        muscleGroup: MuscleGroup,
        secondaryMuscles: [MuscleGroup] = [],
        movementPattern: MovementPattern,
        equipment: Equipment,
        loadType: LoadType = .total,
        unitType: ExerciseUnitType = .weightReps,
        instructions: String = "",
        aliases: [String] = [],
        conversionGroup: String? = nil,
        relativeLoad: Double? = nil,
        incrementKg: Double = 2.5,
        targetReps: Int = 10,
        isCompound: Bool = false,
        symbol: String = "dumbbell.fill",
        isSystem: Bool = true
    ) {
        self.id = id
        self.name = name
        self.muscleGroup = muscleGroup
        self.secondaryMuscles = secondaryMuscles
        self.movementPattern = movementPattern
        self.equipment = equipment
        self.loadType = loadType
        self.unitType = unitType
        self.instructions = instructions
        self.aliases = aliases
        self.conversionGroup = conversionGroup
        self.relativeLoad = relativeLoad
        self.incrementKg = incrementKg
        self.targetReps = targetReps
        self.isCompound = isCompound
        self.symbol = symbol
        self.isSystem = isSystem
    }

    /// Name shown to the user.
    public var title: String { displayName ?? name }

    public func isAvailable(with equipment: Set<AvailableEquipment>) -> Bool {
        (needs ?? []).allSatisfy(equipment.contains)
    }

    /// Whether the exercise is offered in pickers, recommendations and new plans.
    public var isSelectable: Bool { !(isRetired ?? false) }

    /// Repetition range for double progression, ending at `targetReps`:
    /// compounds ≈ 60–100 % of the target (10 → 6–10, 8 → 5–8),
    /// isolation ≈ 67–100 % (12 → 8–12, 15 → 10–15).
    public var repRange: ClosedRange<Int> { repRange(upTo: targetReps) }

    public func repRange(upTo target: Int) -> ClosedRange<Int> {
        if unitType == .duration { return max(1, target - 15)...max(1, target) }
        let upper = max(1, target)
        let lower = Int((Double(upper) * (isCompound ? 0.6 : 2.0 / 3)).rounded())
        return max(1, min(lower, upper))...upper
    }

    /// Smallest practical weight change (barbell/machine 2,5 kg, dumbbells 1–2 kg per hand).
    public var weightStep: Double { incrementKg > 0 ? incrementKg : 1 }

    /// The lightest real load: an empty barbell (20 kg, 10 kg for curls/extensions), the smallest
    /// dumbbell (2 kg), one plate of a machine or cable stack. Suggestions never go below it.
    public var minimumLoad: Double {
        switch equipment {
        case .barbell: isCompound ? 20 : 10
        case .dumbbell: 2
        case .machine, .cable: max(weightStep, 5)
        case .bodyweight, .other: weightStep
        }
    }

    /// Weight added once the top of the rep range is reached: 5 kg for lower-body barbell
    /// and machine compounds, otherwise the normal step.
    public var progressionStepKg: Double {
        guard incrementKg > 0 else { return 0 }
        let lowerBody: Set<MuscleGroup> = [.quads, .hamstrings, .glutes]
        if isCompound, loadType == .total, equipment == .barbell || equipment == .machine,
           lowerBody.contains(muscleGroup) {
            return max(incrementKg, 5)
        }
        return incrementKg
    }

    public var usesWeight: Bool { unitType == .weightReps || loadType == .bodyweight || loadType == .assistance }

    /// Case-insensitive match against name and aliases.
    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if name.lowercased().contains(q) || (displayName?.lowercased().contains(q) ?? false) { return true }
        return aliases.contains { $0.lowercased().contains(q) }
    }

    /// Builds a definition for a user-created exercise with sensible defaults.
    public static func custom(
        id: UUID,
        name: String,
        muscleGroup: MuscleGroup,
        equipment: Equipment,
        movementPattern: MovementPattern? = nil,
        conversionGroup: String? = nil
    ) -> ExerciseDefinition {
        let loadType: LoadType = switch equipment {
        case .dumbbell: .perHand
        case .bodyweight: .bodyweight
        default: .total
        }
        let increment: Double = switch equipment {
        case .dumbbell: 2
        case .barbell, .machine, .cable: 2.5
        case .bodyweight, .other: 2.5
        }
        var definition = ExerciseDefinition(
            id: id,
            name: name,
            muscleGroup: muscleGroup,
            movementPattern: movementPattern ?? .other,
            equipment: equipment,
            loadType: loadType,
            unitType: equipment == .bodyweight ? .bodyweightReps : .weightReps,
            conversionGroup: conversionGroup,
            incrementKg: increment,
            targetReps: 10,
            isCompound: false,
            symbol: muscleGroup.symbolName,
            isSystem: false
        )
        definition.needs = switch equipment {
        case .barbell: [.barbell]
        case .dumbbell: [.dumbbells]
        case .machine: [.machines]
        case .cable: [.cables]
        case .bodyweight, .other: []
        }
        return definition
    }
}

public extension ExerciseDefinition {
    /// How many more reps this exercise allows at the same %1RM than the bench-press-like default.
    /// Only where the evidence is clear: the leg press (Nuzzo et al. 2024, Sports Med 54:303 –
    /// 13 instead of 8 reps at 80 % 1RM). Everything else uses the general table (1.0).
    var repScale: Double { name == "Leg Press" || name == "Single Leg Press" ? 1.6 : 1.0 }
}

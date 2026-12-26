import Foundation

/// Projects the strength profile onto the body map: one level per muscle group and a concrete
/// example start weight – so the user sees where their numbers come from.
public enum StrengthMap {
    /// The movement families that carry a muscle's strength.
    public static func domains(for muscle: MuscleGroup) -> [String] {
        switch muscle {
        case .chest: ["horizontal_press", "incline_press"]
        case .shoulders: ["vertical_press", "lateral_raise"]
        case .triceps: ["triceps_extension"]
        case .back: ["vertical_pull", "horizontal_row"]
        case .biceps: ["curl"]
        case .quads: ["squat", "leg_extension"]
        case .hamstrings: ["hinge", "leg_curl"]
        case .glutes: ["hip_thrust", "hinge"]
        case .calves: ["calf_raise"]
        case .core: ["core_flexion"]
        }
    }

    public static func region(for muscle: MuscleGroup) -> StrengthRegion {
        switch muscle {
        case .chest, .shoulders, .triceps: .push
        case .back, .biceps: .pull
        case .quads, .hamstrings, .glutes, .calves: .legs
        case .core: .core
        }
    }

    /// Strength of a muscle relative to the intermediate standard (1.0).
    public static func index(for muscle: MuscleGroup, profile: StrengthProfile) -> Double {
        if muscle == .core { return profile.regionIndex(.core) }
        let values = domains(for: muscle).compactMap { profile.domains[$0]?.relativeToStandard }
        guard !values.isEmpty else { return profile.strengthIndex }
        return values.reduce(0, +) / Double(values.count)
    }

    public static func level(for muscle: MuscleGroup, profile: StrengthProfile) -> StrengthLevel {
        StrengthLevel(index: index(for: muscle, profile: profile))
    }

    /// 0.15…1 for the body map colour (starter = light, very strong = saturated).
    public static func intensities(profile: StrengthProfile) -> [MuscleGroup: Double] {
        Dictionary(uniqueKeysWithValues: MuscleGroup.allCases.map { muscle in
            (muscle, min(1, max(0.15, (index(for: muscle, profile: profile) - 0.3) / 1.3)))
        })
    }

    /// Where the muscle's number comes from (history beats benchmarks beats the estimate).
    public static func source(for muscle: MuscleGroup, profile: StrengthProfile) -> StrengthSource {
        let sources = domains(for: muscle).compactMap { profile.domains[$0]?.source }
        if sources.contains(.history) { return .history }
        if sources.contains(.benchmark) { return .benchmark }
        return .estimated
    }

    /// A typical exercise the user may never have done, with its start weight from the profile.
    public static let exampleExercises: [MuscleGroup: String] = [
        .chest: "Dumbbell Bench Press", .shoulders: "Dumbbell Shoulder Press", .triceps: "Triceps Pushdown",
        .back: "Lat Pulldown", .biceps: "Dumbbell Curl", .quads: "Leg Press", .hamstrings: "Romanian Deadlift",
        .glutes: "Hip Thrust", .calves: "Calf Raise", .core: "Cable Crunch",
    ]

    public struct Example: Hashable, Sendable {
        public var exercise: ExerciseDefinition
        public var weight: Double
        public var reps: Int
        public var source: StrengthSource
    }

    public static func example(for muscle: MuscleGroup, profile: StrengthProfile,
                               library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> Example? {
        guard let name = exampleExercises[muscle], let exercise = library.first(where: { $0.name == name }),
              let weight = profile.workingWeight(for: exercise, reps: exercise.targetReps) else { return nil }
        let source = profile.strength(for: exercise)?.source ?? .estimated
        return Example(exercise: exercise, weight: weight, reps: exercise.targetReps, source: source)
    }

    /// "Bankdrücken 75 kg × 5 → überträgt sich auf alle Druckübungen" – one line per known lift.
    public static func propagationLines(benchmarks: [StrengthBenchmark], library: [ExerciseDefinition] = ExerciseLibrary.exercises,
                                        unit: WeightUnit = .kg) -> [String] {
        benchmarks.compactMap { benchmark in
            guard let exercise = library.first(where: { $0.id == benchmark.exerciseId }), let group = exercise.conversionGroup else { return nil }
            let region = StrengthRegion.allCases.first { $0.domains.contains(group) }
            let target: String = switch region {
            case .push?: "alle Druckübungen"
            case .pull?: "alle Zugübungen"
            case .legs?: "alle Beinübungen"
            case .core?: "die Core-Übungen"
            case nil: "verwandte Übungen"
            }
            return "\(exercise.title) \(SetFormatter.weight(benchmark.weight, unit: unit)) \(unit.symbol) × \(benchmark.reps) → überträgt sich auf \(target)"
        }
    }
}

// MARK: - Strength as a share of the biological limit

public extension StrengthMap {
    /// The biological limit for the body-weight class: twice the intermediate standard
    /// (≈ elite drug-free lifters, e.g. bench ≈ 2.1 × body weight). Practically out of reach.
    static let limitIndex = 2.0
    /// Curve exponent so that the intermediate standard (index 1.0, an average well-trained
    /// lifter) shows as 70 % of the limit: (1/2)^γ = 0.7.
    static let limitCurve = log(0.7) / log(0.5)

    /// 0…100 % of the limit for a strength index (1.0 = intermediate standard).
    static func percentOfLimit(index: Double) -> Double {
        100 * pow(min(1, max(0, index) / limitIndex), limitCurve)
    }

    static func percent(for muscle: MuscleGroup, profile: StrengthProfile) -> Int {
        Int(percentOfLimit(index: index(for: muscle, profile: profile)).rounded())
    }

    /// The limit as a concrete number: 1RM of the muscle's reference lift at 100 %.
    static func limitOneRepMax(for muscle: MuscleGroup, profile: StrengthProfile,
                               library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> (exercise: ExerciseDefinition, kg: Double)? {
        for domain in domains(for: muscle) {
            guard let strength = profile.domains[domain], strength.relativeToStandard > 0,
                  let reference = library.first(where: { $0.conversionGroup == domain && $0.relativeLoad == 1 && $0.isSelectable })
            else { continue }
            let standard = strength.referenceOneRepMax / strength.relativeToStandard
            return (reference, WorkoutMath.roundNearest(standard * limitIndex, step: 2.5))
        }
        return nil
    }

    /// The three main exercises of a muscle (known ones first), all with a weight to estimate.
    static func mainExercises(for muscle: MuscleGroup, library: [ExerciseDefinition] = ExerciseLibrary.exercises,
                              usage: [UUID: ExerciseUsage] = [:]) -> [ExerciseDefinition] {
        let ranked = RecommendationEngine.rankExercises(for: .muscle(muscle), library: library, usage: usage, diversify: false)
            .filter { $0.muscleGroup == muscle }
        let weighted = ranked.filter { $0.unitType == .weightReps && ($0.loadType == .total || $0.loadType == .perHand) }
        return Array((weighted + ranked.filter { !weighted.contains($0) }).prefix(3))
    }

    /// The reference lifts whose numbers define the muscle's strength (what "edit" asks for).
    static func anchorExercises(for muscle: MuscleGroup, library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> [ExerciseDefinition] {
        domains(for: muscle).compactMap { domain in
            library.first { $0.conversionGroup == domain && $0.relativeLoad == 1 && $0.isSelectable && $0.unitType == .weightReps }
        }
    }
}

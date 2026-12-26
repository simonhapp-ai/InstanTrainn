import Foundation

/// Where a strength value comes from – shown to the user so estimates stay honest.
public enum StrengthSource: String, Codable, Hashable, Sendable {
    /// Logged sets in the app (most reliable).
    case history
    /// A value the user entered (onboarding / profile).
    case benchmark
    /// Derived from the user's overall strength level and standards.
    case estimated

    public var displayName: String {
        switch self {
        case .history: "aus deinem Training"
        case .benchmark: "aus deinen Angaben"
        case .estimated: "geschätzt"
        }
    }
}

public enum StrengthLevel: String, Codable, CaseIterable, Hashable, Sendable {
    case starter, foundation, intermediate, strong, veryStrong

    public init(index: Double) {
        switch index {
        case ..<0.6: self = .starter
        case ..<0.85: self = .foundation
        case ..<1.15: self = .intermediate
        case ..<1.45: self = .strong
        default: self = .veryStrong
        }
    }

    public var displayName: String {
        switch self {
        case .starter: "Einsteiger"
        case .foundation: "Grundlagen"
        case .intermediate: "Fortgeschritten"
        case .strong: "Stark"
        case .veryStrong: "Sehr stark"
        }
    }
}

/// Body regions shown in the strength profile.
public enum StrengthRegion: String, CaseIterable, Hashable, Sendable, Identifiable {
    case push, pull, legs, core

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .push: "Drücken"
        case .pull: "Ziehen"
        case .legs: "Beine"
        case .core: "Core"
        }
    }

    public var symbol: String {
        switch self {
        case .push: "arrow.up.forward"
        case .pull: "arrow.down.backward"
        case .legs: "figure.walk"
        case .core: "figure.core.training"
        }
    }

    /// Conversion groups (strength domains) that make up the region.
    public var domains: [String] {
        switch self {
        case .push: ["horizontal_press", "incline_press", "vertical_press", "triceps_extension", "chest_fly", "lateral_raise"]
        case .pull: ["vertical_pull", "horizontal_row", "curl", "rear_delt"]
        case .legs: ["squat", "hinge", "lunge", "hip_thrust", "leg_curl", "leg_extension", "calf_raise"]
        case .core: ["core_flexion"]
        }
    }
}

/// Strength for one movement family, expressed as the estimated one-rep max (total load)
/// of the family's reference exercise (relative load 1.0, e.g. barbell bench press).
public struct DomainStrength: Hashable, Sendable {
    public var domain: String
    public var referenceOneRepMax: Double
    public var source: StrengthSource
    /// Ratio to the "intermediate" standard for this body (1.0 = intermediate).
    public var relativeToStandard: Double
}

public enum CardioLevel: String, CaseIterable, Hashable, Sendable {
    case low, fair, good, excellent, superior

    public var displayName: String {
        switch self {
        case .low: "Ausbaufähig"
        case .fair: "Okay"
        case .good: "Gut"
        case .excellent: "Sehr gut"
        case .superior: "Hervorragend"
        }
    }
}

/// What the app knows about the user's endurance, and how it applies it.
public struct EnduranceProfile: Hashable, Sendable {
    public var benchmarks: EnduranceBenchmarks
    /// Estimated from the 5 km time (Daniels/Gilbert formula). An estimate.
    public var vo2max: Double?
    public var cardioLevel: CardioLevel?
    /// Easy running pace (seconds per km) derived from the 5 km time.
    public var easyPaceSecondsPerKm: Int?
    /// 0…1+, muscular endurance relative to a fit standard (1.0 ≈ good).
    public var muscularEnduranceIndex: Double?

    public var hasData: Bool { !benchmarks.isEmpty }
}

/// The app's model of the user's general strength and endurance. It turns a few known
/// lifts (or just the experience level) into a starting point for *every* exercise.
public struct StrengthProfile: Hashable, Sendable {
    public var domains: [String: DomainStrength]
    /// Overall strength relative to the intermediate standard (median of known domains).
    public var strengthIndex: Double
    public var level: StrengthLevel
    public var bodyWeight: Double
    public var bodyWeightIsKnown: Bool
    public var sex: Sex?
    public var endurance: EnduranceProfile
    /// Number of movement families backed by real data (history or benchmarks).
    public var measuredDomainCount: Int

    public func regionIndex(_ region: StrengthRegion) -> Double {
        let values = region.domains.compactMap { domains[$0]?.relativeToStandard }
        if region == .core, let muscular = endurance.muscularEnduranceIndex {
            return ((values.first ?? strengthIndex) + muscular) / 2
        }
        guard !values.isEmpty else { return strengthIndex }
        return values.reduce(0, +) / Double(values.count)
    }

    public func regionSource(_ region: StrengthRegion) -> StrengthSource {
        let sources = region.domains.compactMap { domains[$0]?.source }
        if sources.contains(.history) { return .history }
        if sources.contains(.benchmark) { return .benchmark }
        return .estimated
    }

    public func strength(for exercise: ExerciseDefinition) -> DomainStrength? {
        exercise.conversionGroup.flatMap { domains[$0] }
    }

    /// Estimated one-rep max for an exercise in its logged unit (per hand for dumbbells).
    public func estimatedOneRepMax(for exercise: ExerciseDefinition) -> Double? {
        guard let domain = strength(for: exercise), let relative = exercise.relativeLoad,
              exercise.unitType == .weightReps, exercise.loadType == .total || exercise.loadType == .perHand
        else { return nil }
        let total = domain.referenceOneRepMax * relative
        return exercise.loadType == .perHand ? total / 2 : total
    }

    /// A working weight for `reps` reps with ~2 reps in reserve, rounded down to the exercise's step.
    public func workingWeight(for exercise: ExerciseDefinition, reps: Int, repsInReserve: Int = 2) -> Double? {
        guard let oneRepMax = estimatedOneRepMax(for: exercise), reps > 0 else { return nil }
        let raw = WorkoutMath.weight(forOneRepMax: oneRepMax, reps: reps + repsInReserve, repScale: exercise.repScale)
        return max(exercise.minimumLoad, WorkoutMath.roundDownToStep(raw, step: exercise.weightStep))
    }

    /// The working range shown everywhere: "8–12 Wdh. schaffst du auf jeden Fall mit X kg".
    public static let workingRange = 8...12

    /// A weight you manage for 8–12 reps for sure: the 12-rep max, rounded down to a real step.
    public func rangeWeight(for exercise: ExerciseDefinition) -> Double? {
        estimatedOneRepMax(for: exercise).map { Self.rangeWeight(oneRepMax: $0, exercise: exercise) }
    }

    public static func rangeWeight(oneRepMax: Double, exercise: ExerciseDefinition) -> Double {
        let raw = WorkoutMath.weight(forOneRepMax: oneRepMax, reps: workingRange.upperBound, repScale: exercise.repScale)
        return max(exercise.minimumLoad, WorkoutMath.roundDownToStep(raw, step: exercise.weightStep))
    }

    /// True when the lightest real load is already more than the estimate (start with the empty bar /
    /// the smallest dumbbell and see how it goes).
    public func startsAtMinimum(_ exercise: ExerciseDefinition) -> Bool {
        guard let oneRepMax = estimatedOneRepMax(for: exercise) else { return false }
        return WorkoutMath.weight(forOneRepMax: oneRepMax, reps: Self.workingRange.upperBound, repScale: exercise.repScale) < exercise.minimumLoad
    }

    /// Target reps (or seconds) for body-weight and hold exercises from the endurance values.
    public func targetReps(for exercise: ExerciseDefinition) -> Int? {
        let bench = endurance.benchmarks
        let defaultFactor = max(0.5, min(1.4, strengthIndex))
        switch exercise.name {
        case "Push-Up":
            return bench.maxPushUps.map { max(3, Int(Double($0) * 0.6)) } ?? Int(12 * defaultFactor)
        case "Pike Push-Up":
            return bench.maxPushUps.map { max(3, Int(Double($0) * 0.3)) } ?? Int(6 * defaultFactor)
        case "Dips":
            return bench.maxPushUps.map { max(3, Int(Double($0) * 0.35)) } ?? Int(8 * defaultFactor)
        case "Pull-Up":
            return bench.maxPullUps.map { max(1, Int(Double($0) * 0.6)) } ?? max(1, Int(5 * defaultFactor))
        case "Chin-Up":
            return bench.maxPullUps.map { max(1, Int(Double($0) * 0.7)) } ?? max(1, Int(6 * defaultFactor))
        case "Inverted Row":
            return bench.maxPullUps.map { max(5, Int(Double($0) * 1.2) + 4) } ?? Int(10 * defaultFactor)
        case "Plank":
            return bench.plankSeconds.map { max(20, Int(Double($0) * 0.6) / 5 * 5) } ?? 40
        case "Side Plank":
            return bench.plankSeconds.map { max(15, Int(Double($0) * 0.4) / 5 * 5) } ?? 30
        default:
            return nil
        }
    }

    /// One human-readable line that shows how the profile applies to an exercise.
    public func explanation(for exercise: ExerciseDefinition, library: (UUID) -> ExerciseDefinition? = ExerciseLibrary.exercise(id:)) -> String? {
        guard let domain = strength(for: exercise) else { return nil }
        let reference = ExerciseLibrary.exercises.first { $0.conversionGroup == domain.domain && $0.relativeLoad == 1.0 }
        let referenceName = reference?.title ?? "Referenzübung"
        let value = SetFormatter.weight(WorkoutMath.roundNearest(domain.referenceOneRepMax, step: 0.5))
        return "\(referenceName)-Niveau ≈ \(value) kg (1RM, \(domain.source.displayName))"
    }
}

public enum StrengthProfileBuilder {
    /// Estimated 1RM of the reference exercise per body weight for the "intermediate" standard (male).
    /// Rough population standards – good enough for a starting point, never presented as exact.
    /// Isolation lifts with dumbbells are stored as the total of both hands (the per-hand value × 2),
    /// e.g. lateral raise ≈ 0.17 × body weight *per dumbbell* for an intermediate lifter.
    public static let intermediateStandards: [String: Double] = [
        "horizontal_press": 1.05, "incline_press": 0.9, "vertical_press": 0.65,
        "vertical_pull": 0.95, "horizontal_row": 0.95,
        "squat": 1.4, "hinge": 1.7, "lunge": 0.55, "hip_thrust": 1.6,
        "curl": 0.5, "triceps_extension": 0.6, "lateral_raise": 0.34, "rear_delt": 0.26, "chest_fly": 0.4,
        "leg_curl": 0.7, "leg_extension": 1.0, "calf_raise": 1.25, "core_flexion": 0.6,
    ]

    /// Movement families that share most of their strength (a bench value says a lot about the
    /// incline press, a little about rows and not much about squats).
    static let families: [[String]] = [
        ["horizontal_press", "incline_press", "vertical_press", "chest_fly", "triceps_extension", "lateral_raise"],
        ["vertical_pull", "horizontal_row", "curl", "rear_delt"],
        ["squat", "lunge", "leg_extension", "calf_raise"],
        ["hinge", "hip_thrust", "leg_curl"],
        ["core_flexion"],
    ]

    /// How much a known value in `known` says about `domain` (1 = the same family member).
    static func affinity(_ domain: String, _ known: String) -> Double {
        if domain == known { return 1 }
        guard let a = families.firstIndex(where: { $0.contains(domain) }),
              let b = families.firstIndex(where: { $0.contains(known) }) else { return 0.3 }
        if a == b { return 0.8 }
        let upper: Set<Int> = [0, 1]
        let lower: Set<Int> = [2, 3]
        if (upper.contains(a) && upper.contains(b)) || (lower.contains(a) && lower.contains(b)) { return 0.55 }
        return 0.3
    }

    /// Weight of the experience prior against measured values (lower = data wins faster).
    static let priorWeight = 0.5

    static let lowerBodyDomains: Set<String> = ["squat", "hinge", "lunge", "hip_thrust", "leg_curl", "leg_extension", "calf_raise"]

    static func sexFactor(_ sex: Sex?, domain: String) -> Double {
        let lower = lowerBodyDomains.contains(domain)
        switch sex {
        case .male: return 1
        case .female: return lower ? 0.75 : 0.65
        case .diverse, nil: return lower ? 0.875 : 0.825
        }
    }

    static func defaultBodyWeight(_ sex: Sex?) -> Double {
        switch sex {
        case .male: 80
        case .female: 65
        case .diverse, nil: 75
        }
    }

    /// - Parameters:
    ///   - performances: logged history (newest data wins over benchmarks).
    ///   - benchmarks: lifts the user entered.
    public static func build(
        library: [ExerciseDefinition] = ExerciseLibrary.exercises,
        performances: [ExercisePerformance],
        benchmarks: [StrengthBenchmark],
        endurance: EnduranceBenchmarks?,
        bodyWeight: Double?,
        sex: Sex?,
        experience: ExperienceLevel?,
        age: Int? = nil,
        now: Date = .now
    ) -> StrengthProfile {
        let index = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let weight = bodyWeight ?? defaultBodyWeight(sex)

        /// Reps in reserve count as reps: 80 kg × 8 with "2 more" ≈ a 10-rep max.
        func referenceOneRepMax(_ exercise: ExerciseDefinition, weight: Double, reps: Int, rir: Int? = nil) -> Double? {
            guard let relative = exercise.relativeLoad, relative > 0, exercise.conversionGroup != nil,
                  exercise.unitType == .weightReps, exercise.loadType == .total || exercise.loadType == .perHand,
                  reps > 0, reps <= 15, weight > 0 else { return nil }
            let effective = min(WorkoutMath.maxRepsForEstimate, reps + max(0, min(rir ?? 0, 5)))
            let total = WorkoutMath.estimatedOneRepMax(weight: weight, reps: effective, repScale: exercise.repScale) * exercise.loadType.totalLoadMultiplier
            return total / relative
        }

        // 1. History: best recent estimate per domain (last 8 weeks; older data counts 10 % less).
        //    One session = one value (its best set); a single outlier session can't dominate.
        var samples: [String: [Double]] = [:]
        let recentCutoff = now.addingTimeInterval(-56 * 86_400)
        let oldestCutoff = now.addingTimeInterval(-365 * 86_400)
        for performance in performances where performance.date >= oldestCutoff {
            guard let exercise = index[performance.exerciseId], let group = exercise.conversionGroup else { continue }
            let decay = performance.date >= recentCutoff ? 1.0 : 0.9
            let best = performance.sets.compactMap { referenceOneRepMax(exercise, weight: $0.weight, reps: $0.reps, rir: $0.rir) }.max()
            if let best { samples[group, default: []].append(best * decay) }
        }
        let fromHistory = samples.mapValues(robustBest)

        // 2. Benchmarks the user entered.
        var fromBenchmarks: [String: Double] = [:]
        for benchmark in benchmarks {
            guard let exercise = index[benchmark.exerciseId], let group = exercise.conversionGroup,
                  let value = referenceOneRepMax(exercise, weight: benchmark.weight, reps: benchmark.reps) else { continue }
            fromBenchmarks[group] = max(fromBenchmarks[group] ?? 0, value)
        }

        // 3. Overall index = median of known ratios to the standard; otherwise the experience prior.
        func standard(_ domain: String) -> Double? {
            intermediateStandards[domain].map { $0 * weight * sexFactor(sex, domain: domain) }
        }
        var known: [String: (Double, StrengthSource)] = [:]
        for (domain, value) in fromBenchmarks { known[domain] = (value, .benchmark) }
        for (domain, value) in fromHistory { known[domain] = (value, .history) } // history wins
        let ratios = known.compactMap { domain, entry in standard(domain).map { entry.0 / $0 } }.sorted()
        let strengthIndex: Double
        if ratios.isEmpty {
            strengthIndex = (experience ?? .underOneYear).strengthPrior
        } else {
            let middle = ratios.count / 2
            strengthIndex = ratios.count.isMultiple(of: 2) ? (ratios[middle - 1] + ratios[middle]) / 2 : ratios[middle]
        }

        // 4. Every domain gets a value: known, or the experience prior moved towards the known values
        //    of related families (geometric mean weighted by affinity – one lift can't swing everything).
        let prior = (experience ?? .underOneYear).strengthPrior
        let knownRatios: [(String, Double)] = known.compactMap { domain, entry in
            standard(domain).map { (domain, entry.0 / $0) }
        }
        var domains: [String: DomainStrength] = [:]
        for (domain, _) in intermediateStandards {
            guard let standardValue = standard(domain) else { continue }
            if let entry = known[domain] {
                domains[domain] = DomainStrength(domain: domain, referenceOneRepMax: entry.0, source: entry.1,
                                                 relativeToStandard: entry.0 / standardValue)
            } else {
                var weightSum = priorWeight
                var logSum = priorWeight * log(prior)
                for (knownDomain, ratio) in knownRatios where ratio > 0 {
                    let weight = affinity(domain, knownDomain)
                    weightSum += weight
                    logSum += weight * log(ratio)
                }
                let ratio = exp(logSum / weightSum)
                domains[domain] = DomainStrength(domain: domain, referenceOneRepMax: standardValue * ratio,
                                                 source: .estimated, relativeToStandard: ratio)
            }
        }

        return StrengthProfile(
            domains: domains,
            strengthIndex: strengthIndex,
            level: StrengthLevel(index: strengthIndex),
            bodyWeight: weight,
            bodyWeightIsKnown: bodyWeight != nil,
            sex: sex,
            endurance: enduranceProfile(endurance ?? EnduranceBenchmarks(), sex: sex, age: age),
            measuredDomainCount: known.count
        )
    }

    /// The best value, unless it is a lone outlier: with 3+ samples, a best value more than 25 %
    /// above the runner-up (typo, wrong unit) is replaced by the runner-up.
    public static func robustBest(_ values: [Double]) -> Double {
        let sorted = values.sorted(by: >)
        guard let best = sorted.first else { return 0 }
        guard sorted.count >= 3, sorted[1] > 0, best > sorted[1] * 1.25 else { return best }
        return sorted[1]
    }

    // MARK: Endurance

    /// VO2max from a 5 km race time (Daniels & Gilbert). An estimate, not a lab value.
    public static func vo2max(fiveKSeconds: Int) -> Double? {
        guard fiveKSeconds >= 600, fiveKSeconds <= 4_800 else { return nil }
        let minutes = Double(fiveKSeconds) / 60
        let velocity = 5_000 / minutes // m/min
        let vo2 = -4.60 + 0.182258 * velocity + 0.000104 * velocity * velocity
        let fraction = 0.8 + 0.1894393 * exp(-0.012778 * minutes) + 0.2989558 * exp(-0.1932605 * minutes)
        return (vo2 / fraction * 10).rounded() / 10
    }

    static func cardioLevel(vo2max: Double, sex: Sex?, age: Int?) -> CardioLevel {
        let ageShift = 0.3 * Double(max(0, (age ?? 30) - 30))
        let sexShift: Double = sex == .female ? 6 : (sex == .male ? 0 : 3)
        let adjusted = vo2max + ageShift + sexShift
        switch adjusted {
        case ..<35: return .low
        case ..<42: return .fair
        case ..<48: return .good
        case ..<54: return .excellent
        default: return .superior
        }
    }

    static func enduranceProfile(_ benchmarks: EnduranceBenchmarks, sex: Sex?, age: Int?) -> EnduranceProfile {
        let vo2 = benchmarks.fiveKSeconds.flatMap(vo2max(fiveKSeconds:))
        let easyPace = benchmarks.fiveKSeconds.map { Int((Double($0) / 5 * 1.22).rounded()) }
        // Muscular endurance vs. "good" standards (scaled for women).
        let scale = sex == .female ? 0.6 : (sex == .male ? 1 : 0.8)
        var ratios: [Double] = []
        if let pushUps = benchmarks.maxPushUps { ratios.append(Double(pushUps) / (35 * scale)) }
        if let pullUps = benchmarks.maxPullUps { ratios.append(Double(pullUps) / (10 * (sex == .female ? 0.4 : scale))) }
        if let plank = benchmarks.plankSeconds { ratios.append(Double(plank) / 120) }
        let muscular = ratios.isEmpty ? nil : min(2, ratios.reduce(0, +) / Double(ratios.count))
        return EnduranceProfile(
            benchmarks: benchmarks,
            vo2max: vo2,
            cardioLevel: vo2.map { cardioLevel(vo2max: $0, sex: sex, age: age) },
            easyPaceSecondsPerKm: easyPace,
            muscularEnduranceIndex: muscular
        )
    }
}

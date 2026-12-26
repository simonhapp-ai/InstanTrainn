import Foundation

/// A seeded heuristic: total load on `targetExercise` ≈ total load on `sourceExercise` × `factor`.
public struct ConversionRule: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sourceExercise: UUID
    public var targetExercise: UUID
    public var factor: Double
    public var confidence: Double
    public var description: String

    public init(id: UUID, sourceExercise: UUID, targetExercise: UUID, factor: Double, confidence: Double, description: String) {
        self.id = id
        self.sourceExercise = sourceExercise
        self.targetExercise = targetExercise
        self.factor = factor
        self.confidence = confidence
        self.description = description
    }

    enum CodingKeys: String, CodingKey {
        case id, factor, confidence, description
        case sourceExercise = "source_exercise"
        case targetExercise = "target_exercise"
    }
}

public struct ConversionFactor: Hashable, Sendable {
    public enum Origin: String, Hashable, Sendable {
        case rule, inverseRule, conversionGroup, personal
    }

    /// Factor actually used (may include personal adjustment).
    public var value: Double
    /// Factor before personal adjustment.
    public var baseValue: Double
    public var confidence: Double
    public var origin: Origin
    public var note: String?

    public init(value: Double, baseValue: Double, confidence: Double, origin: Origin, note: String? = nil) {
        self.value = value
        self.baseValue = baseValue
        self.confidence = confidence
        self.origin = origin
        self.note = note
    }
}

/// A suggested starting point for an exercise. Never a fact – always editable.
public struct StartingSuggestion: Hashable, Sendable {
    public enum Basis: Hashable, Sendable {
        /// The target exercise has its own history; it always wins over conversion.
        case ownHistory(lastDate: Date, lastSets: [LoggedSet])
        /// Estimated from another exercise.
        case conversion(sourceExerciseId: UUID, sourceSet: LoggedSet, factor: ConversionFactor)
        /// Estimated from the user's general strength / endurance profile.
        case strengthProfile(referenceOneRepMax: Double?, source: StrengthSource)
        /// Nothing to go on.
        case none
    }

    public var weight: Double?
    public var reps: Int?
    public var basis: Basis

    public init(weight: Double?, reps: Int?, basis: Basis) {
        self.weight = weight
        self.reps = reps
        self.basis = basis
    }

    public var isEstimate: Bool {
        switch basis {
        case .conversion, .strengthProfile: true
        case .ownHistory, .none: false
        }
    }

    public var conversionFactor: ConversionFactor? {
        if case .conversion(_, _, let factor) = basis { return factor }
        return nil
    }
}

/// Estimates starting weights when switching between exercises.
/// Priority: own history of the target exercise → seeded rule → inverse rule →
/// same conversion group (relative loads) → nothing.
///
/// Seeded rules are already conservative. Everything derived from them (inverse rules,
/// conversion groups) gets an extra 10 % safety margin, so a switch in a full gym never
/// starts too heavy – adding weight after one set is easy, recovering from an overload isn't.
public enum ConversionEngine {
    /// Minimum number of personal samples before the personal factor influences suggestions.
    public static let minimumPersonalSamples = 2
    /// Applied to derived (non-seeded) factors.
    public static let derivedSafetyMargin = 0.9

    public static func canConvert(from source: ExerciseDefinition, to target: ExerciseDefinition) -> Bool {
        let excluded: Set<LoadType> = [.assistance]
        return !excluded.contains(source.loadType) && !excluded.contains(target.loadType)
            && source.unitType != .duration && target.unitType != .duration
            && source.id != target.id
    }

    public static func factor(
        from source: ExerciseDefinition,
        to target: ExerciseDefinition,
        rules: [ConversionRule],
        personal: ConversionPreference? = nil
    ) -> ConversionFactor? {
        guard canConvert(from: source, to: target) else { return nil }

        var base: ConversionFactor?
        if let rule = rules.first(where: { $0.sourceExercise == source.id && $0.targetExercise == target.id }) {
            base = ConversionFactor(value: rule.factor, baseValue: rule.factor, confidence: rule.confidence,
                                    origin: .rule, note: rule.description)
        } else if let rule = rules.first(where: { $0.sourceExercise == target.id && $0.targetExercise == source.id }),
                  rule.factor > 0 {
            let value = 1 / rule.factor * derivedSafetyMargin
            base = ConversionFactor(value: value, baseValue: value, confidence: rule.confidence * 0.9,
                                    origin: .inverseRule, note: rule.description)
        } else if let group = source.conversionGroup, group == target.conversionGroup,
                  let sourceLoad = source.relativeLoad, let targetLoad = target.relativeLoad, sourceLoad > 0 {
            let value = targetLoad / sourceLoad * derivedSafetyMargin
            base = ConversionFactor(value: value, baseValue: value, confidence: 0.4, origin: .conversionGroup,
                                    note: "Ähnliche Bewegung – grobe, vorsichtige Schätzung")
        }

        guard let personal, personal.sampleCount >= minimumPersonalSamples, personal.personalFactor > 0,
              personal.sourceExercise == source.id, personal.targetExercise == target.id
        else { return base }

        // base factor + personal adjustment, weighted by how much data we have.
        let weight = min(1, Double(personal.sampleCount) / 4)
        guard let base else {
            return ConversionFactor(value: personal.personalFactor, baseValue: personal.personalFactor,
                                    confidence: 0.5, origin: .personal, note: "Aus deinen bisherigen Wechseln")
        }
        let blended = base.value + (personal.personalFactor - base.value) * weight
        return ConversionFactor(value: blended, baseValue: base.value, confidence: max(base.confidence, 0.5),
                                origin: .personal, note: "An deine bisherigen Wechsel angepasst")
    }

    /// Converts a logged weight of `source` into a starting weight for `target`
    /// (per hand for dumbbells), rounded down to the target's increment.
    public static func convertWeight(
        _ weight: Double,
        from source: ExerciseDefinition,
        to target: ExerciseDefinition,
        factor: Double
    ) -> Double? {
        let sourceTotal = weight * source.loadType.totalLoadMultiplier
        guard sourceTotal > 0, factor > 0 else { return nil }
        let targetTotal = sourceTotal * factor
        let targetLogged = target.loadType == .perHand ? targetTotal / 2 : targetTotal
        let step = target.weightStep
        return max(step, WorkoutMath.roundDown(targetLogged, step: step))
    }

    /// Starting point from the general strength profile (exercise never done, nothing to convert from).
    public static func profileStart(for exercise: ExerciseDefinition, profile: StrengthProfile) -> StartingSuggestion? {
        if let weight = profile.workingWeight(for: exercise, reps: exercise.targetReps) {
            return StartingSuggestion(
                weight: weight, reps: exercise.targetReps,
                basis: .strengthProfile(referenceOneRepMax: profile.strength(for: exercise)?.referenceOneRepMax,
                                        source: profile.strength(for: exercise)?.source ?? .estimated)
            )
        }
        if let reps = profile.targetReps(for: exercise) {
            return StartingSuggestion(weight: 0, reps: reps, basis: .strengthProfile(referenceOneRepMax: nil, source: .estimated))
        }
        return nil
    }

    public static func suggestStart(
        for target: ExerciseDefinition,
        switchingFrom source: ExerciseDefinition?,
        sourceSet: LoggedSet?,
        targetLastPerformance: ExercisePerformance?,
        rules: [ConversionRule],
        personal: ConversionPreference? = nil,
        profile: StrengthProfile? = nil
    ) -> StartingSuggestion {
        // 1. Own history always wins.
        if let last = targetLastPerformance, !last.sets.isEmpty {
            let progression = ProgressionEngine.suggestNextWeight(lastSets: last.sets, exercise: target)
            return StartingSuggestion(
                weight: progression?.weight ?? last.topSet?.weight,
                reps: progression?.reps ?? last.topSet?.reps,
                basis: .ownHistory(lastDate: last.date, lastSets: last.sets)
            )
        }
        // 2. Estimate from the exercise we switched away from.
        if let source, let sourceSet,
           let factor = factor(from: source, to: target, rules: rules, personal: personal),
           let weight = convertWeight(sourceSet.weight, from: source, to: target, factor: factor.value) {
            let reps = min(max(sourceSet.reps, target.repRange.lowerBound), target.repRange.upperBound)
            return StartingSuggestion(
                weight: weight,
                reps: reps,
                basis: .conversion(sourceExerciseId: source.id, sourceSet: sourceSet, factor: factor)
            )
        }
        // 3. General strength profile.
        if let profile, let suggestion = profileStart(for: target, profile: profile) {
            return suggestion
        }
        return StartingSuggestion(weight: nil, reps: nil, basis: .none)
    }

    /// The factor the user effectively chose, used for personal learning.
    public static func observedFactor(
        sourceSet: LoggedSet,
        source: ExerciseDefinition,
        chosenWeight: Double,
        target: ExerciseDefinition
    ) -> Double? {
        let sourceTotal = sourceSet.weight * source.loadType.totalLoadMultiplier
        let targetTotal = chosenWeight * target.loadType.totalLoadMultiplier
        guard sourceTotal > 0, targetTotal > 0 else { return nil }
        return targetTotal / sourceTotal
    }

    /// Running mean of observed factors. No ML – just an average.
    public static func updatedPreference(
        existing: ConversionPreference?,
        userId: UUID,
        source: UUID,
        target: UUID,
        observedFactor: Double,
        now: Date = .now
    ) -> ConversionPreference {
        guard var preference = existing else {
            return ConversionPreference(
                id: StableUUID.make("conversion-preference:\(userId):\(source):\(target)"),
                userId: userId, sourceExercise: source, targetExercise: target,
                personalFactor: observedFactor, sampleCount: 1, createdAt: now, updatedAt: now
            )
        }
        let count = Double(preference.sampleCount)
        preference.personalFactor = (preference.personalFactor * count + observedFactor) / (count + 1)
        preference.sampleCount += 1
        preference.updatedAt = now
        return preference
    }
}

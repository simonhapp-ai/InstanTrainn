import XCTest
@testable import InstanTrainKit

final class ConversionTests: XCTestCase {
    let rules = ExerciseLibrary.conversionRules

    func testBarbellToDumbbellConversionMatchesSpec() throws {
        // 80 kg barbell → 56 kg total (conservative 70 %) → 28 kg per hand.
        let factor = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.dbBench, rules: rules))
        XCTAssertEqual(factor.value, 0.7)
        XCTAssertEqual(factor.origin, .rule)
        XCTAssertEqual(ConversionEngine.convertWeight(80, from: Fixtures.bench, to: Fixtures.dbBench, factor: factor.value), 28)
        // Acceptance flow: today's 82.5 kg bench → 28 kg / hand (rounded down to the 2 kg step).
        XCTAssertEqual(ConversionEngine.convertWeight(82.5, from: Fixtures.bench, to: Fixtures.dbBench, factor: factor.value), 28)
    }

    func testInverseRuleIsUsedForReverseDirection() throws {
        let factor = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.dbBench, to: Fixtures.bench, rules: rules))
        XCTAssertEqual(factor.origin, .inverseRule)
        // Inverse of a conservative rule would overshoot – derived factors get a 10 % margin.
        XCTAssertEqual(factor.value, 1 / 0.7 * 0.9, accuracy: 0.0001)
        XCTAssertEqual(ConversionEngine.convertWeight(30, from: Fixtures.dbBench, to: Fixtures.bench, factor: factor.value), 75)
    }

    func testConversionGroupFallback() throws {
        let cableRow = ExerciseLibrary.exercise(named: "Seated Cable Row")!
        let chestSupported = ExerciseLibrary.exercise(named: "Chest Supported Row")!
        let factor = try XCTUnwrap(ConversionEngine.factor(from: cableRow, to: chestSupported, rules: rules))
        XCTAssertEqual(factor.origin, .conversionGroup)
        XCTAssertEqual(factor.value, 0.9 * 0.9, accuracy: 0.0001)
        XCTAssertLessThan(factor.confidence, 0.5)
        XCTAssertEqual(factor.note, "Ähnliche Bewegung – grobe, vorsichtige Schätzung")
    }

    func testNoConversionAcrossUnrelatedExercises() {
        XCTAssertNil(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.legPress, rules: rules))
        XCTAssertNil(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.assistedPullUp, rules: rules))
    }

    func testOwnHistoryAlwaysWinsOverConversion() {
        let ownHistory = Fixtures.performance(Fixtures.dbBench, [(32, 10)], day: 5)
        let suggestion = ConversionEngine.suggestStart(
            for: Fixtures.dbBench, switchingFrom: Fixtures.bench,
            sourceSet: LoggedSet(setNumber: 1, weight: 82.5, reps: 10),
            targetLastPerformance: ownHistory, rules: rules
        )
        XCTAssertFalse(suggestion.isEstimate)
        guard case .ownHistory = suggestion.basis else { return XCTFail("Expected own history") }
        XCTAssertEqual(suggestion.weight, 34) // 32 × 10 reached target → +2 kg
    }

    func testConversionIsMarkedAsEstimateAndKeepsSourceUntouched() throws {
        let sourceSet = LoggedSet(setNumber: 2, weight: 82.5, reps: 10)
        let suggestion = ConversionEngine.suggestStart(
            for: Fixtures.dbBench, switchingFrom: Fixtures.bench, sourceSet: sourceSet,
            targetLastPerformance: nil, rules: rules
        )
        XCTAssertTrue(suggestion.isEstimate)
        XCTAssertEqual(suggestion.weight, 28)
        XCTAssertEqual(suggestion.reps, 10)
        XCTAssertEqual(sourceSet.weight, 82.5, "Source data must stay unchanged")
        guard case .conversion(let sourceId, let usedSet, let factor) = suggestion.basis else {
            return XCTFail("Expected conversion")
        }
        XCTAssertEqual(sourceId, Fixtures.bench.id)
        XCTAssertEqual(usedSet, sourceSet)
        XCTAssertEqual(factor.value, 0.7)
    }

    func testNoSuggestionWithoutSourceOrHistory() {
        let suggestion = ConversionEngine.suggestStart(
            for: Fixtures.dbBench, switchingFrom: nil, sourceSet: nil, targetLastPerformance: nil, rules: rules
        )
        XCTAssertNil(suggestion.weight)
        XCTAssertEqual(suggestion.basis, .none)
    }

    func testPersonalLearningAdjustsFactorAfterEnoughSamples() throws {
        let userId = UUID()
        let sourceSet = LoggedSet(setNumber: 1, weight: 80, reps: 10)
        // User picks 26 kg / hand instead of the suggested 28.
        let observed = try XCTUnwrap(ConversionEngine.observedFactor(
            sourceSet: sourceSet, source: Fixtures.bench, chosenWeight: 26, target: Fixtures.dbBench
        ))
        XCTAssertEqual(observed, 0.65, accuracy: 0.0001)

        let first = ConversionEngine.updatedPreference(
            existing: nil, userId: userId, source: Fixtures.bench.id, target: Fixtures.dbBench.id, observedFactor: observed
        )
        // One sample is not enough to change suggestions.
        let unchanged = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.dbBench, rules: rules, personal: first))
        XCTAssertEqual(unchanged.value, 0.7)

        let second = ConversionEngine.updatedPreference(
            existing: first, userId: userId, source: Fixtures.bench.id, target: Fixtures.dbBench.id, observedFactor: observed
        )
        XCTAssertEqual(second.sampleCount, 2)
        XCTAssertEqual(second.id, first.id, "Preference ids are stable for idempotent sync")
        let adjusted = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.dbBench, rules: rules, personal: second))
        XCTAssertEqual(adjusted.origin, .personal)
        XCTAssertEqual(adjusted.baseValue, 0.7)
        XCTAssertEqual(adjusted.value, 0.675, accuracy: 0.0001) // 0.7 + (0.65 − 0.7) × 0.5
    }

    func testBenchToInclineDumbbellIsConservative() throws {
        // Full gym: barbell bench 100 kg → incline dumbbells start at 28 kg per hand (56 % total).
        let incline = ExerciseLibrary.exercise(named: "Incline Dumbbell Press")!
        let factor = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: incline, rules: rules))
        XCTAssertEqual(factor.origin, .rule)
        XCTAssertEqual(ConversionEngine.convertWeight(100, from: Fixtures.bench, to: incline, factor: factor.value), 28)
    }

    /// Switching A → B → A must never end heavier than where it started.
    func testEveryRoundTripIsConservative() throws {
        let library = ExerciseLibrary.exercises
        for rule in rules {
            let source = try XCTUnwrap(library.first { $0.id == rule.sourceExercise })
            let target = try XCTUnwrap(library.first { $0.id == rule.targetExercise })
            let there = try XCTUnwrap(ConversionEngine.factor(from: source, to: target, rules: rules))
            let back = try XCTUnwrap(ConversionEngine.factor(from: target, to: source, rules: rules))
            XCTAssertLessThanOrEqual(there.value * back.value, 1.0001, "\(source.name) ↔ \(target.name)")
            XCTAssertTrue(rule.factor > 0.3 && rule.factor <= 1.5, "\(source.name) → \(target.name): \(rule.factor)")
            XCTAssertFalse(rule.description.isEmpty)
            XCTAssertTrue(source.isSelectable && target.isSelectable)
        }
    }
}

final class RecommendationTests: XCTestCase {
    let library = ExerciseLibrary.exercises

    func testPushWithoutHistoryStartsWithChestCompoundAndStaysInFocus() {
        let ranked = RecommendationEngine.rankExercises(for: .push, library: library, usage: [:], now: Fixtures.date(26))
        XCTAssertEqual(ranked.first?.muscleGroup, .chest)
        XCTAssertTrue(ranked.first?.isCompound ?? false)
        XCTAssertTrue(ranked.allSatisfy { [.chest, .shoulders, .triceps].contains($0.muscleGroup) })
        XCTAssertFalse(ranked.contains { $0.movementPattern == .rearDeltFly })
        // Diversity: the first five are not all chest exercises.
        XCTAssertGreaterThan(Set(ranked.prefix(5).map(\.muscleGroup)).count, 1)
    }

    func testPersonalHistoryIsPrioritised() {
        let usage: [UUID: ExerciseUsage] = [
            Fixtures.machinePress.id: ExerciseUsage(sessionCount: 8, lastUsed: Fixtures.date(24)),
        ]
        let ranked = RecommendationEngine.rankExercises(for: .push, library: library, usage: usage, now: Fixtures.date(26))
        XCTAssertEqual(ranked.first?.id, Fixtures.machinePress.id)
    }

    func testRankingIsDeterministic() {
        let a = RecommendationEngine.rankExercises(for: .fullBody, library: library, usage: [:], now: Fixtures.date(26))
        let b = RecommendationEngine.rankExercises(for: .fullBody, library: library, usage: [:], now: Fixtures.date(26))
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertTrue(a.allSatisfy(\.isCompound))
    }

    func testExcludedExercisesAreSkipped() {
        let ranked = RecommendationEngine.rankExercises(
            for: .push, library: library, usage: [:], excluding: [Fixtures.bench.id], now: Fixtures.date(26)
        )
        XCTAssertFalse(ranked.contains { $0.id == Fixtures.bench.id })
    }

    func testSingleMuscleFocus() {
        let ranked = RecommendationEngine.rankExercises(for: .muscle(.biceps), library: library, usage: [:])
        XCTAssertFalse(ranked.isEmpty)
        XCTAssertTrue(ranked.allSatisfy { $0.muscleGroup == .biceps })
    }

    func testAlternativesPreferSameConversionGroup() {
        let alternatives = RecommendationEngine.alternatives(for: Fixtures.machinePress, library: library, usage: [:])
        // The library has several presses now: the closest ones all come from the same conversion group.
        XCTAssertTrue(alternatives.prefix(3).allSatisfy { $0.conversionGroup == Fixtures.machinePress.conversionGroup })
        XCTAssertTrue(alternatives.prefix(6).map(\.name).contains("Bench Press"))
        XCTAssertFalse(alternatives.contains { $0.id == Fixtures.machinePress.id })
    }
}

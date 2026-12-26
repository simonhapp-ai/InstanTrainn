import XCTest
@testable import InstanTrainKit

final class HistoryTests: XCTestCase {
    func testLastPerformanceReturnsMostRecentSessionWithSets() {
        let older = Fixtures.performance(Fixtures.bench, [(77.5, 10), (75, 10)], day: 5)
        let last = Fixtures.performance(Fixtures.bench, [(80, 10), (80, 9), (75, 10)], day: 12)
        let other = Fixtures.performance(Fixtures.latPulldown, [(65, 10)], day: 14)
        let empty = ExercisePerformance(workoutId: UUID(), exerciseId: Fixtures.bench.id, date: Fixtures.date(13), sets: [])

        let result = HistoryEngine.lastPerformance(for: Fixtures.bench.id, in: [older, last, other, empty])

        XCTAssertEqual(result?.date, Fixtures.date(12))
        XCTAssertEqual(result?.sets.map(\.weight), [80, 80, 75])
        XCTAssertEqual(result?.sets.map(\.reps), [10, 9, 10])
    }

    func testLastPerformanceExcludesActiveWorkout() {
        let active = UUID()
        let last = Fixtures.performance(Fixtures.bench, [(80, 10)], day: 12)
        let today = Fixtures.performance(Fixtures.bench, [(82.5, 10)], day: 26, workoutId: active)

        let result = HistoryEngine.lastPerformance(for: Fixtures.bench.id, in: [last, today], excludingWorkout: active)

        XCTAssertEqual(result?.sets.first?.weight, 80)
    }

    func testLastPerformanceIsNilWithoutHistory() {
        XCTAssertNil(HistoryEngine.lastPerformance(for: Fixtures.bench.id, in: []))
    }

    func testBestRecentUsesEstimatedOneRepMax() {
        let a = Fixtures.performance(Fixtures.bench, [(80, 10), (85, 3)], day: 5)
        let b = Fixtures.performance(Fixtures.bench, [(82.5, 10)], day: 12)
        let best = HistoryEngine.bestRecentSet(for: Fixtures.bench.id, in: [a, b])
        XCTAssertEqual(best?.weight, 82.5)
        XCTAssertEqual(best?.reps, 10)
    }

    func testPersonalBestsKeepHeaviestAndE1RMSeparate() {
        let a = Fixtures.performance(Fixtures.bench, [(90, 2)], day: 5)
        let b = Fixtures.performance(Fixtures.bench, [(82.5, 10)], day: 12)
        let bests = HistoryEngine.personalBests(for: Fixtures.bench.id, in: [a, b])
        XCTAssertEqual(bests.heaviestSet?.weight, 90)
        XCTAssertEqual(bests.bestEstimatedOneRepMax?.weight, 82.5)
        XCTAssertEqual(bests.estimatedOneRepMax ?? 0, 110, accuracy: 0.001)
    }

    func testUsageCountsOneSessionPerWorkout() {
        let workout = UUID()
        let a = Fixtures.performance(Fixtures.bench, [(80, 10)], day: 5, workoutId: workout)
        let b = Fixtures.performance(Fixtures.bench, [(80, 8)], day: 5, workoutId: workout)
        let c = Fixtures.performance(Fixtures.bench, [(80, 10)], day: 12)
        let usage = HistoryEngine.usageStats([a, b, c])
        XCTAssertEqual(usage[Fixtures.bench.id]?.sessionCount, 2)
        XCTAssertEqual(usage[Fixtures.bench.id]?.lastUsed, Fixtures.date(12))
    }

    func testProgressDescription() {
        let previous = Fixtures.performance(Fixtures.bench, [(80, 10)], day: 5)
        let heavier = Fixtures.performance(Fixtures.bench, [(82.5, 10)], day: 12)
        let moreReps = Fixtures.performance(Fixtures.bench, [(80, 11)], day: 12)
        XCTAssertEqual(HistoryEngine.progressDescription(today: heavier, previous: previous), .weight(2.5))
        XCTAssertEqual(HistoryEngine.progressDescription(today: moreReps, previous: previous), .reps(1))
        XCTAssertEqual(ProgressDelta.weight(2.5).text(), "+2,5 kg")
        XCTAssertEqual(ProgressDelta.reps(1).text(), "+1 Wdh.")
        XCTAssertNil(HistoryEngine.progressDescription(today: heavier, previous: nil))
    }
}

final class ProgressionTests: XCTestCase {
    func testDoubleProgressionIncreasesOnlyWhenEveryWorkingSetReachedTheTop() {
        // Bench: compound, 6–10. Both sets at 80 kg reached 10 → +2,5 kg, back to 6 reps.
        // The lighter back-off set (75 kg) doesn't count as a working set.
        let suggestion = ProgressionEngine.suggestNextWeight(
            lastSets: Fixtures.sets([(80, 10), (80, 10), (75, 8)]), exercise: Fixtures.bench
        )
        XCTAssertEqual(suggestion?.weight, 82.5)
        XCTAssertEqual(suggestion?.reps, 6)
        XCTAssertEqual(suggestion?.repRange, 6...10)
        XCTAssertEqual(suggestion?.reason, .increaseWeight)
        XCTAssertEqual(suggestion?.weightChange, 2.5)
        XCTAssertEqual(suggestion?.text(), "82,5 × 6–10")
        XCTAssertEqual(suggestion?.reasonText(), "Oberes Ende geschafft – +2,5 kg")

        // One working set short of the top → same weight, fill up the reps first.
        let notYet = ProgressionEngine.suggestNextWeight(
            lastSets: Fixtures.sets([(80, 10), (80, 9), (75, 10)]), exercise: Fixtures.bench
        )
        XCTAssertEqual(notYet?.weight, 80)
        XCTAssertEqual(notYet?.reps, 10)
        XCTAssertEqual(notYet?.reason, .addRep)
    }

    func testRepRangesFollowTheExerciseType() {
        XCTAssertEqual(Fixtures.bench.repRange, 6...10)
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Squat")!.repRange, 5...8)
        XCTAssertEqual(Fixtures.lateralRaise.repRange, 10...15)
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Leg Curl")!.repRange, 8...12)
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Dumbbell Curl")!.repRange, 8...12)
        XCTAssertEqual(Fixtures.plank.repRange, 45...60)
    }

    func testLowerBodyCompoundsProgressInFiveKilograms() {
        let squat = ExerciseLibrary.exercise(named: "Squat")!
        XCTAssertEqual(squat.progressionStepKg, 5)
        XCTAssertEqual(squat.weightStep, 2.5, "the stepper stays at 2,5 kg")
        XCTAssertEqual(ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(100, 8), (100, 8)]), exercise: squat)?.weight, 105)
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Deadlift")!.progressionStepKg, 5)
        XCTAssertEqual(Fixtures.bench.progressionStepKg, 2.5)
        XCTAssertEqual(Fixtures.dbBench.progressionStepKg, 2)
        XCTAssertEqual(Fixtures.lateralRaise.progressionStepKg, 1)
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Leg Extension")!.progressionStepKg, 2.5)
    }

    func testClearlyBelowTheRangeSuggestsALighterWeight() {
        // 6–10 range, only 4 reps → about 10 % lighter, rounded down to 2,5 kg.
        let suggestion = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(80, 4), (80, 3)]), exercise: Fixtures.bench)
        XCTAssertEqual(suggestion?.weight, 70)
        XCTAssertEqual(suggestion?.reps, 6)
        XCTAssertEqual(suggestion?.reason, .reduceWeight)
        // One rep short is still inside the normal "add a rep" path.
        let close = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(80, 5)]), exercise: Fixtures.bench)
        XCTAssertEqual(close?.weight, 80)
        XCTAssertEqual(close?.reps, 6)
    }

    func testPlannedRepRangeOverridesTheDefault() {
        // A strength block plans 4–6: 6 reps on every set is the top.
        let suggestion = ProgressionEngine.suggestNextWeight(
            lastSets: Fixtures.sets([(100, 6), (100, 6), (100, 6)]), exercise: Fixtures.bench, repRange: 4...6
        )
        XCTAssertEqual(suggestion?.weight, 102.5)
        XCTAssertEqual(suggestion?.reps, 4)
    }

    func testNextSetInsideAWorkoutOnlyJumpsWhenFarAboveTheRange() {
        let same = ProgressionEngine.nextSetDraft(after: LoggedSet(setNumber: 1, weight: 80, reps: 10), exercise: Fixtures.bench)
        XCTAssertEqual(same.weight, 80)
        XCTAssertEqual(same.setNumber, 2)
        let jump = ProgressionEngine.nextSetDraft(after: LoggedSet(setNumber: 1, weight: 80, reps: 14), exercise: Fixtures.bench)
        XCTAssertEqual(jump.weight, 82.5)
        XCTAssertEqual(jump.reps, 10)
    }

    func testKeepsWeightAndAddsRepWhenTargetMissed() {
        let suggestion = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(80, 8), (80, 7)]), exercise: Fixtures.bench)
        XCTAssertEqual(suggestion?.weight, 80)
        XCTAssertEqual(suggestion?.reps, 9)
        XCTAssertEqual(suggestion?.reason, .addRep)
    }

    func testSmallExercisesUseSmallIncrements() {
        let suggestion = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(10, 15)]), exercise: Fixtures.lateralRaise)
        XCTAssertEqual(suggestion?.weight, 11)
    }

    func testLegPressUsesLargerIncrement() {
        let suggestion = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(180, 10)]), exercise: Fixtures.legPress)
        XCTAssertEqual(suggestion?.weight, 185)
    }

    func testAssistedExerciseReducesAssistance() {
        let suggestion = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(30, 10)]), exercise: Fixtures.assistedPullUp)
        XCTAssertEqual(suggestion?.weight, 27.5)
        XCTAssertEqual(suggestion?.reason, .reduceAssistance)
    }

    func testDurationExerciseAddsTime() {
        let suggestion = ProgressionEngine.suggestNextWeight(lastSets: Fixtures.sets([(0, 60)]), exercise: Fixtures.plank)
        XCTAssertEqual(suggestion?.reps, 65)
        XCTAssertEqual(suggestion?.reason, .addTime)
    }

    func testNoSuggestionWithoutHistory() {
        XCTAssertNil(ProgressionEngine.suggestNextWeight(lastSets: [], exercise: Fixtures.bench))
    }

    func testNextSetDraftRepeatsCompletedSet() {
        let completed = LoggedSet(setNumber: 1, weight: 82.5, reps: 10)
        let next = ProgressionEngine.nextSetDraft(after: completed, exercise: Fixtures.bench)
        XCTAssertEqual(next.setNumber, 2)
        XCTAssertEqual(next.weight, 82.5)
        XCTAssertEqual(next.reps, 10)
    }

    func testNextSetDraftNudgesUpWhenFarAboveTarget() {
        let completed = LoggedSet(setNumber: 1, weight: 80, reps: 14)
        let next = ProgressionEngine.nextSetDraft(after: completed, exercise: Fixtures.bench)
        XCTAssertEqual(next.weight, 82.5)
        XCTAssertEqual(next.reps, 10)
    }
}

final class WorkoutMathTests: XCTestCase {
    func testCalculateVolume() {
        XCTAssertEqual(WorkoutMath.calculateVolume(Fixtures.sets([(80, 10), (80, 9), (75, 10)])), 2270)
    }

    func testPerHandVolumeCountsBothHands() {
        XCTAssertEqual(WorkoutMath.calculateVolume(Fixtures.sets([(30, 10)]), loadType: .perHand), 600)
    }

    func testEmptyVolumeIsZero() {
        XCTAssertEqual(WorkoutMath.calculateVolume([]), 0)
    }

    func testEstimatedOneRepMaxEpley() {
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 10), 133.333, accuracy: 0.001)
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 1), 100)
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 0), 0)
    }

    func testRounding() {
        XCTAssertEqual(WorkoutMath.roundDown(30.94, step: 2), 30)
        XCTAssertEqual(WorkoutMath.roundDown(61.875, step: 2.5), 60)
        XCTAssertEqual(WorkoutMath.roundNearest(81.4, step: 2.5), 82.5)
    }

    func testFormatting() {
        XCTAssertEqual(SetFormatter.weight(82.5), "82,5")
        XCTAssertEqual(SetFormatter.weight(80), "80")
        XCTAssertEqual(SetFormatter.weight(100, unit: .lb), "220,5")
        XCTAssertEqual(SetFormatter.set(LoggedSet(setNumber: 1, weight: 80, reps: 10)), "80 × 10")
        let pullUp = ExerciseLibrary.exercise(named: "Pull-Up")!
        XCTAssertEqual(SetFormatter.set(LoggedSet(setNumber: 1, weight: 0, reps: 8), exercise: pullUp), "8 Wdh.")
        XCTAssertEqual(SetFormatter.set(LoggedSet(setNumber: 1, weight: 0, reps: 60), exercise: Fixtures.plank), "60 s")
    }
}

final class SummaryTests: XCTestCase {
    func testSummaryTotalsAndProgress() {
        let userId = UUID()
        let start = Fixtures.date(26, hour: 18)
        var session = WorkoutSession(userId: userId, startedAt: start, focus: .push)
        session.endedAt = start.addingTimeInterval(48 * 60)

        let previous = Fixtures.performance(Fixtures.bench, [(80, 10), (80, 9), (75, 10)], day: 12)
        let today = ExercisePerformance(workoutId: session.id, exerciseId: Fixtures.bench.id, date: start,
                                        sets: Fixtures.sets([(82.5, 10), (82.5, 9)], at: start))
        let dbToday = ExercisePerformance(workoutId: session.id, exerciseId: Fixtures.dbBench.id, date: start,
                                          sets: Fixtures.sets([(28, 10)], at: start))

        let summary = WorkoutSummaryBuilder.build(
            session: session,
            performed: [(Fixtures.bench, today), (Fixtures.dbBench, dbToday)],
            history: [previous, today, dbToday]
        )

        XCTAssertEqual(summary.duration, 48 * 60, accuracy: 0.5)
        XCTAssertEqual(summary.exerciseCount, 2)
        XCTAssertEqual(summary.setCount, 3)
        XCTAssertEqual(summary.totalReps, 29)
        XCTAssertEqual(summary.volume, 825 + 742.5 + 560, accuracy: 0.001)
        XCTAssertEqual(summary.lines.first?.delta, .weight(2.5))
        XCTAssertEqual(summary.improvements.map(\.exerciseName), ["Bankdrücken"])
        // 82,5 × 10, 9 → not every set at the top yet → same weight next time.
        XCTAssertEqual(summary.lines.first?.nextTime, "82,5 × 6–10")
    }

    func testElapsedExcludesPauses() {
        let start = Fixtures.date(26)
        let session = WorkoutSession(userId: UUID(), startedAt: start, endedAt: start.addingTimeInterval(3600),
                                     pausedSeconds: 600, focus: .legs)
        XCTAssertEqual(session.elapsed(), 3000, accuracy: 0.1)
    }
}

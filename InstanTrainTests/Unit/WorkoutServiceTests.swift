import XCTest
@testable import InstanTrain
import InstanTrainKit

@MainActor
final class WorkoutServiceTests: XCTestCase {
    func testAddingExerciseShowsLastPerformanceAndProgressionDraft() throws {
        let env = try TestEnvironment()
        env.seedWorkout(.push, daysAgo: 6, [(Lib.bench, [(80, 10), (80, 10), (75, 10)])])
        let service = env.makeService()

        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))

        let last = try XCTUnwrap(service.lastPerformance(for: Lib.bench.id))
        XCTAssertEqual(last.sets.map(\.weight), [80, 80, 75])
        XCTAssertEqual(last.sets.map(\.reps), [10, 10, 10])
        // Double progression: every working set hit 10 → +2.5 kg, back to the bottom of 6–10.
        XCTAssertEqual(service.draft(for: entry.id), SetDraft(weight: 82.5, reps: 6, origin: .progression))
        XCTAssertEqual(service.progression(for: Lib.bench)?.reason, .increaseWeight)
        XCTAssertEqual(entry.plannedSets, 3)
    }

    func testNewExerciseGetsAnEstimateFromTheStrengthProfile() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.profileInputs = {
            StrengthProfileInputs(benchmarks: [StrengthBenchmark(exerciseId: Lib.bench.id, weight: 80, reps: 8)],
                                  bodyWeight: 80, sex: .male, experience: .oneToThreeYears)
        }
        service.refreshStrengthProfile()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.dbBench))

        XCTAssertNil(service.lastPerformance(for: Lib.dbBench.id))
        XCTAssertEqual(service.draft(for: entry.id), SetDraft(weight: 26, reps: 10, origin: .profile))
        let suggestion = try XCTUnwrap(service.startingSuggestions[entry.id])
        XCTAssertTrue(suggestion.isEstimate, "profile estimates are marked as estimates")
        guard case .strengthProfile(_, let source) = suggestion.basis else { return XCTFail("expected profile basis") }
        XCTAssertEqual(source, .benchmark)
        service.setWeight(24)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 24, "always editable")
    }

    func testWeightExercisesStillRequireAWeight() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(0)
        XCTAssertFalse(service.canComplete(entryId: entry.id), "A barbell set needs a weight")
        service.setWeight(60)
        XCTAssertTrue(service.canComplete(entryId: entry.id))
    }

    func testStartingFromPlanAddsAllExercisesWithPlannedSets() throws {
        let env = try TestEnvironment()
        env.seedWorkout(.push, daysAgo: 6, [(Lib.bench, [(80, 10), (80, 10), (75, 10)])])
        let service = env.makeService()
        let plan = PlanGenerator.generate(PlanRequest(location: .gym, equipment: TrainingLocation.gym.defaultEquipment,
                                                      weekdays: [1, 3, 5], sessionMinutes: 45, experience: .oneToThreeYears,
                                                      goal: .bulk), userId: env.userId)
        let push = plan.days[0].workout

        service.startWorkout(planned: push)

        XCTAssertEqual(service.entries.map(\.resolvedExerciseId), push.exercises.map(\.exerciseId))
        XCTAssertEqual(service.entries.map(\.plannedSets), push.exercises.map(\.sets))
        XCTAssertEqual(service.currentEntryId, service.entries.first?.id)
        XCTAssertEqual(service.plannedWorkout?.id, push.id)
        // Bench has history → progression; the others start from the profile.
        let bench = try XCTUnwrap(service.entries.first { $0.resolvedExerciseId == Lib.bench.id })
        XCTAssertEqual(service.draft(for: bench.id)?.origin, .progression)
        XCTAssertEqual(service.draft(for: bench.id)?.weight, 82.5)
        XCTAssertTrue(service.entries.filter { $0.id != bench.id }.allSatisfy { service.draft(for: $0.id)?.origin == .profile })
    }

    func testCompleteSetIsLocalAndPreparesNextSet() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(82.5)
        service.setReps(10)

        let log = try XCTUnwrap(service.completeSet())

        XCTAssertEqual(log.setNumber, 1)
        XCTAssertEqual(env.repository.allSets().count, 1, "Saved to SwiftData immediately")
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 82.5)
        XCTAssertEqual(service.draft(for: entry.id)?.reps, 10)
        XCTAssertEqual(service.activityState()?.setNumber, 2)
        XCTAssertEqual(env.widget.last?.state?.setNumber, 2)
        XCTAssertTrue(env.liveActivity.isShowing)
    }

    func testQuickActionsAdjustWeightAndRepeat() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(80)
        service.setReps(10)
        service.adjustWeight(steps: 1)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 82.5)
        service.adjustWeight(steps: -2)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 77.5)
        service.adjustWeight(byKilograms: 1)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 78.5)

        service.completeSet()
        service.setWeight(60)
        service.repeatLastSet()
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 78.5)
    }

    /// Lock screen: weight and reps ±, "Satz fertig" starts the rest timer; after the rest it is gone.
    func testLockScreenStepsAndRestTimer() throws {
        let env = try TestEnvironment()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = env.makeService(clock: { now })
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(80)
        service.setReps(8)
        service.handle(.adjustReps(by: 1))
        service.handle(.adjustWeight(steps: 1))
        XCTAssertEqual(service.draft(for: entry.id)?.reps, 9)
        XCTAssertEqual(env.liveActivity.lastState?.reps, 9)
        XCTAssertEqual(env.liveActivity.lastState?.weightText, "82,5")
        XCTAssertNil(env.liveActivity.lastState?.restStartedAt, "no rest before the first set")

        now += 30
        service.handle(.completeSet)
        let resting = try XCTUnwrap(env.liveActivity.lastState)
        XCTAssertEqual(resting.restStartedAt, now)
        XCTAssertEqual(resting.restSeconds, 120, "bench: compound upper body → 2 min")
        XCTAssertTrue(resting.isResting(at: now + 60))
        XCTAssertEqual(resting.setNumber, 2)

        now += 150
        service.handle(.adjustReps(by: -1))
        XCTAssertNil(env.liveActivity.lastState?.restStartedAt, "rest over → \"Bereit\"")
        service.handle(.adjustReps(by: -20))
        XCTAssertEqual(service.draft(for: entry.id)?.reps, 0, "never negative")
    }

    /// Lock screen: planned rest on demand, ✓ moves on after the last set, skip without logging.
    func testLockScreenCheckSkipAndPlannedRest() throws {
        let env = try TestEnvironment()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = env.makeService(clock: { now })
        service.startWorkout(planned: PlannedWorkout(title: "Push", focus: .push, exercises: [
            PlannedExercise(exerciseId: Lib.bench.id, sets: 2, repMin: 8, repMax: 10, restSeconds: 90),
            PlannedExercise(exerciseId: Lib.dbBench.id, sets: 2, repMin: 8, repMax: 12),
        ]))
        XCTAssertEqual(service.currentExercise?.id, Lib.bench.id)
        service.setWeight(80)
        XCTAssertEqual(env.liveActivity.lastState?.plannedRestSeconds, 90, "rest from the plan")

        service.handle(.startRest)
        XCTAssertEqual(env.liveActivity.lastState?.restStartedAt, now)
        XCTAssertEqual(env.liveActivity.lastState?.restSeconds, 90)

        now += 100
        service.handle(.completeSet)
        XCTAssertEqual(service.currentExercise?.id, Lib.bench.id, "one set to go")
        now += 100
        service.handle(.completeSet)
        XCTAssertEqual(service.currentExercise?.id, Lib.dbBench.id, "all planned sets done → next exercise")

        let entry = try XCTUnwrap(service.currentEntry)
        service.handle(.skipSet)
        XCTAssertEqual(service.currentEntry?.plannedSets, 1, "skipped, not logged")
        XCTAssertTrue(service.completedSets(for: entry.id).isEmpty)
    }

    func testQuickInputParsing() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        XCTAssertTrue(service.applyQuickInput("80kg x 8"))
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 80)
        XCTAssertEqual(service.draft(for: entry.id)?.reps, 8)
        XCTAssertFalse(service.applyQuickInput("heavy"))
    }

    func testDeleteSetRenumbersAndRemovesFromHistory() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(80)
        let first = try XCTUnwrap(service.completeSet())
        service.completeSet()
        service.completeSet()

        service.deleteSet(first.id)

        XCTAssertEqual(service.completedSets(for: entry.id).map(\.setNumber), [1, 2])
        XCTAssertEqual(env.repository.allSets().count, 2, "Deleted set is soft-deleted, not visible")
        XCTAssertEqual(env.store.all(SetLog.self, includeDeleted: true).count, 3, "…but never silently lost")
    }

    func testSwitchingUsesOwnHistoryBeforeConversion() throws {
        let env = try TestEnvironment()
        env.seedWorkout(.push, daysAgo: 10, [(Lib.dbBench, [(32, 10)])])
        let service = env.makeService()
        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)
        service.setWeight(80)
        service.completeSet()

        let entry = try XCTUnwrap(service.switchExercise(to: Lib.dbBench))

        XCTAssertFalse(entry.conversionUsed)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 34)
        guard case .ownHistory = service.startingSuggestions[entry.id]?.basis else {
            return XCTFail("Expected own history")
        }
    }

    func testSwitchingFromUntouchedExerciseReplacesIt() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)

        service.switchExercise(to: Lib.dbBench)

        XCTAssertEqual(service.entries.count, 1)
        XCTAssertEqual(service.currentExercise?.id, Lib.dbBench.id)
    }

    func testIntentBridgeDrivesTheSameService() async throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(80)
        WorkoutIntentBridge.handler = { action in service.handle(action) }
        defer { WorkoutIntentBridge.handler = nil }

        await WorkoutIntentBridge.perform(.adjustWeight(steps: 1))
        await WorkoutIntentBridge.perform(.completeSet)

        XCTAssertEqual(service.completedSets(for: entry.id).map(\.weight), [82.5])
        XCTAssertTrue(env.analytics.recordedEvents.contains { $0.0 == .liveActivityAction })
    }

    func testNextExerciseActionAddsTopSuggestion() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let suggestion = try XCTUnwrap(service.nextSuggestedExercise)

        service.handle(.nextExercise)

        XCTAssertEqual(service.currentExercise?.id, suggestion.id)
        XCTAssertTrue(WorkoutFocus.push.includes(suggestion))
    }

    func testPauseExcludesTimeFromDuration() throws {
        let env = try TestEnvironment()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = env.makeService(clock: { now })
        service.startWorkout(focus: .legs)
        service.addExercise(Lib.legPress)
        service.setWeight(180)
        now += 600
        service.pause()
        now += 300
        service.resume()
        service.completeSet()
        now += 600

        let summary = try XCTUnwrap(service.finishWorkout())
        XCTAssertEqual(summary.duration, 1_200, accuracy: 1)
    }

    func testFinishWithoutSetsIsRefusedAndDiscardCleansUp() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .pull)
        service.addExercise(Lib.latPulldown)

        XCTAssertNil(service.finishWorkout())
        service.discardWorkout()

        XCTAssertFalse(service.isActive)
        XCTAssertNil(env.repository.activeWorkout())
        XCTAssertEqual(env.widget.last, .inactive)
    }

    func testActiveWorkoutIsRestoredAfterRelaunch() throws {
        let env = try TestEnvironment()
        let first = env.makeService()
        first.startWorkout(focus: .push)
        let entry = try XCTUnwrap(first.addExercise(Lib.bench))
        first.setWeight(80)
        first.completeSet()

        let relaunched = env.makeService()

        XCTAssertTrue(relaunched.isActive)
        XCTAssertEqual(relaunched.currentEntryId, entry.id)
        XCTAssertEqual(relaunched.completedSets(for: entry.id).count, 1)
        XCTAssertEqual(relaunched.draft(for: entry.id)?.weight, 80)
    }
}

@MainActor
final class AnalyticsPrivacyTests: XCTestCase {
    func testOnlyAllowListedPropertiesAreRecorded() {
        let analytics = LocalProductAnalytics()
        analytics.track(.healthkitConnected, ["steps": "8432", "body_mass": "80.4", "mode": "read"])
        analytics.track(.foodAdded, ["calories": "250", "email": "someone@example.com", "source": "manual"])
        #if DEBUG
        XCTAssertEqual(analytics.recordedEvents[0].1, ["mode": "read"])
        XCTAssertEqual(analytics.recordedEvents[1].1, ["source": "manual"])
        #endif
        XCTAssertFalse(LocalProductAnalytics.allowedPropertyKeys.contains("steps"))
        XCTAssertFalse(LocalProductAnalytics.allowedPropertyKeys.contains("weight"))
    }

    func testAppConfigurationRefusesSecretKeys() {
        let config = AppConfiguration.load()
        XCTAssertFalse(config.supabasePublishableKey?.hasPrefix("sb_secret_") ?? false)
        let info = Bundle.main.infoDictionary ?? [:]
        for (_, value) in info {
            if let text = value as? String {
                XCTAssertFalse(text.hasPrefix("sb_secret_"), "Secret key in Info.plist")
                XCTAssertFalse(text.hasPrefix("AIza"), "Google API key in Info.plist")
            }
        }
    }
}

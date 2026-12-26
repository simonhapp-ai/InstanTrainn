import XCTest
@testable import InstanTrain
import InstanTrainKit

/// The main acceptance flow of the product spec, end to end through the real
/// WorkoutService, SwiftData store, outbox and (mocked) Supabase.
@MainActor
final class CoreLoopIntegrationTests: XCTestCase {
    func testFullWorkoutLoopWithSwitchConversionSyncAndNextWorkout() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        // History: last push day – both working sets at 80 kg reached the top of 6–10.
        env.seedWorkout(.push, daysAgo: 6, [(Lib.bench, [(80, 10), (80, 10), (75, 10)])])
        await sync.syncNow()
        let service = env.makeService()

        // Start Workout → Push → suggestions include Bench Press.
        service.startWorkout(focus: .push)
        XCTAssertTrue(service.suggestedExercises().contains { $0.id == Lib.bench.id })

        // Bench Press → last performance visible, double progression: 82.5 kg, back to 6 reps.
        let bench = try XCTUnwrap(service.addExercise(Lib.bench))
        XCTAssertEqual(service.lastPerformance(for: Lib.bench.id)?.sets.map { SetFormatter.set($0) },
                       ["80 × 10", "80 × 10", "75 × 10"])
        XCTAssertEqual(service.draft(for: bench.id)?.weight, 82.5)
        XCTAssertEqual(service.draft(for: bench.id)?.reps, 6)

        // The user manages 10 → Complete → new best weight shows inline, set 2 prepared.
        service.setReps(10)
        service.completeSet()
        XCTAssertEqual(service.records[bench.id]?.last?.kind, .weight)
        XCTAssertNotNil(service.latestRecordSetId)
        XCTAssertEqual(service.activityState()?.setNumber, 2)
        XCTAssertEqual(service.draft(for: bench.id)?.weight, 82.5)
        XCTAssertEqual(service.draft(for: bench.id)?.reps, 10)
        service.completeSet()

        // Switch Exercise → Dumbbell Bench Press → conservative 28 kg / hand (estimate).
        let preview = service.startingSuggestion(forSwitchTo: Lib.dbBench)
        XCTAssertTrue(preview.isEstimate)
        XCTAssertEqual(preview.weight, 28)
        let dumbbell = try XCTUnwrap(service.switchExercise(to: Lib.dbBench))
        XCTAssertTrue(dumbbell.conversionUsed)
        XCTAssertEqual(dumbbell.sourceExerciseId, Lib.bench.id)
        XCTAssertEqual(dumbbell.conversionFactor, 0.7)
        XCTAssertEqual(service.draft(for: dumbbell.id)?.weight, 28)
        XCTAssertEqual(service.entries.count, 2, "Bench keeps its sets; DB bench is added")
        XCTAssertEqual(service.completedSets(for: bench.id).map(\.weight), [82.5, 82.5], "Source data unchanged")

        // User changes to 26 kg → Complete.
        service.setWeight(26)
        let dbSet = try XCTUnwrap(service.completeSet())
        XCTAssertEqual(dbSet.weight, 26)
        XCTAssertEqual(env.repository.conversionPreferences().first?.sampleCount, 1, "Correction is remembered")
        XCTAssertTrue(env.analytics.recordedEvents.contains { $0.0 == .conversionAdjusted })

        // Finish Workout → Summary → progress.
        let summary = try XCTUnwrap(service.finishWorkout())
        XCTAssertEqual(summary.exerciseCount, 2)
        XCTAssertEqual(summary.setCount, 3)
        XCTAssertEqual(summary.totalReps, 30)
        XCTAssertEqual(summary.volume, 825 + 825 + 520, accuracy: 0.01)
        XCTAssertEqual(summary.lines.first { $0.exerciseId == Lib.bench.id }?.delta, .weight(2.5))
        let celebration = try XCTUnwrap(service.lastCelebration)
        XCTAssertEqual(celebration.records.map(\.exerciseName), ["Bankdrücken"], "first-time exercises are no PR")
        XCTAssertNotNil(celebration.volumeComparison)
        XCTAssertFalse(service.isActive)
        XCTAssertFalse(env.liveActivity.isShowing)

        // Saved locally → synced.
        XCTAssertGreaterThan(env.store.pendingCount(), 0)
        await sync.syncNow()
        XCTAssertEqual(env.store.pendingCount(), 0)
        let uploadedSets = await remote.count("set_logs")
        XCTAssertEqual(uploadedSets, 6, "3 historical + 3 new sets")

        // Next workout → previous performance appears.
        service.startWorkout(focus: .push)
        let nextBench = try XCTUnwrap(service.addExercise(Lib.bench))
        XCTAssertEqual(service.lastPerformance(for: Lib.bench.id)?.sets.map(\.weight), [82.5, 82.5])
        XCTAssertEqual(service.draft(for: nextBench.id)?.weight, 85, "82.5 × 10 reached → +2.5 kg")
        let nextDB = try XCTUnwrap(service.switchExercise(to: Lib.dbBench))
        XCTAssertFalse(nextDB.conversionUsed, "Own history now beats conversion")
        XCTAssertEqual(service.lastPerformance(for: Lib.dbBench.id)?.sets.map(\.weight), [26])
    }

    func testHistoryAndSummaryForCompletedWorkout() throws {
        let env = try TestEnvironment()
        let session = env.seedWorkout(.pull, daysAgo: 2, [(Lib.latPulldown, [(65, 10), (65, 9), (60, 11)])])
        let service = env.makeService()

        let summary = WorkoutInsights.summary(for: session, repository: env.repository, catalog: service.catalog,
                                              history: service.history, unit: .kg)
        XCTAssertEqual(summary.setCount, 3)
        XCTAssertEqual(summary.volume, 650 + 585 + 660, accuracy: 0.01)
        XCTAssertEqual(env.repository.completedWorkouts().map(\.id), [session.id])
        XCTAssertEqual(HistoryEngine.history(for: Lib.latPulldown.id, in: service.history).count, 1)
    }

    func testDemoSeedMatchesSpec() throws {
        let env = try TestEnvironment()
        DemoDataSeeder.seed(store: env.store)
        let service = env.makeService()
        XCTAssertEqual(service.lastPerformance(for: Lib.bench.id)?.sets.map { SetFormatter.set($0) }, ["80 × 10", "80 × 9", "75 × 10"])
        XCTAssertEqual(service.lastPerformance(for: Lib.latPulldown.id)?.sets.map { SetFormatter.set($0) }, ["65 × 10", "65 × 9", "60 × 11"])
        XCTAssertEqual(service.lastPerformance(for: Lib.legPress.id)?.sets.map { SetFormatter.set($0) }, ["180 × 10", "180 × 9", "170 × 11"])
        // The last days have check-ins (streak on "Heute"); today stays open for the prompt.
        let checkIns = env.store.all(DailyCheckIn.self)
        XCTAssertEqual(checkIns.count, 6)
        XCTAssertFalse(checkIns.contains { $0.day == DailyCheckIn.dayKey(.now) })
    }
}

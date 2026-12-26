import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// The daily check-in and the streak on "Heute": planned days need the full training, free days the
/// check-in, "krank" keeps the streak. Check-ins are local first and synced (one row per day).
@MainActor
final class DailyCheckInIntegrationTests: XCTestCase {
    private func makeSession(planToday: Bool) throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(), defaults: isolatedDefaults()
        )
        session.updateProfile { $0.experience = .oneToThreeYears }
        let today = TrainingPlan.weekday(of: .now)
        let days = planToday ? [today] : [today % 7 + 1]
        session.createPlan(from: PlanRequest(location: .gym, equipment: AvailableEquipment.typicalGym, weekdays: days,
                                             sessionMinutes: 30, experience: .oneToThreeYears, goal: .maintenance))
        return session
    }

    func testCheckInIsOnePerDayAndCountsOnAFreeDay() throws {
        let session = try makeSession(planToday: false)
        XCTAssertTrue(session.needsCheckIn())
        XCTAssertEqual(DailyStreak.todo(for: session.streakDay()), "Kurzer Check-in")

        session.saveCheckIn(feeling: .tired)
        session.saveFood(.onTrack)
        session.saveCheckIn(feeling: .normal)

        XCTAssertFalse(session.needsCheckIn())
        XCTAssertEqual(session.store.all(DailyCheckIn.self).count, 1, "one row per day")
        XCTAssertEqual(session.checkIn()?.feeling, .normal)
        XCTAssertEqual(session.checkIn()?.food, .onTrack, "a later answer keeps the food status")
        XCTAssertTrue(session.streakDay().counts)
        XCTAssertEqual(session.dailyStreak().count, 1)
        XCTAssertTrue(session.dailyStreak().isCurrentDone)
    }

    func testTrainingDayNeedsTheFullTraining() throws {
        let session = try makeSession(planToday: true)
        session.saveCheckIn(feeling: .normal)
        XCTAssertFalse(session.streakDay().counts, "a check-in is not enough on a training day")
        let planned = try XCTUnwrap(session.plans.currentPlan()?.day(on: .now)?.workout)

        session.workout.startWorkout(planned: planned)
        // Every planned exercise with all its sets – except the last set of the last exercise.
        for (index, item) in planned.exercises.enumerated() {
            guard let entry = session.workout.entries.first(where: { $0.resolvedExerciseId == item.exerciseId }) else { continue }
            session.workout.select(entryId: entry.id)
            let sets = index == planned.exercises.count - 1 ? item.sets - 1 : item.sets
            for _ in 0..<sets {
                session.workout.setWeight(max(session.workout.draft(for: entry.id)?.weight ?? 0, 20))
                session.workout.setReps(item.repMax)
                session.workout.completeSet()
            }
        }
        session.workout.finishWorkout()
        XCTAssertTrue(session.streakDay().trainedAny)
        XCTAssertFalse(session.streakDay().counts, "one set missing")
        XCTAssertEqual(DailyStreak.todo(for: session.streakDay()), "Training komplett eintragen")
    }

    func testSickKeepsTheStreakOnATrainingDay() throws {
        let session = try makeSession(planToday: true)
        session.saveCheckIn(feeling: .sick)
        XCTAssertTrue(session.streakDay().counts)
        XCTAssertNil(DailyStreak.todo(for: session.streakDay()))
    }

    func testCheckInsSyncThroughTheOutbox() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        env.store.save(DailyCheckIn(userId: env.userId, day: .now, feeling: .strong))
        await sync.syncNow()
        let uploaded = await remote.count("daily_checkins")
        XCTAssertEqual(uploaded, 1)
        XCTAssertEqual(env.store.pendingCount(), 0)
    }
}

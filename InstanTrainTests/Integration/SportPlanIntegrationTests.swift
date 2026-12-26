import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// More than the gym: the sports chosen first end up in profile and plan, a finished run counts
/// for calories, calendar and week, and syncs like every set – without blocking older tables.
@MainActor
final class SportPlanIntegrationTests: XCTestCase {
    private func makeSession() throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(),
            defaults: isolatedDefaults()
        )
        session.updateProfile { $0.experience = .oneToThreeYears }
        return session
    }

    func testSportsFlowFromOnboardingIntoProfileAndPlan() throws {
        let session = try makeSession()
        var draft = OnboardingDraft()
        draft.disciplines = [.hyrox, .strength]
        draft.weekdays = [1, 2, 4, 5]
        draft.endurance = EnduranceBenchmarks(fiveKSeconds: 1_500)
        let plan = session.applyOnboarding(draft)

        XCTAssertEqual(session.profile.disciplines, [.hyrox, .strength])
        XCTAssertEqual(plan.disciplines, [.hyrox, .strength])
        XCTAssertEqual(plan.days.filter(\.workout.isSession).count, 1)
        XCTAssertEqual(plan.days.filter { $0.workout.discipline == .strength }.count, 3)
        // Paces come from the 5-km time in the profile.
        XCTAssertTrue(plan.days.compactMap(\.workout.blocks).flatMap { $0 }.contains { $0.note?.contains("min/km") == true })

        // Changing the sports in the profile rebuilds the same plan (id and weeks stay).
        let rebuilt = session.rebuildPlan(plan, sports: [.strength])
        XCTAssertEqual(rebuilt.id, plan.id)
        XCTAssertNil(rebuilt.disciplines)
        XCTAssertEqual(rebuilt.name, "Mein Gym-Plan")
        XCTAssertTrue(rebuilt.days.allSatisfy { !$0.workout.isSession })
        XCTAssertEqual(session.profile.disciplines, [.strength])
        XCTAssertEqual(session.plans.plans().filter(\.isActive).count, 1)
    }

    func testLoggedRunCountsForTheStreakAndWeek() throws {
        let session = try makeSession()
        let plan = session.createPlan(from: PlanRequest(
            location: .gym, equipment: AvailableEquipment.typicalGym, weekdays: [1, 3, 5], sessionMinutes: 45,
            experience: .oneToThreeYears, goal: .maintenance, disciplines: [.running]))
        let planned = try XCTUnwrap(plan.days.first?.workout)
        XCTAssertFalse(session.streakDay().trainedAny)

        // Shortly after midnight would still be "today".
        let start = Calendar.current.startOfDay(for: .now).addingTimeInterval(60)
        session.workout.logSportActivity(SportActivity(
            userId: session.user.id, discipline: .running, title: planned.title, startedAt: start, durationSeconds: 1_800,
            distanceMeters: 5_200, effort: 3, plannedWorkoutId: planned.id, blocksCompleted: 1, blocksPlanned: 1))

        XCTAssertTrue(session.streakDay().trainedAny)
        XCTAssertTrue(session.trainedWeekdays().contains(TrainingPlan.weekday(of: .now)))
        XCTAssertEqual(session.workout.sportActivities().count, 1)
        XCTAssertEqual(session.workout.lastSportActivity(for: planned)?.distanceMeters, 5_200)
        XCTAssertEqual(session.workout.lastSportActivity(for: planned)?.paceText, "5:46 min/km")
        // A free day with a run counts for the streak.
        if session.plans.currentPlan()?.day(on: .now) == nil { XCTAssertTrue(session.streakDay().counts) }
    }

    func testSportSessionsSyncAndAMissingTableDoesNotBlockTheRest() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        let service = env.makeService()
        service.logSportActivity(SportActivity(userId: env.userId, discipline: .hyrox, title: "Hyrox-Simulation",
                                               startedAt: .now, durationSeconds: 3_000))
        ProfileRepository(store: env.store).logBodyWeight(80.4)

        // Before migration 0012 is live: the run waits in the outbox, everything else syncs.
        await remote.setMissing(["sport_activities"])
        await remote.injectRow(table: "body_weight_entries", json: [
            "id": UUID().uuidString, "user_id": env.userId.uuidString, "weight_kg": 79.9,
            "measured_at": "2026-11-29T08:00:00.000Z", "created_at": "2026-11-29T08:00:00.000Z",
            "updated_at": "2026-11-29T08:00:00.000Z", "deleted_at": NSNull(),
        ])
        await sync.syncNow()
        let weights = await remote.count("body_weight_entries")
        XCTAssertEqual(weights, 2)
        XCTAssertEqual(env.store.all(BodyWeightEntry.self).count, 2, "the pull went on past the missing table")
        XCTAssertEqual(env.store.pendingCount(), 1, "the session is kept, not lost")

        // Once the table exists, it uploads with the next sync (after the 2 s back-off).
        await remote.setMissing([])
        try await Task.sleep(for: .seconds(2.2))
        await sync.syncNow()
        let activities = await remote.count("sport_activities")
        XCTAssertEqual(activities, 1)
        XCTAssertEqual(env.store.pendingCount(), 0)
    }
}

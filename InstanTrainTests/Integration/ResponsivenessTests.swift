import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// Taps must feel instant. A year of training (≈ 150 workouts, 3 600 sets) must not make the
/// reads behind a render or a "Satz abschließen" slow: they run on the main thread.
@MainActor
final class ResponsivenessTests: XCTestCase {
    private func makeSession() throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(), defaults: isolatedDefaults()
        )
        session.updateProfile { $0.experience = .oneToThreeYears }
        session.createPlan(from: PlanRequest(location: .gym, equipment: AvailableEquipment.typicalGym, weekdays: [1, 3, 5],
                                             sessionMinutes: 60, experience: .oneToThreeYears, goal: .maintenance))
        let store = session.store
        let uid = session.user.id
        let names = ["Bench Press", "Squat", "Lat Pulldown", "Overhead Press", "Leg Curl", "Barbell Curl"]
        let exercises = names.compactMap(ExerciseLibrary.exercise(named:))
        for day in stride(from: 1, through: 360, by: 2) where day % 6 != 0 {
            let start = Date.now.addingTimeInterval(TimeInterval(-day * 86_400))
            let workout = store.save(WorkoutSession(userId: uid, startedAt: start, endedAt: start.addingTimeInterval(3_000),
                                                    durationSeconds: 3_000, focus: .fullBody), now: start)
            for (position, exercise) in exercises.enumerated() {
                let entry = store.save(WorkoutExerciseEntry(userId: uid, workoutId: workout.id, exercise: exercise,
                                                            position: position, plannedSets: 4, createdAt: start), now: start)
                for set in 1...4 {
                    store.save(SetLog(userId: uid, workoutExerciseId: entry.id, setNumber: set, weight: 60, reps: 8,
                                      completed: true, performedAt: start), now: start)
                }
            }
            store.save(DailyCheckIn(userId: uid, day: start, feeling: .normal), now: start)
        }
        session.workout.reloadHistory()
        return session
    }

    /// What one render of Heute + toolbar asks for (several badges read the streak).
    private func renderReads(_ session: SessionServices) {
        _ = session.dailyStreak()
        _ = session.streakDay()
        _ = session.strengthTrend()
        _ = session.hardSetsLast48h()
        _ = session.trainedWeekdays()
        _ = session.checkIn()
        _ = session.plans.currentPlan()
    }

    func testRendersStayFastWithAYearOfHistory() throws {
        let session = try makeSession()
        renderReads(session) // first read fills the caches
        let start = Date.now
        for _ in 0..<20 { renderReads(session) }
        let perRender = Date.now.timeIntervalSince(start) / 20
        XCTAssertLessThan(perRender, 0.016, "one render's reads must fit in a frame (was \(perRender * 1000) ms)")
    }

    func testCompletingASetStaysFast() throws {
        let session = try makeSession()
        let workout = session.workout
        workout.startWorkout(focus: .fullBody)
        workout.addExercise(ExerciseLibrary.exercise(named: "Bench Press")!)
        renderReads(session)
        let start = Date.now
        XCTAssertNotNil(workout.completeSet())
        let afterTap = Date.now.timeIntervalSince(start)
        print("PERF completeSet", afterTap)
        renderReads(session) // the render that follows the tap
        let elapsed = Date.now.timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 0.05, "tap → next frame took \(elapsed * 1000) ms")
    }

    /// The in-place cache must always equal a fresh read from the database.
    func testCacheEqualsAFreshRead() throws {
        let session = try makeSession()
        let workout = session.workout
        workout.startWorkout(focus: .fullBody)
        workout.addExercise(ExerciseLibrary.exercise(named: "Squat")!)
        _ = session.store.all(SetLog.self)
        workout.completeSet()
        workout.completeSet()
        let last = session.store.all(SetLog.self).last!
        session.store.softDelete(last)
        let fresh = LocalStore(context: session.store.context, userId: session.user.id, isSyncEnabled: false)
        XCTAssertEqual(session.store.all(SetLog.self), fresh.all(SetLog.self))
        XCTAssertEqual(session.store.all(SetLog.self, includeDeleted: true).count, fresh.all(SetLog.self, includeDeleted: true).count)
        XCTAssertEqual(session.store.all(WorkoutSession.self), fresh.all(WorkoutSession.self))
    }
}

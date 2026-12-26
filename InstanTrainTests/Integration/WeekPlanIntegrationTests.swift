import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// Holiday scenario end to end: Arnold split 3× gym, next week "2× Gym, sonst Calisthenics" –
/// stored on the plan, used by LOS/Home/calendar, goals untouched, reset back to normal.
@MainActor
final class WeekPlanIntegrationTests: XCTestCase {
    private func makeSession() throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(),
            defaults: isolatedDefaults()
        )
        session.updateProfile { profile in
            profile.experience = .oneToThreeYears
            profile.subGoals = [.upperBody, .strength]
        }
        return session
    }

    func testHolidayWeekIsStoredUsedAndReset() throws {
        let session = try makeSession()
        let plan = session.createPlan(from: PlanRequest(
            name: "Arnold", location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5],
            sessionMinutes: 60, experience: .oneToThreeYears, goal: .maintenance, subGoals: [.upperBody, .strength], split: .arnold
        ))
        XCTAssertEqual(plan.split, .arnold)
        let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: .now)!
        XCTAssertEqual(session.editableWeekdays(weekOf: nextWeek), Array(1...7))

        let wish = WeekWishParser.parse("Nächste Woche Urlaub, nur 2 mal ins Gym und sonst Calisthenics, Klimmzugstange im Park")
        XCTAssertTrue(wish.nextWeek)
        let request = session.weekRequest(plan: plan, weekOf: nextWeek,
                                          availability: wish.availability(planWeekdays: plan.weekdays, editable: Array(1...7)),
                                          bodyweightEquipment: wish.equipment, sessionMinutes: 60)
        XCTAssertEqual(request.subGoals, [.upperBody, .strength], "the goals decide the priorities")
        let result = session.adaptWeek(request)
        session.saveWeek(request, result: result, weekOf: nextWeek, reason: wish.reason)

        let stored = try XCTUnwrap(session.plans.currentPlan())
        XCTAssertEqual(stored.subGoals, [.upperBody, .strength], "goals unchanged")
        XCTAssertEqual(stored.override(forWeekOf: nextWeek)?.reason, .vacation)
        XCTAssertNil(stored.override(forWeekOf: .now), "this week stays normal")
        let wednesday = stored.forWeek(of: nextWeek).day(for: 3)
        XCTAssertTrue(wednesday?.workout.title.hasPrefix("Calisthenics") == true)
        XCTAssertEqual(stored.forWeek(of: nextWeek).days.map(\.weekday), [1, 3, 5])
        XCTAssertEqual(stored.day(for: 3)?.workout.title, "Schultern & Arme", "the normal plan is kept")

        // Editing the plan later keeps the split and the adapted week.
        let edited = session.createPlan(from: PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5], sessionMinutes: 75,
            experience: .oneToThreeYears, goal: .maintenance, subGoals: [.upperBody, .strength], split: .arnold
        ), replacing: stored)
        XCTAssertEqual(edited.split, .arnold)
        XCTAssertNotNil(edited.override(forWeekOf: nextWeek))

        session.resetWeek(of: edited, weekOf: nextWeek)
        XCTAssertNil(session.plans.currentPlan()?.override(forWeekOf: nextWeek))
    }

    func testTrainedDaysOfThisWeekAreNotPlannedAgain() throws {
        let session = try makeSession()
        session.createPlan(from: PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: Array(1...7), sessionMinutes: 60,
            experience: .oneToThreeYears, goal: .maintenance
        ))
        session.workoutRepository.save(WorkoutSession(userId: session.user.id, startedAt: .now.addingTimeInterval(-1_800),
                                                      endedAt: .now, durationSeconds: 1_800, focus: .push))
        let today = TrainingPlan.weekday(of: .now)
        XCTAssertTrue(session.trainedWeekdays().contains(today))
        XCTAssertFalse(session.editableWeekdays(weekOf: .now).contains(today), "today was trained already")
        XCTAssertTrue(session.editableWeekdays(weekOf: .now).allSatisfy { $0 > today })
    }
}

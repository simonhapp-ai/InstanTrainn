import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// "Fragen neu beantworten" updates the profile – it must never throw away the user's plan.
@MainActor
final class ReplayAnswersTests: XCTestCase {
    private func makeSession() throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(), defaults: isolatedDefaults()
        )
    }

    func testASelfBuiltPlanSurvivesReplayedAnswers() throws {
        let session = try makeSession()
        let bench = ExerciseLibrary.exercise(named: "Bench Press")!
        let plan = session.plans.save(CustomPlanBuilder.plan(
            name: "Mein Push", userId: session.user.id, location: .gym, equipment: TrainingLocation.gym.defaultEquipment,
            sessionMinutes: 60, days: [CustomPlanDay(weekday: 2, title: "Push", exercises: [CustomPlanBuilder.entry(for: bench)])],
            library: session.workout.catalog.all))
        var draft = OnboardingDraft()
        draft.experience = .moreThanThreeYears
        draft.weekdays = [1, 3, 5]
        session.applyReplayedAnswers(draft)

        XCTAssertEqual(session.profile.experience, .moreThanThreeYears, "the answers are taken")
        let current = try XCTUnwrap(session.plans.currentPlan())
        XCTAssertEqual(current.id, plan.id)
        XCTAssertEqual(current.days, plan.days, "the self-built days stay exactly as built")
        XCTAssertEqual(current.name, "Mein Push")
    }

    func testAGeneratedPlanKeepsItsIdNameAndSports() throws {
        let session = try makeSession()
        let original = session.createPlan(from: PlanRequest(
            name: "Hyroxplan", location: .home, equipment: [], weekdays: [2, 4, 6], sessionMinutes: 45,
            experience: .oneToThreeYears, goal: .maintenance, disciplines: [.hyrox]))
        var draft = OnboardingDraft()
        draft.weekdays = [1, 3, 5]
        draft.location = .home
        draft.equipment = []
        session.applyReplayedAnswers(draft)

        let current = try XCTUnwrap(session.plans.currentPlan())
        XCTAssertEqual(current.id, original.id)
        XCTAssertEqual(current.name, "Hyroxplan")
        XCTAssertEqual(current.sports, [.hyrox], "a Hyrox athlete does not get a strength plan")
        XCTAssertEqual(current.weekdays, [1, 3, 5], "the new answers are used")
        XCTAssertEqual(session.plans.plans().filter(\.isActive).count, 1)
    }
}

import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

@MainActor
final class OnboardingIntegrationTests: XCTestCase {
    private func makeSession(user: AuthUser = AuthUser(id: UUID(), email: nil, isLocalOnly: true)) throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return SessionServices(
            user: user, context: ModelContext(container), supabase: nil, configuration: .preview,
            analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(),
            defaults: isolatedDefaults()
        )
    }

    func testOnboardingAnswersBecomeProfileStrengthAndFirstPlan() throws {
        let session = try makeSession()
        var draft = OnboardingDraft()
        draft.name = "Simon"
        draft.birthYear = 1994
        draft.sex = .male
        draft.heightCm = 182
        draft.weightKg = 82
        draft.targetWeightKg = 86
        draft.goal = .bulk
        draft.programWeeks = 12
        draft.experience = .oneToThreeYears
        draft.benchmarks = [StrengthBenchmark(exerciseId: Lib.bench.id, weight: 80, reps: 8)]
        draft.endurance = EnduranceBenchmarks(fiveKSeconds: 25 * 60, maxPushUps: 30)
        draft.injuries = [.knee]
        draft.location = .home
        draft.equipment = [.dumbbells, .pullUpBar, .bench]
        draft.weekdays = [1, 3, 5]
        draft.sessionMinutes = 45
        draft.bioAge = BioAgeAnswers(smoking: .never, sleepHours: 7.5, activeDaysPerWeek: 4, stress: .medium, alcoholDrinksPerWeek: 2)

        let plan = session.applyOnboarding(draft)

        let profile = session.profile
        XCTAssertEqual(profile.displayName, "Simon")
        XCTAssertEqual(profile.experience, .oneToThreeYears)
        XCTAssertEqual(profile.strengthBenchmarks?.count, 1)
        XCTAssertEqual(profile.targetWeightKg, 86)
        XCTAssertNotNil(profile.onboardingCompletedAt)
        XCTAssertNotNil(profile.goalEndDate)
        XCTAssertEqual(session.latestBodyWeight, 82)
        XCTAssertEqual(session.bioAgeStore.load()?.activeDaysPerWeek, 4, "bio-age answers stay on the device")

        // The strength profile now knows the user and applies it to any exercise.
        let strength = session.workout.strengthProfile
        XCTAssertEqual(strength.domains["horizontal_press"]?.source, .benchmark)
        XCTAssertNotNil(strength.endurance.vo2max)
        XCTAssertNotNil(strength.workingWeight(for: Lib.dbBench, reps: 10))

        // First plan: home equipment only, no knee-heavy lunges.
        XCTAssertEqual(session.plans.currentPlan()?.id, plan.id)
        XCTAssertEqual(plan.weekdays, [1, 3, 5])
        let exercises = plan.days.flatMap(\.workout.exercises).compactMap { ExerciseLibrary.exercise(id: $0.exerciseId) }
        XCTAssertTrue(exercises.allSatisfy { $0.isAvailable(with: draft.equipment) })
        XCTAssertFalse(exercises.contains { $0.movementPattern == .lunge })
    }

    func testOnlyOneActivePlanPerLocation() throws {
        let session = try makeSession()
        let request = PlanRequest(location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 4],
                                  sessionMinutes: 60, experience: .underOneYear, goal: .maintenance)
        let first = session.createPlan(from: request)
        let second = session.createPlan(from: request)
        let home = session.createPlan(from: PlanRequest(location: .home, equipment: [], weekdays: [2], sessionMinutes: 30,
                                                        experience: .underOneYear, goal: .maintenance))
        let active = session.plans.plans().filter(\.isActive).map(\.id)
        XCTAssertFalse(active.contains(first.id))
        XCTAssertTrue(active.contains(second.id))
        XCTAssertTrue(active.contains(home.id))
        XCTAssertEqual(session.plans.currentPlan(location: .home)?.id, home.id)
    }

    func testDemoAccountHasSampleDataAndLocalAccountStartsEmpty() throws {
        let demo = try makeSession(user: AuthUser(id: LocalAuthService.demoUserId, email: nil, isLocalOnly: true, hasSampleData: true))
        XCTAssertFalse(demo.workoutRepository.completedWorkouts().isEmpty)
        let local = try makeSession()
        XCTAssertTrue(local.workoutRepository.completedWorkouts().isEmpty)
        XCTAssertEqual(local.sync.status, .localOnly)
    }
}

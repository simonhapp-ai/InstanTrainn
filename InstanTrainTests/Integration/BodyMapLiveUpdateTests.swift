import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// The body map bubble must always show current values: after an edit in the bubble, a new body
/// weight (weight class) or a finished workout – without reopening anything.
@MainActor
final class BodyMapLiveUpdateTests: XCTestCase {
    private func makeSession() throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(),
            defaults: isolatedDefaults()
        )
        session.updateProfile { profile in
            profile.sex = .male
            profile.birthYear = Calendar.current.component(.year, from: .now) - 30
            profile.experience = .oneToThreeYears
        }
        session.logBodyWeight(80)
        return session
    }

    private func chest(_ session: SessionServices) -> MuscleInsight {
        MuscleInsight.make(.chest, workout: session.workout, session: session, stats: nil)
    }

    func testEditInTheBubbleUpdatesPercentAndStartWeightsRightAway() throws {
        let session = try makeSession()
        let estimate = chest(session)

        // "Genauere Daten": bench 110 × 5 – what SessionMuscleEditor saves.
        session.updateProfile { $0.strengthBenchmarks = [StrengthBenchmark(exerciseId: Lib.bench.id, weight: 110, reps: 5)] }
        let edited = chest(session)
        XCTAssertGreaterThan(edited.percent, estimate.percent)
        XCTAssertNotEqual(edited.lines, estimate.lines, "start weights follow the new value")
        XCTAssertTrue(edited.lines.contains { $0.source == StrengthSource.benchmark.displayName }, "\(edited.lines)")

        // A heavier weight class has a higher limit → the same lift is a smaller share.
        session.logBodyWeight(100)
        XCTAssertLessThan(chest(session).percent, edited.percent)
    }

    func testAFinishedWorkoutFeedsTheMapImmediately() throws {
        let session = try makeSession()
        let before = chest(session)
        let workout = session.workout
        workout.startWorkout(focus: .push)
        workout.addExercise(Lib.bench)
        workout.setWeight(120)
        workout.setReps(5)
        workout.completeSet()
        XCTAssertNotNil(workout.finishWorkout())
        workout.dismissSummary()

        let after = chest(session)
        XCTAssertGreaterThan(after.percent, before.percent)
        let benchLine = try XCTUnwrap(after.lines.first { $0.title == Lib.bench.title })
        XCTAssertEqual(benchLine.source, StrengthSource.history.displayName, "own history wins")
    }
}

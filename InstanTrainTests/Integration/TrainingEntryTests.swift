import XCTest
@testable import InstanTrain
import InstanTrainKit

/// Building a training yourself (dictated or picked), calibrating new exercises, and the lock
/// screen comparing the same set of the last workout.
@MainActor
final class TrainingEntryTests: XCTestCase {
    func testDictatedTrainingCanBeLoggedAfterwards() throws {
        let env = try TestEnvironment(syncEnabled: true)
        let service = env.makeService()
        let items = WorkoutDictation.parse("Bankdrücken 3 mal 10 mit 80, dann Latzug 3 mal 12 mit 55")
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!

        let logged = try XCTUnwrap(service.logManualWorkout(items, on: yesterday))

        XCTAssertNotNil(logged.endedAt)
        XCTAssertEqual(env.repository.completedWorkouts().count, 1)
        XCTAssertEqual(env.repository.allSets().count, 6)
        XCTAssertEqual(service.lastPerformance(for: Lib.bench.id)?.topSet?.weight, 80)
        XCTAssertEqual(service.lastPerformance(for: Lib.latPulldown.id)?.sets.count, 3)
        XCTAssertGreaterThan(env.store.pendingCount(), 0, "saved locally, waiting in the outbox")
    }

    func testDictatedTrainingCanBeStartedRightAway() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        let items = WorkoutDictation.parse("Bankdrücken 3 mal 10 mit 80 und Klimmzüge 3 mal 8")

        service.startWorkout(dictated: items)

        XCTAssertTrue(service.isActive)
        XCTAssertEqual(service.entries.count, 2)
        let bench = try XCTUnwrap(service.entries.first)
        XCTAssertEqual(bench.plannedSets, 3)
        XCTAssertEqual(service.draft(for: bench.id)?.weight, 80)
        XCTAssertEqual(service.draft(for: bench.id)?.reps, 10)
        XCTAssertEqual(service.plannedRepRange(for: Lib.bench.id), 10...10)
    }

    func testCalibrationTurnsTheFirstSetIntoAMeasurement() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.setWeight(60)
        service.setReps(10)
        XCTAssertFalse(service.needsCalibration(entryId: entry.id), "only after the first set")
        service.completeSet()
        XCTAssertTrue(service.needsCalibration(entryId: entry.id))

        service.calibrate(entryId: entry.id, reserve: .plenty)

        // 60 × 10 with 3+ left ≈ 60 × 14 → next set for 10 reps with 2 in reserve.
        XCTAssertEqual(service.completedSets(for: entry.id).first?.rir, WorkoutService.Reserve.plenty.rawValue)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 62.5)
        XCTAssertEqual(service.draft(for: entry.id)?.reps, 10)
        XCTAssertFalse(service.needsCalibration(entryId: entry.id), "asked once")
    }

    func testExercisesWithHistoryAreNotCalibrated() throws {
        let env = try TestEnvironment()
        env.seedWorkout(.push, daysAgo: 3, [(Lib.bench, [(80, 10)])])
        let service = env.makeService()
        service.reloadHistory()
        service.startWorkout(focus: .push)
        let entry = try XCTUnwrap(service.addExercise(Lib.bench))
        service.completeSet()
        XCTAssertFalse(service.needsCalibration(entryId: entry.id))
    }

    func testLockScreenComparesTheSameSetOfLastTime() throws {
        let env = try TestEnvironment()
        env.seedWorkout(.push, daysAgo: 3, [(Lib.bench, [(80, 10), (80, 8), (75, 8)])])
        let service = env.makeService()
        service.reloadHistory()
        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)

        var state = try XCTUnwrap(service.activityState())
        XCTAssertEqual(state.compareLabel, "Letztes Mal")
        XCTAssertEqual(state.compareText, "80 × 10")
        service.completeSet()
        state = try XCTUnwrap(service.activityState())
        XCTAssertEqual(state.compareText, "80 × 8", "set 2 against set 2")
        XCTAssertEqual(state.setProgressText, "Satz 2 / 3")
    }

    func testFirstTimeSaysTheStartIsAnEstimate() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .pull)
        service.addExercise(Lib.latPulldown)
        let state = try XCTUnwrap(service.activityState())
        XCTAssertEqual(state.compareLabel, "Start")
        XCTAssertEqual(state.compareText, "geschätzt")
    }
}

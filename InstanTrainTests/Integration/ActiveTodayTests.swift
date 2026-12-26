import SwiftData
import UIKit
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// Heute becomes the workout while one runs; exercise photos stay on the device; dictated
/// exercises join a running workout.
@MainActor
final class ActiveTodayTests: XCTestCase {
    func testWorkoutLivesInTheHeuteTab() throws {
        let model = AppModel(configuration: .preview, container: try PersistenceController.makeContainer(inMemory: true),
                             defaults: isolatedDefaults(),
                             photoDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                             autoLaunch: false)
        model.startLocal()
        let session = try XCTUnwrap(model.session)
        model.selectedTab = .plan
        XCTAssertFalse(model.isWorkoutPresented)

        session.workout.startWorkout(focus: .push)
        model.isWorkoutPresented = true
        XCTAssertEqual(model.selectedTab, .home, "showing the workout means switching to Heute")
        XCTAssertTrue(model.isWorkoutPresented)

        model.selectedTab = .understand
        XCTAssertFalse(model.isWorkoutPresented, "browsing another tab while the workout keeps running")
        XCTAssertTrue(session.workout.isActive)
        session.workout.discardWorkout()
    }

    func testExercisePhotosStayOnTheDevicePerUser() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("exercise-photos-\(UUID().uuidString)")
        let user = UUID()
        let store = ExercisePhotoStore(userId: user, baseDirectory: base)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 3_000, height: 2_000)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3_000, height: 2_000))
        }
        XCTAssertFalse(store.hasPhoto(for: Lib.bench.id))

        store.save(image, for: Lib.bench.id)

        XCTAssertTrue(store.hasPhoto(for: Lib.bench.id))
        let saved = try XCTUnwrap(ExercisePhotoStore(userId: user, baseDirectory: base).image(for: Lib.bench.id), "read back from disk")
        XCTAssertEqual(max(saved.size.width, saved.size.height), 1_200, accuracy: 1, "scaled down, aspect kept")
        XCTAssertNil(ExercisePhotoStore(userId: UUID(), baseDirectory: base).image(for: Lib.bench.id), "another user sees nothing")

        store.remove(for: Lib.bench.id)
        XCTAssertFalse(store.hasPhoto(for: Lib.bench.id))
        store.save(image, for: Lib.legPress.id)
        store.removeAll()
        XCTAssertFalse(store.hasPhoto(for: Lib.legPress.id))
    }

    func testDictatedExercisesJoinTheRunningWorkout() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)

        service.addDictated(WorkoutDictation.parse("Latzug 3 mal 12 mit 55 und Beinpresse 4 mal 10 mit 160"))

        XCTAssertEqual(service.entries.count, 3)
        let pulldown = try XCTUnwrap(service.entries.first { $0.resolvedExerciseId == Lib.latPulldown.id })
        XCTAssertEqual(pulldown.plannedSets, 3)
        XCTAssertEqual(service.draft(for: pulldown.id)?.weight, 55)
        XCTAssertEqual(service.draft(for: pulldown.id)?.reps, 12)
        let press = try XCTUnwrap(service.entries.first { $0.resolvedExerciseId == Lib.legPress.id })
        XCTAssertEqual(press.plannedSets, 4)
    }

    func testAcceptedVoiceChangeSwitchesAndTakesTheSaidWeight() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)
        service.addExercise(Lib.latPulldown)
        service.select(entryId: try XCTUnwrap(service.entries.first?.id))

        let proposal = try XCTUnwrap(ExerciseChangeMatcher.fromSpeech("Statt Bankdrücken Kurzhantel-Bankdrücken mit 28 Kilo", current: Lib.bench))
        XCTAssertEqual(proposal.exercise.id, Lib.dbBench.id)
        let entry = try XCTUnwrap(service.applyChange(proposal))

        XCTAssertEqual(entry.resolvedExerciseId, Lib.dbBench.id)
        XCTAssertEqual(service.currentEntryId, entry.id)
        XCTAssertEqual(service.draft(for: entry.id)?.weight, 28, "what was said wins over the estimate")
        XCTAssertFalse(service.entries.contains { $0.resolvedExerciseId == Lib.bench.id }, "an untouched exercise is replaced")
        XCTAssertEqual(service.nextOpenEntry.flatMap(service.exercise(for:))?.id, Lib.latPulldown.id)
        XCTAssertNil(service.setGoal(for: entry), "no history → no goal, the start stays an estimate")
    }

    func testSetupNotesStayOnTheDevice() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("exercise-setups-\(UUID().uuidString)")
        let user = UUID()
        let store = ExercisePhotoStore(userId: user, baseDirectory: base)
        store.setSetup("Life Fitness · Sitz 4", for: Lib.legPress.id)
        XCTAssertEqual(ExercisePhotoStore(userId: user, baseDirectory: base).setup(for: Lib.legPress.id), "Life Fitness · Sitz 4")
        XCTAssertNil(ExercisePhotoStore(userId: UUID(), baseDirectory: base).setup(for: Lib.legPress.id))
        store.removeAll()
        XCTAssertNil(ExercisePhotoStore(userId: user, baseDirectory: base).setup(for: Lib.legPress.id))
    }
}

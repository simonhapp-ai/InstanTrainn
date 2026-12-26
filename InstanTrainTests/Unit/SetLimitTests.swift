import XCTest
@testable import InstanTrain
import InstanTrainKit

/// Sets stop at the plan and the workout moves on by itself; machine photos go to the AI only after consent.
@MainActor
final class SetLimitTests: XCTestCase {
    private func twoExerciseWorkout(_ service: WorkoutService) {
        service.startWorkout(planned: PlannedWorkout(title: "Push", focus: .push, exercises: [
            PlannedExercise(exerciseId: Lib.bench.id, sets: 2, repMin: 8, repMax: 10),
            PlannedExercise(exerciseId: Lib.dbBench.id, sets: 2, repMin: 8, repMax: 12),
        ]))
    }

    func testLastPlannedSetMovesOnToTheNextExercise() throws {
        let env = try TestEnvironment()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = env.makeService(clock: { now })
        twoExerciseWorkout(service)
        let bench = try XCTUnwrap(service.currentEntry)
        service.setWeight(80)

        XCTAssertNotNil(service.completeSet())
        XCTAssertEqual(service.currentEntry?.id, bench.id, "one set to go")
        XCTAssertNil(service.lastFinish)
        now += 90
        XCTAssertNotNil(service.completeSet())

        let dumbbell = try XCTUnwrap(service.currentEntry)
        XCTAssertEqual(dumbbell.resolvedExerciseId, Lib.dbBench.id, "all planned sets → next exercise")
        XCTAssertEqual(service.lastFinish, ExerciseFinish(entryId: bench.id, title: Lib.bench.title, sets: 2,
                                                          hadRecord: !(service.records[bench.id] ?? []).isEmpty,
                                                          nextEntryId: dumbbell.id))
        XCTAssertEqual(service.restAnchor()?.since, now, "the rest keeps running on the next exercise")
        XCTAssertNil(service.restAnchor(at: now + 3_600), "an hour later it is no rest any more")
    }

    func testNoSetsBeyondThePlan() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        twoExerciseWorkout(service)
        let bench = try XCTUnwrap(service.currentEntry)
        service.setWeight(80)
        service.completeSet()
        service.completeSet()

        service.select(entryId: bench.id)
        XCTAssertNil(service.completeSet(), "no third set without asking for it")
        XCTAssertEqual(service.completedSets(for: bench.id).count, 2)
        XCTAssertEqual(service.entries.first { $0.id == bench.id }?.plannedSets, 2, "the plan does not grow by itself")

        // "Satz dazu" is the explicit way to one more – and after it the workout moves on again.
        service.addPlannedSet()
        XCTAssertNotNil(service.completeSet())
        XCTAssertEqual(service.completedSets(for: bench.id).count, 3)
        XCTAssertEqual(service.currentExercise?.id, Lib.dbBench.id)
    }

    func testTheLastExerciseStaysWhenEverythingIsDone() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        twoExerciseWorkout(service)
        service.setWeight(80)
        service.completeSet()
        service.completeSet()
        service.setWeight(30)
        service.completeSet()
        service.completeSet()

        XCTAssertEqual(service.currentExercise?.id, Lib.dbBench.id, "nothing open → stays, no suggestion added")
        XCTAssertEqual(service.entries.count, 2)
        XCTAssertNil(service.lastFinish?.nextEntryId)
        XCTAssertNil(service.nextOpenEntry)
        XCTAssertNil(service.completeSet())

        let state = try XCTUnwrap(service.activityState())
        XCTAssertEqual(state.setNumber, 2, "lock screen: never \"Satz 3 / 2\"")
        XCTAssertEqual(state.plannedSets, 2)
        XCTAssertEqual(state.hint, "Alles geschafft")
        service.handle(.completeSet)
        XCTAssertEqual(service.totalCompletedSets, 4, "\"Satz fertig\" on the lock screen does nothing more")
    }

    func testSkippingTheLastSetMovesOnWithoutLogging() throws {
        let env = try TestEnvironment()
        let service = env.makeService()
        twoExerciseWorkout(service)
        let bench = try XCTUnwrap(service.currentEntry)
        service.setWeight(80)
        service.completeSet()

        service.skipSet()

        XCTAssertEqual(service.currentExercise?.id, Lib.dbBench.id)
        XCTAssertEqual(service.entries.first { $0.id == bench.id }?.plannedSets, 1, "the open set is dropped")
        XCTAssertEqual(service.completedSets(for: bench.id).count, 1)
    }

    // MARK: Machine photo consent

    private func photo() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
    }

    private func defaults() -> UserDefaults {
        let name = "SetLimitTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testMachinePhotoIsOnlySentAfterConsent() async {
        let gemini = MockGeminiService()
        gemini.changeAnswer = ExerciseChangeAnswer(exerciseKey: Lib.legPress.name, setup: "Sitz 4", confidence: 0.9)
        let flow = ExerciseChangeFlow(defaults: defaults())

        await flow.read(photo: photo(), library: ExerciseLibrary.exercises, gemini: gemini)
        XCTAssertEqual(flow.phase, .photoConsent, "asked once, inside the block")
        XCTAssertTrue(gemini.sentPhotos.isEmpty, "nothing sent before the answer")

        await flow.answerPhotoConsent(true, library: ExerciseLibrary.exercises, gemini: gemini)
        XCTAssertEqual(gemini.sentPhotos.count, 1)
        XCTAssertLessThanOrEqual(gemini.sentPhotos[0].count, PhotoPrivacy.maxBytes)
        guard case .proposal(let proposal) = flow.phase else { return XCTFail("expected a proposal, got \(flow.phase)") }
        XCTAssertEqual(proposal.exercise.id, Lib.legPress.id)
        XCTAssertEqual(proposal.setup, "Sitz 4")
        XCTAssertNil(proposal.weight, "a photo never sets the weight")
    }

    func testWithoutConsentThePhotoStaysOnTheDevice() async {
        let gemini = MockGeminiService()
        gemini.changeAnswer = ExerciseChangeAnswer(exerciseKey: Lib.legPress.name)
        let store = defaults()
        store.set(false, forKey: ExerciseChangeFlow.photoConsentKey)
        let flow = ExerciseChangeFlow(defaults: store)

        await flow.read(photo: photo(), library: ExerciseLibrary.exercises, gemini: gemini)

        XCTAssertTrue(gemini.sentPhotos.isEmpty)
        guard case .notFound = flow.phase else { return XCTFail("no readable text, no consent → not found, got \(flow.phase)") }
    }
}

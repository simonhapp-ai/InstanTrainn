import XCTest
@testable import InstanTrainKit

/// Dictating a training instead of typing tables – on the device, no AI.
final class WorkoutDictationTests: XCTestCase {
    private func names(_ result: [DictatedExercise]) -> [String] { result.map(\.exercise.name) }

    func testSeveralExercisesWithSetsRepsAndWeights() {
        let result = WorkoutDictation.parse("Bankdrücken 3 mal 10 mit 80, dann Latzug 3 mal 12 mit 55 und Klimmzüge 3 mal 8")
        XCTAssertEqual(names(result), ["Bench Press", "Lat Pulldown", "Pull-Up"])
        XCTAssertEqual(result[0].sets, Array(repeating: DictatedSet(weight: 80, reps: 10), count: 3))
        XCTAssertEqual(result[1].sets, Array(repeating: DictatedSet(weight: 55, reps: 12), count: 3))
        XCTAssertEqual(result[2].sets, Array(repeating: DictatedSet(weight: nil, reps: 8), count: 3))
    }

    func testSpokenNumberWordsAndKilo() {
        let result = WorkoutDictation.parse("Kniebeuge drei mal fünf mit hundert Kilo")
        XCTAssertEqual(names(result), ["Squat"])
        XCTAssertEqual(result[0].sets.count, 3)
        XCTAssertEqual(result[0].sets.first, DictatedSet(weight: 100, reps: 5))
    }

    func testRepListGivesOneSetPerNumber() {
        let result = WorkoutDictation.parse("Kreuzheben 140 Kilo 5, 5, 4")
        XCTAssertEqual(result[0].sets.map(\.reps), [5, 5, 4])
        XCTAssertTrue(result[0].sets.allSatisfy { $0.weight == 140 })
    }

    func testWeightTimesReps() {
        let result = WorkoutDictation.parse("Bankdrücken 100 mal 5")
        XCTAssertEqual(result[0].sets, [DictatedSet(weight: 100, reps: 5)])
    }

    func testSetsAndRepsAsWords() {
        let result = WorkoutDictation.parse("Seitheben 3 Sätze 12 Wiederholungen 10 kg")
        XCTAssertEqual(names(result), ["Lateral Raise"])
        XCTAssertEqual(result[0].sets, Array(repeating: DictatedSet(weight: 10, reps: 12), count: 3))
        let a = WorkoutDictation.parse("Beinpresse 4 Sätze à 12 mit 160")
        XCTAssertEqual(a[0].sets, Array(repeating: DictatedSet(weight: 160, reps: 12), count: 4))
    }

    func testLongerNamesWinAndDecimals() {
        let result = WorkoutDictation.parse("Kurzhantel Bankdrücken 3 mal 10 mit 27,5 und Rumänisches Kreuzheben 3 mal 8 mit 90")
        XCTAssertEqual(names(result), ["Dumbbell Bench Press", "Romanian Deadlift"])
        XCTAssertEqual(result[0].sets.first?.weight, 27.5)
    }

    func testExerciseWithoutNumbersStaysForTheUserToFillIn() {
        let result = WorkoutDictation.parse("Butterfly und Trizeps 3 mal 12 mit 25")
        XCTAssertEqual(names(result), ["Pec Deck", "Triceps Pushdown"], "Butterfly is the machine now that the library has it")
        XCTAssertTrue(result[0].sets.isEmpty)
        XCTAssertEqual(result[1].sets.count, 3)
    }

    func testNothingRecognised() {
        XCTAssertTrue(WorkoutDictation.parse("heute war ein guter Tag").isEmpty)
    }
}

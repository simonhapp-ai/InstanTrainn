import XCTest
@testable import InstanTrainKit

final class ExerciseChangeTests: XCTestCase {
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    func testSpokenExerciseWithWeight() {
        let proposal = ExerciseChangeMatcher.fromSpeech("Ich mach stattdessen Schrägbankdrücken mit 30 Kilo", current: lib("Bench Press"))
        XCTAssertEqual(proposal?.exercise.name, "Incline Bench Press")
        XCTAssertEqual(proposal?.weight, 30)
        XCTAssertNil(proposal?.reps)
        XCTAssertEqual(proposal?.source, .speech)
    }

    func testStattNamesTheNewExerciseLastAndSettingsAreNotReps() {
        let proposal = ExerciseChangeMatcher.fromSpeech("Statt Bankdrücken die Brustpresse, Sitz 4", current: lib("Bench Press"))
        XCTAssertEqual(proposal?.exercise.name, "Machine Chest Press")
        XCTAssertEqual(proposal?.setup, "Sitz 4")
        XCTAssertNil(proposal?.reps)
    }

    func testSameMovementOnOtherEquipment() {
        let proposal = ExerciseChangeMatcher.fromSpeech("Ich mach das an der Maschine", current: lib("Bench Press"))
        XCTAssertEqual(proposal?.exercise.equipment, .machine)
        XCTAssertEqual(proposal?.exercise.movementPattern, lib("Bench Press").movementPattern)
    }

    func testNothingRecognisedLeavesItToTheAI() {
        XCTAssertNil(ExerciseChangeMatcher.fromSpeech("Das Ding da hinten am Fenster", current: lib("Bench Press")))
    }

    func testMachineLabelWithBrand() {
        let proposal = ExerciseChangeMatcher.fromLabel(["LIFE FITNESS", "SIGNATURE SERIES", "CHEST PRESS"])
        XCTAssertEqual(proposal?.exercise.name, "Machine Chest Press")
        XCTAssertEqual(proposal?.setup, "Life Fitness")
        XCTAssertEqual(proposal?.source, .label)
        XCTAssertEqual(ExerciseChangeMatcher.fromLabel(["Panatta", "Leg Extension"])?.exercise.name, "Leg Extension")
        XCTAssertNil(ExerciseChangeMatcher.fromLabel(["Max. 150 kg", "Seriennummer 123"]))
    }

    func testAIAnswerIsValidatedAgainstTheLibrary() throws {
        let keys = ["Machine Chest Press", "Bench Press"]
        let data = Data(#"{"success":true,"result":{"exercise_key":"machine chest press","weight_kg":900,"reps":10,"setup":"Life Fitness"}}"#.utf8)
        let answer = try GeminiResponseValidator.validateExerciseChange(data, allowedKeys: keys)
        XCTAssertEqual(answer.exerciseKey, "Machine Chest Press")
        XCTAssertNil(answer.weight, "Implausible weights are dropped")
        XCTAssertEqual(answer.reps, 10)
        XCTAssertEqual(answer.setup, "Life Fitness")
        let unknown = Data(#"{"exercise_key":"Pec Deck"}"#.utf8)
        XCTAssertThrowsError(try GeminiResponseValidator.validateExerciseChange(unknown, allowedKeys: keys))
    }

    func testMachinePhotoAnswerNeedsConfidenceAndNeverCarriesTrainingValues() throws {
        let keys = ["Leg Press", "Machine Chest Press"]
        let sure = Data(#"{"success":true,"result":{"exercise_key":"Leg Press","confidence":0.82,"weight_kg":100,"setup":"Panatta"}}"#.utf8)
        let answer = try GeminiResponseValidator.validateMachinePhoto(sure, allowedKeys: keys)
        XCTAssertEqual(answer.exerciseKey, "Leg Press")
        XCTAssertEqual(answer.confidence, 0.82)
        XCTAssertNil(answer.weight, "a photo never sets a weight")
        XCTAssertEqual(answer.setup, "Panatta")
        let unsure = Data(#"{"exercise_key":"Leg Press","confidence":0.3}"#.utf8)
        XCTAssertThrowsError(try GeminiResponseValidator.validateMachinePhoto(unsure, allowedKeys: keys))
        let missing = Data(#"{"exercise_key":"Leg Press"}"#.utf8)
        XCTAssertThrowsError(try GeminiResponseValidator.validateMachinePhoto(missing, allowedKeys: keys))
    }

    func testPhotoRequestEncodesTheImageOnlyWhenSet() throws {
        let text = try JSONSerialization.jsonObject(with: JSONEncoder().encode(GeminiParserRequest(task: .exerciseChange, input: "x"))) as? [String: Any]
        XCTAssertNil(text?["image"], "text tasks never send an image field")
        let photo = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            GeminiParserRequest(task: .machinePhoto, input: "x", candidates: ["Leg Press"], image: "/9j/AA=="))) as? [String: Any]
        XCTAssertEqual(photo?["image"] as? String, "/9j/AA==")
        XCTAssertEqual(photo?["task"] as? String, "machine_photo")
    }
}

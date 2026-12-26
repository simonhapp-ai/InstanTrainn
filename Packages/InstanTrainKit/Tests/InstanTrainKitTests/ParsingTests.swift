import XCTest
@testable import InstanTrainKit

final class RollingAverageTests: XCTestCase {
    func testSevenDayAverage() {
        let values = [80.4, 80.6, 80.5, 80.8, 80.6]
        let points = values.enumerated().map { WeightPoint(date: Fixtures.date(20 + $0.offset, hour: 7), value: $0.element) }
        let averages = RollingAverage.calculateRollingAverage(points, calendar: Fixtures.calendar)
        XCTAssertEqual(averages.count, 5)
        XCTAssertEqual(averages.first?.value ?? 0, 80.4, accuracy: 0.0001)
        XCTAssertEqual(averages.last?.value ?? 0, 80.58, accuracy: 0.0001)
    }

    func testWindowDropsOldValues() {
        let points = [
            WeightPoint(date: Fixtures.date(1), value: 90),
            WeightPoint(date: Fixtures.date(20), value: 80),
            WeightPoint(date: Fixtures.date(21), value: 82),
        ]
        let averages = RollingAverage.calculateRollingAverage(points, calendar: Fixtures.calendar)
        XCTAssertEqual(averages.last?.value ?? 0, 81, accuracy: 0.0001)
    }

    func testMultipleMeasurementsPerDayAreAveraged() {
        let points = [
            WeightPoint(date: Fixtures.date(20, hour: 7), value: 80),
            WeightPoint(date: Fixtures.date(20, hour: 21), value: 81),
        ]
        XCTAssertEqual(RollingAverage.dailyValues(points, calendar: Fixtures.calendar).first?.value ?? 0, 80.5, accuracy: 0.0001)
    }

    func testSummaryTrend() throws {
        let points = (0..<14).map { WeightPoint(date: Fixtures.date(10 + $0, hour: 7), value: 80 + Double($0) * 0.1) }
        let summary = try XCTUnwrap(RollingAverage.summary(points, calendar: Fixtures.calendar))
        XCTAssertEqual(summary.current, 81.3, accuracy: 0.0001)
        XCTAssertEqual(summary.weeklyTrend ?? 0, 0.7, accuracy: 0.0001)
    }
}

final class InputParserTests: XCTestCase {
    func testSetInputVariants() {
        XCTAssertEqual(SetInputParser.parse("80 x 10")?.weight, 80)
        XCTAssertEqual(SetInputParser.parse("80 x 10")?.reps, 10)
        XCTAssertEqual(SetInputParser.parse("80kg x 10")?.unit, .kg)
        XCTAssertEqual(SetInputParser.parse("80 kg 10")?.reps, 10)
        XCTAssertEqual(SetInputParser.parse("82,5×8")?.weight, 82.5)
        XCTAssertEqual(SetInputParser.parse("100 lbs x 5")?.unit, .lb)
        XCTAssertEqual(SetInputParser.parse("80 X 10 reps")?.reps, 10)
        XCTAssertNil(SetInputParser.parse("bench press"))
        XCTAssertNil(SetInputParser.parse("80"))
        XCTAssertNil(SetInputParser.parse("80 x 0"))
    }
}

final class GeminiValidationTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    func testEnvelopeErrors() {
        let keys = ["Bench Press"]
        XCTAssertThrowsError(try GeminiResponseValidator.validateExerciseChange(data("{not json"), allowedKeys: keys)) {
            XCTAssertEqual($0 as? GeminiValidationError, .malformedJSON)
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateExerciseChange(data(#"{"success": true}"#), allowedKeys: keys)) {
            XCTAssertEqual($0 as? GeminiValidationError, .missingField("result"))
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateExerciseChange(data(
            #"{"success": false, "error": {"code": "rate_limited", "message": "Too many requests"}}"#
        ), allowedKeys: keys)) {
            XCTAssertEqual($0 as? GeminiValidationError, .serviceError(code: "rate_limited", message: "Too many requests"))
        }
    }

    func testExerciseAlternativesAreRestrictedToKnownExercises() throws {
        let result = try GeminiResponseValidator.validateExerciseAlternatives(data("""
        {"success": true, "result": {"alternatives": [
          {"exercise": "Invented Super Press", "reason": "n/a", "confidence": 0.99},
          {"exercise": "incline dumbbell press", "reason": "similar pressing", "confidence": 0.7},
          {"exercise": "Dumbbell Bench Press", "reason": "similar chest pressing movement", "confidence": 0.86}
        ]}}
        """), allowedNames: ["Dumbbell Bench Press", "Incline Dumbbell Press", "Bench Press"])
        XCTAssertEqual(result.map(\.exercise), ["Dumbbell Bench Press", "Incline Dumbbell Press"])
    }

    func testExerciseAlternativesRejectInvalidConfidence() {
        XCTAssertThrowsError(try GeminiResponseValidator.validateExerciseAlternatives(data(
            #"{"alternatives": [{"exercise": "Bench Press", "reason": "x", "confidence": 3}]}"#
        ), allowedNames: ["Bench Press"]))
    }
}

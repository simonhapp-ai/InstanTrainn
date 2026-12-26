import XCTest
@testable import InstanTrainKit

final class OnboardingTextParserTests: XCTestCase {
    func testFullSpokenIntroduction() {
        let text = "Ich bin 31 Jahre alt, wiege 82 Kilo und will Muskeln aufbauen. Ich trainiere seit zwei Jahren "
            + "viermal pro Woche im Gym. Bankdrücken schaffe ich 80 kg mal 5, Kniebeuge 100 Kilo für 3. Meine Schulter zwickt manchmal."
        let profile = OnboardingTextParser.parse(text)
        XCTAssertEqual(profile.goal, .muscle)
        XCTAssertEqual(profile.experience, .oneToThreeYears)
        XCTAssertEqual(profile.location, .gym)
        XCTAssertEqual(profile.daysPerWeek, 4)
        XCTAssertEqual(profile.age, 31)
        XCTAssertEqual(profile.bodyWeightKg, 82)
        XCTAssertEqual(profile.injuries, [.shoulder])
        XCTAssertEqual(profile.benchmarks, [OnboardingBenchmark(exerciseKey: "Bench Press", weightKg: 80, reps: 5),
                                            OnboardingBenchmark(exerciseKey: "Squat", weightKg: 100, reps: 3)])
        XCTAssertEqual(profile.recognizedCount, 9)
    }

    func testIncompleteTextKeepsUnknownsEmpty() {
        let profile = OnboardingTextParser.parse("Ich will stärker werden und trainiere zu Hause, drei Mal die Woche.")
        XCTAssertEqual(profile.goal, .strength)
        XCTAssertEqual(profile.location, .home)
        XCTAssertEqual(profile.daysPerWeek, 3)
        XCTAssertNil(profile.age)
        XCTAssertNil(profile.bodyWeightKg)
        XCTAssertNil(profile.experience)
        XCTAssertTrue(profile.benchmarks.isEmpty)
        XCTAssertTrue(OnboardingTextParser.parse("Hallo").isEmpty)
    }

    func testConservativeDefaultsAndPitfalls() {
        // Weight without reps counts as one rep (never overestimates start weights).
        let bench = OnboardingTextParser.parse("Bankdrücken 82,5 Kilo").benchmarks
        XCTAssertEqual(bench, [OnboardingBenchmark(exerciseKey: "Bench Press", weightKg: 82.5, reps: 1)])
        // "Bankdrücken" / "Schulterdrücken" are exercises, not back or shoulder injuries; "seit 12 Jahren" is no age.
        let profile = OnboardingTextParser.parse("Schulterdrücken 50 kg, Bankdrücken 90 kg, ich trainiere seit 12 Jahren, Anfänger bin ich nicht")
        XCTAssertTrue(profile.injuries.isEmpty)
        XCTAssertNil(profile.age)
        XCTAssertEqual(profile.experience, .moreThanThreeYears)
        XCTAssertEqual(profile.benchmarks.map(\.exerciseKey), ["Overhead Press", "Bench Press"])
        XCTAssertEqual(OnboardingTextParser.parse("Ich bin neu, Rückenschmerzen und ein kaputtes Knie").injuries, [.lowerBack, .knee])
        XCTAssertEqual(OnboardingTextParser.parse("Ich bin Anfänger").experience, .new)
        XCTAssertEqual(OnboardingTextParser.parse("seit 8 Monaten dabei").experience, .underOneYear)
        XCTAssertNil(OnboardingTextParser.parse("Ich mache 80 kg x 5 im Training").daysPerWeek)
    }

    func testSplitFocusEquipmentAndTimeAreUnderstood() {
        let profile = OnboardingTextParser.parse("Ich trainiere nach dem Arnold-Split dreimal pro Woche im Gym, je eine Stunde. "
            + "Fokus Oberkörper und mehr Core. Zuhause habe ich Kurzhanteln und eine Klimmzugstange.")
        XCTAssertEqual(profile.split, .arnold)
        XCTAssertEqual(profile.sessionMinutes, 60)
        XCTAssertEqual(profile.focus, [.upperBody, .coreStrength])
        XCTAssertEqual(profile.equipment, [.dumbbells, .pullUpBar])
        XCTAssertEqual(profile.location, .gym)

        XCTAssertEqual(OnboardingTextParser.parse("Push Pull Beine, 75 Minuten").split, .pushPullLegs)
        XCTAssertEqual(OnboardingTextParser.parse("Ober- und Unterkörper im Wechsel").split, .upperLower)
        XCTAssertTrue(OnboardingTextParser.parse("Ober- und Unterkörper im Wechsel").focus.isEmpty, "a split, not a focus")
        XCTAssertTrue(OnboardingTextParser.parse("Langhantelstange und Bankdrücken").equipment == [.barbell], "no pull-up bar")
    }

    func testAIResultIsCompletedByTheParser() {
        let ai = OnboardingProfile(goal: .strength, daysPerWeek: 3)
        let parsed = OnboardingProfile(goal: .muscle, split: .arnold, focus: [.upperBody], sessionMinutes: 60)
        let merged = ai.filling(from: parsed)
        XCTAssertEqual(merged.goal, .strength, "AI wins where it answered")
        XCTAssertEqual(merged.split, .arnold)
        XCTAssertEqual(merged.focus, [.upperBody])
        XCTAssertEqual(merged.sessionMinutes, 60)
    }

    func testRecognisedLiftsBecomeBenchmarks() {
        let profile = OnboardingProfile(benchmarks: [OnboardingBenchmark(exerciseKey: "Bench Press", weightKg: 75, reps: 5),
                                                     OnboardingBenchmark(exerciseKey: "Unknown Lift", weightKg: 50, reps: 5)])
        let benchmarks = profile.strengthBenchmarks()
        XCTAssertEqual(benchmarks.count, 1)
        XCTAssertEqual(benchmarks.first?.exerciseId, ExerciseLibrary.exercise(named: "Bench Press")?.id)
    }
}

final class OnboardingProfileValidationTests: XCTestCase {
    func testValidPayload() throws {
        let json = #"{"success":true,"result":{"goal":"muscle","experience_level":"intermediate","training_location":"gym","days_per_week":4,"age":31,"body_weight_kg":82.5,"injuries":["shoulder"],"benchmarks":[{"exercise_key":"Bench Press","weight_kg":80,"reps":5}]}}"#
        let profile = try GeminiResponseValidator.validateOnboardingProfile(Data(json.utf8))
        XCTAssertEqual(profile.goal, .muscle)
        XCTAssertEqual(profile.experience, .oneToThreeYears)
        XCTAssertEqual(profile.location, .gym)
        XCTAssertEqual(profile.daysPerWeek, 4)
        XCTAssertEqual(profile.age, 31)
        XCTAssertEqual(profile.bodyWeightKg, 82.5)
        XCTAssertEqual(profile.injuries, [.shoulder])
        XCTAssertEqual(profile.benchmarks, [OnboardingBenchmark(exerciseKey: "Bench Press", weightKg: 80, reps: 5)])
    }

    func testIncompleteAndImplausibleFieldsAreDropped() throws {
        let json = #"{"goal":"fitness","days_per_week":12,"age":7,"body_weight_kg":"80,5","training_location":"moon","injuries":["shoulder","nose","shoulder"],"benchmarks":[{"exercise_key":"Made Up Press","weight_kg":80,"reps":5},{"exercise_key":"squat","weight_kg":900,"reps":3},{"exercise_key":"Deadlift","weight_kg":140,"reps":99}]}"#
        let profile = try GeminiResponseValidator.validateOnboardingProfile(Data(json.utf8))
        XCTAssertEqual(profile.goal, .fitness)
        XCTAssertNil(profile.daysPerWeek)
        XCTAssertNil(profile.age)
        XCTAssertNil(profile.location)
        XCTAssertEqual(profile.bodyWeightKg, 80.5)
        XCTAssertEqual(profile.injuries, [.shoulder])
        XCTAssertEqual(profile.benchmarks, [OnboardingBenchmark(exerciseKey: "Deadlift", weightKg: 140, reps: 30)])
    }

    func testMalformedOrEmptyPayloadsThrow() {
        XCTAssertThrowsError(try GeminiResponseValidator.validateOnboardingProfile(Data("not json".utf8)))
        XCTAssertThrowsError(try GeminiResponseValidator.validateOnboardingProfile(Data(#"{"goal":"wings","days_per_week":true}"#.utf8))) {
            XCTAssertEqual($0 as? GeminiValidationError, .emptyResult)
        }
        XCTAssertThrowsError(try GeminiResponseValidator.validateOnboardingProfile(Data(#"{"success":false,"error":{"code":"ai_unavailable","message":"x"}}"#.utf8))) {
            XCTAssertEqual($0 as? GeminiValidationError, .serviceError(code: "ai_unavailable", message: "x"))
        }
    }
}

final class StrengthMapTests: XCTestCase {
    func testBodyMapProjectionFollowsTheProfile() throws {
        let bench = try XCTUnwrap(ExerciseLibrary.exercise(named: "Bench Press"))
        let squat = try XCTUnwrap(ExerciseLibrary.exercise(named: "Squat"))
        let profile = StrengthProfileBuilder.build(performances: [],
                                                   benchmarks: [StrengthBenchmark(exerciseId: bench.id, weight: 110, reps: 5),
                                                                StrengthBenchmark(exerciseId: squat.id, weight: 60, reps: 5)],
                                                   endurance: nil, bodyWeight: 80, sex: .male, experience: .new)
        let intensities = StrengthMap.intensities(profile: profile)
        XCTAssertEqual(Set(intensities.keys), Set(MuscleGroup.allCases))
        XCTAssertTrue(intensities.values.allSatisfy { (0.15...1).contains($0) })
        // Strong bench, weak squat: the chest shows stronger than the legs.
        XCTAssertGreaterThan(intensities[.chest]!, intensities[.quads]!)
        XCTAssertEqual(StrengthMap.source(for: .chest, profile: profile), .benchmark)
        XCTAssertEqual(StrengthMap.source(for: .quads, profile: profile), .benchmark)
        XCTAssertEqual(StrengthMap.source(for: .biceps, profile: profile), .estimated)
        XCTAssertNotEqual(StrengthMap.level(for: .chest, profile: profile), StrengthMap.level(for: .quads, profile: profile))

        let example = try XCTUnwrap(StrengthMap.example(for: .chest, profile: profile))
        XCTAssertEqual(example.exercise.name, "Dumbbell Bench Press")
        XCTAssertEqual(example.source, .benchmark)
        XCTAssertGreaterThan(example.weight, 0)
        for muscle in MuscleGroup.allCases { XCTAssertNotNil(StrengthMap.example(for: muscle, profile: profile), "\(muscle)") }

        let lines = StrengthMap.propagationLines(benchmarks: [StrengthBenchmark(exerciseId: bench.id, weight: 75, reps: 5)])
        XCTAssertEqual(lines, ["Bankdrücken 75 kg × 5 → überträgt sich auf alle Druckübungen"])
    }
}

final class BodyMapLayoutTests: XCTestCase {
    func testEveryMuscleGroupIsTappableOnAtLeastOneSide() {
        let reachable = BodyMapRegion.groups(on: .front).union(BodyMapRegion.groups(on: .back))
        XCTAssertEqual(reachable, Set(MuscleGroup.allCases))
        XCTAssertTrue(BodyMapRegion.groups(on: .front).isSuperset(of: [.chest, .shoulders, .biceps, .core, .quads, .calves]))
        XCTAssertTrue(BodyMapRegion.groups(on: .back).isSuperset(of: [.back, .shoulders, .triceps, .glutes, .hamstrings, .calves]))
        for group in MuscleGroup.allCases {
            XCTAssertTrue(BodyMapRegion.groups(on: BodyMapRegion.preferredSide(for: group)).contains(group), "\(group)")
        }
        XCTAssertNil(BodyMapRegion.forearmsFront.muscleGroup, "detail regions are not tappable")
        XCTAssertEqual(BodyMapRegion.lats.muscleGroup, .back)
        XCTAssertEqual(BodyMapSide.front.flipped, .back)
    }

    func testStrengthTiersAndRecovery() {
        XCTAssertEqual(StrengthTier(level: .starter), .beginner)
        XCTAssertEqual(StrengthTier(level: .veryStrong), .strong)
        XCTAssertEqual(StrengthTier.allCases.map(\.label), ["Einsteiger", "Solide", "Fortgeschritten", "Stark"])
        let now = Date()
        XCTAssertEqual(RecoveryStatus(lastTrained: nil, now: now), .untrained)
        XCTAssertEqual(RecoveryStatus(lastTrained: now.addingTimeInterval(-20 * 3600), now: now), .recovering)
        XCTAssertEqual(RecoveryStatus(lastTrained: now.addingTimeInterval(-60 * 3600), now: now), .almostRecovered)
        XCTAssertEqual(RecoveryStatus(lastTrained: now.addingTimeInterval(-80 * 3600), now: now), .ready)
    }
}

final class StrengthLimitTests: XCTestCase {
    func testWellTrainedIsSeventyPercentAndTheLimitIsOutOfReach() throws {
        XCTAssertEqual(StrengthMap.percentOfLimit(index: 1.0), 70, accuracy: 0.01, "average well-trained lifter ≈ 70 %")
        XCTAssertEqual(StrengthMap.percentOfLimit(index: 2.0), 100, accuracy: 0.01)
        XCTAssertEqual(StrengthMap.percentOfLimit(index: 3.0), 100, accuracy: 0.01, "capped")
        XCTAssertEqual(StrengthMap.percentOfLimit(index: 0), 0)
        XCTAssertEqual(StrengthMap.percentOfLimit(index: 0.5), 49, accuracy: 0.5)
        let values = stride(from: 0.0, through: 2.0, by: 0.1).map(StrengthMap.percentOfLimit)
        XCTAssertEqual(values, values.sorted(), "monotonic")

        let profile = StrengthProfileBuilder.build(performances: [], benchmarks: [], endurance: nil, bodyWeight: 80, sex: .male,
                                                   experience: .oneToThreeYears)
        let limit = try XCTUnwrap(StrengthMap.limitOneRepMax(for: .chest, profile: profile))
        XCTAssertEqual(limit.exercise.name, "Bench Press")
        XCTAssertEqual(limit.kg, 167.5, "2 × intermediate standard (1.05 × 80 kg)")
    }

    func testMainAndAnchorExercises() {
        for muscle in MuscleGroup.allCases {
            let main = StrengthMap.mainExercises(for: muscle)
            XCTAssertTrue((1...3).contains(main.count), "\(muscle)")
            if [.chest, .back, .quads, .shoulders].contains(muscle) { XCTAssertEqual(main.count, 3, "\(muscle)") }
            XCTAssertTrue(main.allSatisfy { $0.muscleGroup == muscle && $0.isSelectable }, "\(muscle)")
            XCTAssertFalse(StrengthMap.anchorExercises(for: muscle).isEmpty, "\(muscle)")
        }
        XCTAssertEqual(StrengthMap.anchorExercises(for: .chest).map(\.name), ["Bench Press", "Incline Bench Press"])
        // Exercises the user knows come first.
        let curl = ExerciseLibrary.exercise(named: "Cable Curl")!
        let usage = [curl.id: ExerciseUsage(sessionCount: 8, lastUsed: .now)]
        XCTAssertEqual(StrengthMap.mainExercises(for: .biceps, usage: usage).first?.name, "Cable Curl")
    }
}

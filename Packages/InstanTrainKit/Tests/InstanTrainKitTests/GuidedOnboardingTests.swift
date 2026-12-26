import XCTest
@testable import InstanTrainKit

/// Answers are read in the context of their question – short spoken answers become a full profile.
final class GuidedOnboardingTests: XCTestCase {
    func testBasicsFromShortSpokenNumbers() {
        let basics = GuidedOnboarding.parse("31, männlich, 1,82 Meter, 82 Kilo", for: .basics)
        XCTAssertEqual(basics.age, 31)
        XCTAssertEqual(basics.sex, .male)
        XCTAssertEqual(basics.heightCm, 182)
        XCTAssertEqual(basics.bodyWeightKg, 82)
        XCTAssertEqual(GuidedOnboarding.answeredFields("31, männlich, 1,82 Meter, 82 Kilo", for: .basics), [.age, .sex, .height, .weight])

        let bare = GuidedOnboarding.parse("Ich bin eine Frau, 27, 168 und 61", for: .basics)
        XCTAssertEqual(bare.sex, .female)
        XCTAssertEqual(bare.age, 27)
        XCTAssertEqual(bare.heightCm, 168)
        XCTAssertEqual(bare.bodyWeightKg, 61)
    }

    func testGoalKilosAreTheDesiredWeight() {
        let goal = GuidedOnboarding.parse("Muskeln aufbauen, vor allem Oberkörper, Ziel 85 Kilo", for: .goal)
        XCTAssertEqual(goal.goal, .muscle)
        XCTAssertEqual(goal.targetWeightKg, 85)
        XCTAssertNil(goal.bodyWeightKg)
        XCTAssertEqual(goal.focus, [.upperBody])
    }

    func testScheduleStrengthEnduranceAndLimits() {
        let schedule = GuidedOnboarding.parse("Dreimal die Woche, eine Stunde. Zuhause habe ich Kurzhanteln.", for: .schedule)
        XCTAssertEqual(schedule.daysPerWeek, 3)
        XCTAssertEqual(schedule.sessionMinutes, 60)
        XCTAssertEqual(schedule.equipment, [.dumbbells])

        let strength = GuidedOnboarding.parse("Bankdrücken 80 Kilo mal 5, Kniebeuge 100 mal 5, 8 Klimmzüge", for: .strength)
        XCTAssertEqual(strength.benchmarks.map(\.exerciseKey), ["Bench Press", "Squat"])
        XCTAssertEqual(strength.endurance.maxPullUps, 8)

        let endurance = GuidedOnboarding.parse("5 Kilometer in 25 Minuten, 30 Liegestütze, eine Minute Plank", for: .endurance)
        XCTAssertEqual(endurance.endurance.fiveKSeconds, 1_500)
        XCTAssertEqual(endurance.endurance.maxPushUps, 30)
        XCTAssertEqual(endurance.endurance.plankSeconds, 60)
        XCTAssertEqual(GuidedOnboarding.parse("25:30 auf 5 km", for: .endurance).endurance.fiveKSeconds, 1_530)

        XCTAssertTrue(GuidedOnboarding.parse("Nein, alles gut", for: .limits).saysNoLimitations)
        XCTAssertEqual(GuidedOnboarding.parse("Mein Knie macht Probleme", for: .limits).injuries, [.knee])
    }

    /// What speech recognition really writes: number words, missing units, run-on sentences.
    func testSpokenWordsAndMissingUnits() {
        let words = GuidedOnboarding.parse("Ich bin einunddreißig Jahre alt männlich eins zweiundachtzig und wiege zweiundachtzig Kilo", for: .basics)
        XCTAssertEqual(words.age, 31)
        XCTAssertEqual(words.heightCm, 182)
        XCTAssertEqual(words.bodyWeightKg, 82)
        let noUnit = GuidedOnboarding.parse("Ich bin 31 und ein Mann bin 1,82 groß und wiege 82", for: .basics)
        XCTAssertEqual(noUnit.bodyWeightKg, 82, "not the age")
        XCTAssertEqual(noUnit.heightCm, 182)

        let lifts = GuidedOnboarding.parse("Bankdrücken 100 kg 5 Wiederholungen Kniebeuge 120 Kreuzheben 140 und 10 Klimmzüge", for: .strength)
        XCTAssertEqual(lifts.benchmarks.map(\.exerciseKey), ["Bench Press", "Squat", "Deadlift"])
        XCTAssertEqual(lifts.benchmarks.map(\.weightKg), [100, 120, 140], "each lift keeps its own weight")
        XCTAssertEqual(lifts.endurance.maxPullUps, 10)
        XCTAssertEqual(GuidedOnboarding.parse("Bankdrücken achtzig Kilo mal acht", for: .strength).benchmarks.first?.reps, 8)

        XCTAssertEqual(GuidedOnboarding.parse("seit einem halben Jahr zu Hause Ganzkörper", for: .experience).experience, .underOneYear)
        let run = GuidedOnboarding.parse("5 km in 24 Minuten 40 Liegestütze und 2 Minuten Plank", for: .endurance)
        XCTAssertNil(run.sessionMinutes, "a run time is no session length")
        XCTAssertEqual(run.endurance.plankSeconds, 120)
        XCTAssertEqual(GermanNumbers.value(of: "hundertzwanzig"), 120)
        XCTAssertNil(GermanNumbers.value(of: "eine"), "articles stay words")
    }

    func testAllAnswersBecomeOneProfile() {
        let profile = GuidedOnboarding.profile(from: [
            .basics: "31, männlich, 1,82 Meter, 82 Kilo",
            .goal: "Kraft aufbauen, Ziel 85 Kilo",
            .experience: "Seit zwei Jahren im Gym, Arnold Split",
            .schedule: "Dreimal die Woche, 75 Minuten",
            .strength: "Bankdrücken 80 kg mal 5",
            .endurance: "30 Liegestütze",
            .limits: "Schulter zwickt",
        ])
        XCTAssertEqual(profile.age, 31)
        XCTAssertEqual(profile.bodyWeightKg, 82, "today's weight from the basics, not the goal")
        XCTAssertEqual(profile.targetWeightKg, 85)
        XCTAssertEqual(profile.goal, .strength)
        XCTAssertEqual(profile.experience, .oneToThreeYears)
        XCTAssertEqual(profile.split, .arnold)
        XCTAssertEqual(profile.daysPerWeek, 3)
        XCTAssertEqual(profile.sessionMinutes, 75)
        XCTAssertEqual(profile.benchmarks.count, 1)
        XCTAssertEqual(profile.endurance.maxPushUps, 30)
        XCTAssertEqual(profile.injuries, [.shoulder])
        XCTAssertGreaterThanOrEqual(profile.recognizedCount, 12)
    }
}

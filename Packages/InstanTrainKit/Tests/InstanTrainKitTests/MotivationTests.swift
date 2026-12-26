import XCTest
@testable import InstanTrainKit

final class StreakTests: XCTestCase {
    let calendar = Fixtures.calendar

    func testDailyStreakCountsBackFromToday() {
        let today = Fixtures.date(30, hour: 20)
        let days = [30, 29, 28, 26].map { Fixtures.date($0, hour: 9) }
        let streak = StreakCalculator.dailyStreak(days: days, today: today, calendar: calendar)
        XCTAssertEqual(streak, Streak(count: 3, isCurrentDone: true))
    }

    func testOpenTodayKeepsTheStreakAlive() {
        let today = Fixtures.date(30, hour: 8)
        let days = [29, 28, 27].map { Fixtures.date($0, hour: 12) }
        XCTAssertEqual(StreakCalculator.dailyStreak(days: days, today: today, calendar: calendar),
                       Streak(count: 3, isCurrentDone: false))
        // A missed yesterday ends it.
        XCTAssertEqual(StreakCalculator.dailyStreak(days: [Fixtures.date(27)], today: today, calendar: calendar), .none)
        XCTAssertEqual(StreakCalculator.dailyStreak(days: [], today: today, calendar: calendar), .none)
    }

    func testSeveralEntriesOnOneDayCountOnce() {
        let today = Fixtures.date(30, hour: 21)
        let days = [Fixtures.date(30, hour: 8), Fixtures.date(30, hour: 13), Fixtures.date(30, hour: 19)]
        XCTAssertEqual(StreakCalculator.dailyStreak(days: days, today: today, calendar: calendar).count, 1)
    }

    func testWeeklyTrainingStreak() {
        // Mon 30 Nov 2026. Weeks starting 16, 23 Nov met the goal of 2; this week has 1 so far.
        let now = Fixtures.date(30, hour: 20)
        let sessions = [16, 18, 23, 26, 30].map { Fixtures.date($0) }
        let open = StreakCalculator.weeklyStreak(sessionDates: sessions, weeklyGoal: 2, now: now, calendar: calendar)
        XCTAssertEqual(open, Streak(count: 2, isCurrentDone: false))
        let done = StreakCalculator.weeklyStreak(sessionDates: sessions + [Fixtures.date(30, hour: 7)], weeklyGoal: 2,
                                                 now: now, calendar: calendar)
        XCTAssertEqual(done, Streak(count: 3, isCurrentDone: true))
        XCTAssertEqual(StreakCalculator.weekStart(of: Fixtures.date(29), calendar: calendar), Fixtures.date(23, hour: 0))
    }
}

final class WeekTrendTests: XCTestCase {
    let now = Fixtures.date(30, hour: 20)

    private func performance(_ exercise: ExerciseDefinition, _ weight: Double, _ reps: Int, daysAgo: Double) -> ExercisePerformance {
        ExercisePerformance(workoutId: UUID(), exerciseId: exercise.id, date: now.addingTimeInterval(-daysAgo * 86_400),
                            sets: [LoggedSet(setNumber: 1, weight: weight, reps: reps)])
    }

    private func trend(_ performances: [ExercisePerformance] = [], volume: (Double, Double), sessions: (Int, Int),
                       planned: Int? = nil) -> WeekTrendResult {
        WeekTrendEngine.evaluate(performances: performances, volumeLast7: volume.0, volumePrevious7: volume.1,
                                 sessionsLast7: sessions.0, sessionsPrevious7: sessions.1, plannedPerWeek: planned, now: now)
    }

    func testNoDataIsSteady() {
        XCTAssertEqual(trend(volume: (0, 0), sessions: (0, 0)).trend, .steady)
    }

    func testNewBestsMeanUp() {
        let result = trend([performance(Fixtures.bench, 80, 8, daysAgo: 9), performance(Fixtures.bench, 82.5, 8, daysAgo: 2)],
                           volume: (5_000, 5_200), sessions: (3, 3))
        XCTAssertEqual(result.trend, .up)
        XCTAssertEqual(result.progressedExercises, 1)
        XCTAssertEqual(result.reason, "Stärker bei 1 Übung")
        XCTAssertEqual(WeekTrend.up.symbol, "arrow.up.right")
    }

    func testMoreVolumeOrPlanFulfilledMeansUp() {
        XCTAssertEqual(trend(volume: (6_000, 5_000), sessions: (3, 3)).trend, .up)
        XCTAssertEqual(trend(volume: (5_000, 5_000), sessions: (3, 3), planned: 3).reason, "Wochenplan erfüllt")
        XCTAssertEqual(trend(volume: (2_000, 0), sessions: (1, 0)).reason, "Wieder im Training")
    }

    func testLessTrainingOrWeakerMeansDown() {
        XCTAssertEqual(trend(volume: (3_000, 5_000), sessions: (2, 3)).trend, .down)
        XCTAssertEqual(trend(volume: (0, 5_000), sessions: (0, 3)).trend, .down)
        let squat = ExerciseLibrary.exercise(named: "Squat")!
        let weaker = trend([performance(Fixtures.bench, 80, 8, daysAgo: 9), performance(Fixtures.bench, 70, 8, daysAgo: 2),
                            performance(squat, 100, 5, daysAgo: 10), performance(squat, 90, 5, daysAgo: 1)],
                           volume: (5_000, 5_000), sessions: (3, 3))
        XCTAssertEqual(weaker.trend, .down)
        XCTAssertEqual(weaker.regressedExercises, 2)
    }

    func testSameLevelIsSteady() {
        let result = trend([performance(Fixtures.bench, 80, 8, daysAgo: 9), performance(Fixtures.bench, 80, 8, daysAgo: 2)],
                           volume: (5_000, 5_050), sessions: (3, 3), planned: 4)
        XCTAssertEqual(result.trend, .steady)
        XCTAssertEqual(WeekTrend.steady.symbol, "arrow.right")
        XCTAssertEqual(WeekTrend.down.symbol, "arrow.down.right")
    }
}

final class PersonalRecordTests: XCTestCase {
    func testHeavierWeightIsARecord() throws {
        let previous = Fixtures.sets([(80, 8), (80, 8), (82.5, 5)])
        let record = try XCTUnwrap(PersonalRecordDetector.record(
            for: LoggedSet(setNumber: 1, weight: 85, reps: 3), exercise: Fixtures.bench, previous: previous))
        XCTAssertEqual(record.kind, .weight)
        XCTAssertEqual(record.value, 85)
        XCTAssertEqual(record.previous, 82.5)
        XCTAssertEqual(record.title, "Neues Bestgewicht")
    }

    func testMoreRepsAtAKnownWeightIsAnOneRepMaxRecord() throws {
        let previous = Fixtures.sets([(80, 8)])
        let record = try XCTUnwrap(PersonalRecordDetector.record(
            for: LoggedSet(setNumber: 2, weight: 80, reps: 9), exercise: Fixtures.bench, previous: previous))
        XCTAssertEqual(record.kind, .estimatedOneRepMax)
        XCTAssertGreaterThan(record.value, record.previous)
    }

    func testNoRecordWithoutHistoryOrForEqualSets() {
        XCTAssertNil(PersonalRecordDetector.record(for: LoggedSet(setNumber: 1, weight: 80, reps: 8),
                                                   exercise: Fixtures.bench, previous: []))
        XCTAssertNil(PersonalRecordDetector.record(for: LoggedSet(setNumber: 2, weight: 80, reps: 8),
                                                   exercise: Fixtures.bench, previous: Fixtures.sets([(80, 8)])))
        XCTAssertNil(PersonalRecordDetector.record(for: LoggedSet(setNumber: 1, weight: 20, reps: 10),
                                                   exercise: Fixtures.assistedPullUp, previous: Fixtures.sets([(30, 10)])))
        XCTAssertNil(PersonalRecordDetector.record(for: LoggedSet(setNumber: 1, weight: 0, reps: 70),
                                                   exercise: Fixtures.plank, previous: Fixtures.sets([(0, 60)])))
    }

    func testMilestonesAndVolumeComparison() {
        XCTAssertEqual(Milestones.workoutMilestone(previous: 0, current: 1), 1)
        XCTAssertEqual(Milestones.workoutMilestone(previous: 9, current: 10), 10)
        XCTAssertNil(Milestones.workoutMilestone(previous: 10, current: 11))
        XCTAssertEqual(Milestones.workoutText(25), "25. Training")
        XCTAssertNil(VolumeComparison.text(forKilograms: 40))
        XCTAssertEqual(VolumeComparison.text(forKilograms: 1_200), "So viel wie ein Kleinwagen")
        XCTAssertEqual(VolumeComparison.text(forKilograms: 1_900), "So viel wie ein Kleinwagen")
        XCTAssertEqual(VolumeComparison.text(forKilograms: 12_400), "So viel wie 2 Elefanten")
        XCTAssertEqual(VolumeComparison.text(forKilograms: 4_700), "So viel wie 2 Nashörner")
    }
}

final class CoachTests: XCTestCase {
    func testHomeMessagesFollowThePriorities() {
        XCTAssertEqual(CoachEngine.home(.init(isWorkoutActive: true, trainedToday: true)).title, "Dein Training läuft")
        XCTAssertEqual(CoachEngine.home(.init(trainedToday: true, plannedTodayTitle: "Push")).mood, .celebrate)
        XCTAssertEqual(CoachEngine.home(.init(plannedTodayTitle: "Ganzkörper A", sessionsThisWeek: 3, weeklyGoal: 3)).title,
                       "Wochenziel geschafft")
        XCTAssertEqual(CoachEngine.home(.init(plannedTodayTitle: "Ganzkörper A", sessionsThisWeek: 1, weeklyGoal: 3)).title,
                       "Heute: Ganzkörper A")
        XCTAssertEqual(CoachEngine.home(.init(trend: .down)).mood, .nudge)
        XCTAssertEqual(CoachEngine.home(.init(nextPlanned: "Mittwoch")).text, "Erholung macht dich stärker. Nächstes Training: Mittwoch.")
    }

    func testNutritionMessages() {
        let open = Streak(count: 4, isCurrentDone: false)
        let done = Streak(count: 5, isCurrentDone: true)
        XCTAssertEqual(CoachEngine.nutrition(.init(calories: 0, calorieTarget: 2400, protein: 0, proteinTarget: 140, streak: open, hour: 9)).text,
                       "Trag heute eine Mahlzeit ein – dann wird es Tag 5.")
        XCTAssertEqual(CoachEngine.nutrition(.init(calories: 0, calorieTarget: nil, protein: 0, proteinTarget: nil, streak: .none, hour: 9)).title,
                       "Leg los")
        XCTAssertEqual(CoachEngine.nutrition(.init(calories: 2000, calorieTarget: 2400, protein: 150, proteinTarget: 140, streak: done, hour: 20)).title,
                       "Eiweißziel erreicht")
        XCTAssertEqual(CoachEngine.nutrition(.init(calories: 900, calorieTarget: 2400, protein: 40, proteinTarget: 140, streak: done, hour: 16)).text,
                       "Noch 100 g – z. B. Skyr, Quark, Eier oder Hähnchen.")
        XCTAssertEqual(CoachEngine.nutrition(.init(calories: 3000, calorieTarget: 2400, protein: 100, proteinTarget: 140, streak: done, hour: 21)).title,
                       "Über dem Ziel")
        XCTAssertEqual(CoachEngine.nutrition(.init(calories: 1200, calorieTarget: 2400, protein: 90, proteinTarget: 140, streak: done, hour: 12)).text,
                       "5 Tage in Folge – weiter so.")
    }

    func testRestTimerRecommendations() {
        XCTAssertEqual(RestTimer.recommendedSeconds(for: ExerciseLibrary.exercise(named: "Squat")!), 180)
        XCTAssertEqual(RestTimer.recommendedSeconds(for: Fixtures.bench), 120)
        XCTAssertEqual(RestTimer.recommendedSeconds(for: Fixtures.lateralRaise), 90)
        XCTAssertEqual(RestTimer.recommendedSeconds(for: Fixtures.plank), 60)
    }
}


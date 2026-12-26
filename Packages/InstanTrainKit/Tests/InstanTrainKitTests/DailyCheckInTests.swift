import XCTest
@testable import InstanTrainKit

/// Daily check-in, the daily streak, regeneration and the strength trend on "Heute".
final class DailyCheckInTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func date(_ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 10))! }

    func testCheckInIsOnePerUserAndDay() throws {
        let user = UUID()
        let morning = DailyCheckIn(userId: user, day: date(2), feeling: .tired, calendar: calendar)
        let evening = DailyCheckIn(userId: user, day: date(2).addingTimeInterval(8 * 3600), feeling: .normal, food: .onTrack, calendar: calendar)
        XCTAssertEqual(morning.id, evening.id, "two devices write the same row")
        XCTAssertEqual(morning.day, "2026-12-02")
        XCTAssertNotEqual(morning.id, DailyCheckIn(userId: user, day: date(3), feeling: .normal, calendar: calendar).id)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: SyncCoding.encodeRow(morning)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set(DailyCheckIn.tableColumns))
        XCTAssertEqual(object["feeling"] as? Int, 3)
        XCTAssertTrue(object["food"] is NSNull)
        XCTAssertEqual(morning.date(calendar: calendar), calendar.startOfDay(for: date(2)))
    }

    func testTrainingDaysNeedTheFullTrainingFreeDaysTheCheckIn() {
        XCTAssertTrue(DailyStreak.Day(planned: true, trainedFully: true, trainedAny: true, feeling: nil).counts)
        XCTAssertFalse(DailyStreak.Day(planned: true, trainedFully: false, trainedAny: true, feeling: .normal).counts,
                       "a check-in alone is not enough on a training day")
        XCTAssertTrue(DailyStreak.Day(planned: true, trainedFully: false, trainedAny: false, feeling: .sick).counts,
                      "sick turns a training day into a rest day")
        XCTAssertTrue(DailyStreak.Day(planned: false, trainedFully: false, trainedAny: false, feeling: .tired).counts)
        XCTAssertTrue(DailyStreak.Day(planned: false, trainedFully: false, trainedAny: true, feeling: nil).counts)
        XCTAssertFalse(DailyStreak.Day(planned: false, trainedFully: false, trainedAny: false, feeling: nil).counts)
        XCTAssertEqual(DailyStreak.todo(for: DailyStreak.Day(planned: true, trainedFully: false, trainedAny: true, feeling: .normal)),
                       "Training komplett eintragen")
        XCTAssertEqual(DailyStreak.todo(for: DailyStreak.Day(planned: false, trainedFully: false, trainedAny: false, feeling: nil)),
                       "Kurzer Check-in")
    }

    func testStreakCountsBackAndAnOpenTodayDoesNotBreakIt() {
        // Dec 1 training done, Dec 2 rest + check-in, Dec 3 sick on a training day, Dec 4 (today) open.
        let days: [Int: DailyStreak.Day] = [
            1: .init(planned: true, trainedFully: true, trainedAny: true, feeling: .normal),
            2: .init(planned: false, trainedFully: false, trainedAny: false, feeling: .tired),
            3: .init(planned: true, trainedFully: false, trainedAny: false, feeling: .sick),
            4: .init(planned: true, trainedFully: false, trainedAny: false, feeling: .normal),
        ]
        let streak = DailyStreak.streak(today: date(4), calendar: calendar) { day in
            days[self.calendar.component(.day, from: day)] ?? .init(planned: false, trainedFully: false, trainedAny: false, feeling: nil)
        }
        XCTAssertEqual(streak.count, 3)
        XCTAssertFalse(streak.isCurrentDone)
    }

    func testTrainingIsCompleteOnlyWithEveryPlannedSet() {
        let bench = UUID(), row = UUID(), dumbbell = UUID()
        let planned = PlannedWorkout(title: "Push", focus: .push, exercises: [
            PlannedExercise(exerciseId: bench, sets: 3, repMin: 6, repMax: 10),
            PlannedExercise(exerciseId: row, sets: 2, repMin: 8, repMax: 12),
        ])
        XCTAssertTrue(TrainingCompletion.isComplete(planned: planned, logged: [.init(exerciseId: bench, sets: 3), .init(exerciseId: row, sets: 2)]))
        XCTAssertFalse(TrainingCompletion.isComplete(planned: planned, logged: [.init(exerciseId: bench, sets: 3), .init(exerciseId: row, sets: 1)]))
        XCTAssertFalse(TrainingCompletion.isComplete(planned: planned, logged: [.init(exerciseId: bench, sets: 3)]))
        // Switched to dumbbells (conversion): still the planned exercise.
        XCTAssertTrue(TrainingCompletion.isComplete(planned: planned, logged: [
            .init(exerciseId: dumbbell, sourceExerciseId: bench, sets: 3), .init(exerciseId: row, sets: 2)]))
    }

    func testRecoveryLevels() {
        XCTAssertEqual(Recovery.level(sleepHours: 7.6, feeling: .strong, food: .onTrack, hardSetsLast48h: 10), .good)
        XCTAssertEqual(Recovery.level(sleepHours: 6.5, feeling: .normal, food: nil, hardSetsLast48h: 10), .okay)
        XCTAssertEqual(Recovery.level(sleepHours: 5.2, feeling: .tired, food: nil, hardSetsLast48h: 10), .low)
        XCTAssertEqual(Recovery.level(sleepHours: 8, feeling: .sick, food: .onTrack, hardSetsLast48h: 0), .rest)
        XCTAssertEqual(Recovery.level(sleepHours: nil, feeling: nil, food: nil, hardSetsLast48h: 0), .okay, "no data – no drama")
        XCTAssertEqual(Recovery.Sleep(hours: 7.2).displayName, "Schlaf war gut")
    }

    func testStrengthTrendComparesRecentTrainingWithBefore() throws {
        let bench = ExerciseLibrary.exercise(named: "Bench Press")!
        let now = date(30)
        func session(_ daysAgo: Int, _ weight: Double) -> ExercisePerformance {
            ExercisePerformance(workoutId: UUID(), exerciseId: bench.id, date: now.addingTimeInterval(-Double(daysAgo) * 86_400),
                                sets: [LoggedSet(setNumber: 1, weight: weight, reps: 8)])
        }
        let change = try XCTUnwrap(StrengthTrend.change(performances: [session(40, 80), session(3, 84)], benchmarks: [], endurance: nil,
                                                        bodyWeight: 82, sex: .male, experience: .oneToThreeYears, now: now))
        XCTAssertEqual(change, 0.05, accuracy: 0.001)
        XCTAssertNil(StrengthTrend.change(performances: [session(40, 80)], benchmarks: [], endurance: nil,
                                          bodyWeight: 82, sex: .male, experience: .oneToThreeYears, now: now), "nothing recent")
    }
}

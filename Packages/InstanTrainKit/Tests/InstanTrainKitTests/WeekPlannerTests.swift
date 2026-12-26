import XCTest
@testable import InstanTrainKit

/// The week adapts to what is possible – the goals never change.
final class WeekPlannerTests: XCTestCase {
    private let user = UUID()
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }
    private func exercise(_ id: UUID) -> ExerciseDefinition { ExerciseLibrary.exercises.first { $0.id == id }! }

    /// Arnold split 3× a week in the gym, goals: upper-body focus + strength.
    private func arnoldPlan(subGoals: [SubGoal] = [.upperBody, .strength]) -> TrainingPlan {
        PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5], sessionMinutes: 60,
            experience: .oneToThreeYears, goal: .maintenance, subGoals: subGoals, split: .arnold
        ), userId: user)
    }

    private func request(_ plan: TrainingPlan, _ days: [(Int, DaySetting)], bars: Set<AvailableEquipment> = [.pullUpBar],
                         completed: Set<Int> = []) -> WeekPlanner.Request {
        WeekPlanner.Request(plan: plan, availability: days.map { DayAvailability(weekday: $0.0, setting: $0.1) },
                            bodyweightEquipment: bars, experience: .oneToThreeYears, goal: .maintenance,
                            completedWeekdays: completed)
    }

    // MARK: Split choice

    func testArnoldSplitIsChestBackShouldersArmsLegs() {
        let plan = arnoldPlan()
        XCTAssertEqual(plan.split, .arnold)
        XCTAssertEqual(plan.days.map(\.workout.title), ["Brust & Rücken", "Schultern & Arme", "Beine"])
        let arms = plan.days[1].workout.exercises.map { exercise($0.exerciseId).muscleGroup }
        XCTAssertTrue(arms.contains(.biceps) && arms.contains(.triceps) && arms.contains(.shoulders))
        let chestBack = Set(plan.days[0].workout.exercises.map { exercise($0.exerciseId).muscleGroup })
        XCTAssertTrue(chestBack.isSuperset(of: [.chest, .back]))
    }

    func testSplitsThatDoNotFitTheDaysFallBackToTheRecommendation() {
        let plan = PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 4], sessionMinutes: 60,
            experience: .oneToThreeYears, goal: .bulk, split: .pushPullLegs
        ), userId: user)
        XCTAssertTrue(plan.days.allSatisfy { $0.workout.title.hasPrefix("Ganzkörper") }, "2 days PPL would skip legs")
        XCTAssertFalse(PlanSplit.arnold.suits(days: 2))
        XCTAssertTrue(PlanSplit.arnold.suits(days: 6))
    }

    // MARK: Holiday: 2× gym + calisthenics instead of 3× gym

    func testHolidayWeekKeepsHeavyLiftsInTheGymAndTheUpperBodyFocus() {
        let plan = arnoldPlan()
        let request = request(plan, [(1, .gym), (2, .rest), (3, .bodyweight), (4, .rest), (5, .gym), (6, .rest), (7, .rest)])
        let result = WeekPlanner.adapt(request)

        XCTAssertEqual(result.days.map(\.weekday), [1, 3, 5])
        // Body-weight day: nothing that needs more than a pull-up bar.
        let wednesday = result.days.first { $0.weekday == 3 }!
        XCTAssertTrue(wednesday.workout.exercises.allSatisfy { exercise($0.exerciseId).isAvailable(with: [.pullUpBar]) })
        XCTAssertTrue(wednesday.workout.title.hasPrefix("Calisthenics"))
        // Strength: the heavy barbell lifts stay on gym days.
        let gymExercises = Set(result.days.filter { $0.weekday != 3 }.flatMap { $0.workout.exercises.map(\.exerciseId) })
        for name in ["Bench Press", "Squat"] {
            XCTAssertTrue(gymExercises.contains(lib(name).id), "\(name) stays loaded")
        }
        XCTAssertFalse(result.heavyLifts.isEmpty)
        // Upper-body focus keeps (almost) all of its volume; legs may give a little.
        XCTAssertGreaterThanOrEqual(result.focusCoverage, 0.85)
        XCTAssertGreaterThanOrEqual(result.coverage(of: WeekPlanner.upperBody), 0.9)
        XCTAssertGreaterThan(result.coverage(of: WeekPlanner.lowerBody), 0.3, "legs are kept, not dropped")
        // Every session fits its time.
        for day in result.days {
            XCTAssertLessThanOrEqual(day.workout.exercises.reduce(0) { $0 + $1.sets }, PlanGenerator.setBudget(minutes: 60))
        }
        XCTAssertFalse(result.notes.isEmpty)
        XCTAssertTrue(result.notes.contains { $0.contains("Gym-Tagen") }, "\(result.notes)")
        // Time left on the calisthenics day goes to the focus: pulling with the bar.
        XCTAssertTrue(wednesday.workout.exercises.contains { exercise($0.exerciseId).muscleGroup == .back })
        XCTAssertGreaterThanOrEqual(Set(result.days.filter { day in
            day.workout.exercises.contains { exercise($0.exerciseId).muscleGroup == .chest }
        }.map(\.weekday)).count, 3, "chest (focus) three times a week")
    }

    func testOnlyTwoGymDaysPutsTheFocusFirst() {
        let plan = arnoldPlan()
        let result = WeekPlanner.adapt(request(plan, [(1, .gym), (3, .rest), (5, .gym)]))
        XCTAssertEqual(result.days.count, 2)
        XCTAssertGreaterThan(result.coverage(of: WeekPlanner.upperBody), result.coverage(of: WeekPlanner.lowerBody))
        XCTAssertFalse(result.dropped.isEmpty, "two sessions cannot hold three")
        let droppedMuscles = result.dropped.map { exercise($0).muscleGroup }
        XCTAssertFalse(droppedMuscles.contains(.chest), "focus muscles are dropped last")
    }

    // MARK: Arms are due, but only body weight that day

    func testArmsDayWithOnlyBodyweightMovesOrSwapsTheArmWork() {
        let plan = arnoldPlan(subGoals: [.muscle])
        // From Wednesday: Wednesday only body weight (no bars), Friday gym as usual.
        let result = WeekPlanner.adapt(request(plan, [(3, .bodyweight), (4, .rest), (5, .gym), (6, .rest), (7, .rest)],
                                               bars: [], completed: [1]))
        let wednesday = result.days.first { $0.weekday == 3 }!
        XCTAssertTrue(wednesday.workout.exercises.allSatisfy { exercise($0.exerciseId).isAvailable(with: []) })
        XCTAssertGreaterThan(result.newVolume[.biceps] ?? 0, 0, "biceps still trained this week")
        XCTAssertGreaterThan(result.newVolume[.triceps] ?? 0, 0)
        XCTAssertGreaterThan(result.newVolume[.shoulders] ?? 0, 0)
        XCTAssertFalse(result.swaps.isEmpty)
        // Monday was trained already: its work is not planned again.
        XCTAssertNil(result.days.first { $0.weekday == 1 })
    }

    func testStoredWeekKeepsEarlierDaysAndOverridesTheRest() {
        var plan = arnoldPlan()
        let calendar = Calendar(identifier: .gregorian)
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 9))!
        let request = request(plan, [(3, .bodyweight), (4, .rest), (5, .gym), (6, .rest), (7, .rest)])
        let result = WeekPlanner.adapt(request)
        let week = WeekPlanner.week(request, result: result, weekOf: wednesday, reason: .vacation, now: wednesday, calendar: calendar)
        XCTAssertEqual(week.weekStart, calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        plan.setOverride(week, forWeekOf: wednesday, now: wednesday, calendar: calendar)

        XCTAssertEqual(plan.days(forWeekOf: wednesday, calendar: calendar).first?.workout.title, "Brust & Rücken", "Monday unchanged")
        XCTAssertTrue(plan.day(on: wednesday, calendar: calendar)?.workout.title.hasPrefix("Calisthenics") == true)
        let nextWeek = calendar.date(byAdding: .day, value: 7, to: wednesday)!
        XCTAssertEqual(plan.day(on: nextWeek, calendar: calendar)?.workout.title, "Schultern & Arme", "next week is normal again")

        // Old weeks are pruned, a new week for the same dates replaces the old one.
        plan.setOverride(week, forWeekOf: wednesday, now: wednesday, calendar: calendar)
        XCTAssertEqual(plan.weekOverrides?.count, 1)
        plan.setOverride(nil, forWeekOf: wednesday, now: wednesday, calendar: calendar)
        XCTAssertNil(plan.weekOverrides)

        // Round trip as a Supabase row.
        plan.setOverride(week, forWeekOf: wednesday, now: wednesday, calendar: calendar)
        let decoded = try? SyncCoding.makeDecoder().decode(TrainingPlan.self, from: SyncCoding.encodeRow(plan))
        XCTAssertEqual(decoded?.weekOverrides?.first?.days.count, week.days.count)
        XCTAssertEqual(decoded?.split, PlanSplit.arnold)
    }

    // MARK: Understanding the wish

    func testHolidaySentenceBecomesTheRightDays() {
        let wish = WeekWishParser.parse("Ich bin nächste Woche im Urlaub, kann nur zweimal ins Gym und sonst nur Calisthenics machen. Im Park gibt es eine Klimmzugstange.")
        XCTAssertEqual(wish.reason, .vacation)
        XCTAssertTrue(wish.nextWeek)
        XCTAssertEqual(wish.gymSessions, 2)
        XCTAssertTrue(wish.bodyweightFillsRest)
        XCTAssertTrue(wish.equipment.contains(.pullUpBar))
        let days = wish.availability(planWeekdays: [1, 3, 5], editable: Array(1...7))
        XCTAssertEqual(days.filter { $0.setting == .gym }.map(\.weekday), [1, 5])
        XCTAssertEqual(days.filter { $0.setting == .bodyweight }.map(\.weekday), [3])
        XCTAssertTrue(wish.labels.contains("2× Gym"))
    }

    func testMidWeekHolidayStillGetsACalisthenicsDay() {
        // Tuesday: Monday is over, Wednesday and Friday are the usual gym days.
        let wish = WeekWishParser.parse("Urlaub: nur 2× ins Gym, sonst Calisthenics")
        let days = wish.availability(planWeekdays: [1, 3, 5], editable: Array(2...7))
        XCTAssertEqual(days.filter { $0.setting == .gym }.map(\.weekday), [3, 5], "gym on the usual days")
        XCTAssertEqual(days.filter { $0.setting == .bodyweight }.count, 1)
        XCTAssertFalse(days.filter { $0.setting == .bodyweight }.contains { [3, 5].contains($0.weekday) })
    }

    func testOnlyBodyweightAndNamedDays() {
        let hotel = WeekWishParser.parse("Dienstreise, nur Hotelzimmer ohne Geräte, 30 Minuten")
        XCTAssertEqual(hotel.reason, .travel)
        XCTAssertTrue(hotel.onlyBodyweight)
        XCTAssertEqual(hotel.sessionMinutes, 30)
        XCTAssertTrue(hotel.availability(planWeekdays: [1, 3, 5], editable: Array(1...7)).filter { $0.setting != .rest }
            .allSatisfy { $0.setting == .bodyweight })

        let named = WeekWishParser.parse("Montag und Freitag Gym, Mittwoch frei, Samstag Calisthenics")
        let days = named.availability(planWeekdays: [1, 3, 5], editable: Array(1...7))
        XCTAssertEqual(days.first { $0.weekday == 1 }?.setting, .gym)
        XCTAssertEqual(days.first { $0.weekday == 5 }?.setting, .gym, "\"freitag\" is not \"frei\"")
        XCTAssertEqual(days.first { $0.weekday == 3 }?.setting, .rest)
        XCTAssertEqual(days.first { $0.weekday == 6 }?.setting, .bodyweight)
    }

    func testNothingSaidKeepsThePlanDays() {
        let wish = WeekWishParser.parse("")
        XCTAssertTrue(wish.isEmpty)
        XCTAssertEqual(wish.availability(planWeekdays: [1, 3, 5], editable: [3, 4, 5, 6, 7]).filter { $0.setting == .gym }.map(\.weekday), [3, 5])
    }
}

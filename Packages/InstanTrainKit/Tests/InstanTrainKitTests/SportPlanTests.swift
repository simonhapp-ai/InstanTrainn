import XCTest
@testable import InstanTrainKit

/// Plans for more than the gym: running, Hyrox, calisthenics, endurance – asked first in the setup.
final class SportPlanTests: XCTestCase {
    private let user = UUID()
    private func exercise(_ id: UUID) -> ExerciseDefinition { ExerciseLibrary.exercises.first { $0.id == id }! }

    private func plan(_ sports: [TrainingDiscipline], days: [Int], equipment: Set<AvailableEquipment> = AvailableEquipment.typicalGym,
                      experience: ExperienceLevel = .oneToThreeYears, pace: Int? = nil, split: PlanSplit = .automatic) -> TrainingPlan {
        PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: equipment, weekdays: days, sessionMinutes: 60, experience: experience,
            goal: .maintenance, split: split, disciplines: sports, easyPaceSecondsPerKm: pace
        ), userId: user)
    }

    private func family(_ workout: PlannedWorkout) -> String {
        switch workout.sport {
        case .strength, .calisthenics: "strength"
        case .hyrox, .running: "running"
        default: workout.sport.rawValue
        }
    }

    // MARK: Strength stays as it was

    func testWeightTrainingOnlyIsTheClassicPlan() {
        let plan = plan([.strength], days: [1, 3, 5], split: .arnold)
        XCTAssertNil(plan.disciplines)
        XCTAssertEqual(plan.sports, [.strength])
        XCTAssertEqual(plan.days.map(\.workout.title), ["Brust & Rücken", "Schultern & Arme", "Beine"])
        XCTAssertTrue(plan.days.allSatisfy { !$0.workout.isSession && !$0.workout.exercises.isEmpty })
        XCTAssertEqual(plan.name, "Mein Gym-Plan")
    }

    // MARK: Running

    func testRunningWeekHasEasyIntervalsAndTheLongRunLast() {
        let plan = plan([.running], days: [2, 4, 6], pace: 375)
        XCTAssertEqual(plan.disciplines, [.running])
        XCTAssertEqual(plan.name, "Mein Laufplan")
        XCTAssertTrue(plan.days.allSatisfy { $0.workout.isSession && $0.workout.discipline == .running })
        XCTAssertEqual(plan.days.map(\.workout.title), ["Lockerer Lauf", "Intervall-Lauf", "Langer Lauf"])
        // Paces come from the 5-km time: easy 6:15, intervals ≈ 5-km pace.
        let intervals = plan.days[1].workout.blocks!.first { $0.intensity == .hard }!
        XCTAssertEqual(intervals.repeats, 6)
        XCTAssertEqual(intervals.note, "≈ 5:00 min/km")
        XCTAssertEqual(intervals.summary, "6 × 3 min · hart · 2 min Pause")
        XCTAssertEqual(plan.days[0].workout.blocks?.first?.note, "≈ 6:15 min/km")
        XCTAssertEqual(plan.days[0].workout.focus, .sport(.running))
    }

    func testFourRunsPutTheLongRunOnTheLastDay() {
        let plan = plan([.running], days: [1, 3, 5, 7])
        XCTAssertEqual(plan.days.last?.workout.title, "Langer Lauf")
        XCTAssertEqual(Set(plan.days.map(\.workout.title)), ["Lockerer Lauf", "Intervall-Lauf", "Tempolauf", "Langer Lauf"])
    }

    // MARK: Mixing sports

    func testStrengthAndRunningAlternate() {
        let plan = plan([.strength, .running], days: [1, 2, 4, 5])
        XCTAssertEqual(plan.disciplines, [.strength, .running])
        XCTAssertEqual(plan.days.map { family($0.workout) }, ["strength", "running", "strength", "running"])
        let gymDays = plan.days.filter { $0.workout.discipline == .strength }
        XCTAssertEqual(gymDays.count, 2)
        XCTAssertTrue(gymDays.allSatisfy { !$0.workout.exercises.isEmpty && $0.workout.blocks == nil })
        XCTAssertEqual(plan.name, "Mein Trainingsplan")
    }

    func testHyroxMixesSimulationStrengthAndRuns() {
        var equipment = AvailableEquipment.typicalGym
        equipment.formUnion([.skiErg, .sled, .medicineBall])
        let plan = plan([.hyrox], days: [1, 2, 4, 6], equipment: equipment)
        let titles = plan.days.map(\.workout.title)
        XCTAssertTrue(titles.contains("Hyrox-Simulation"))
        XCTAssertEqual(plan.days.filter { $0.workout.discipline == .running }.count, 2)
        let strength = plan.days.filter { $0.workout.discipline == .strength }
        XCTAssertEqual(strength.count, 1)
        XCTAssertTrue(strength[0].workout.title.hasPrefix("Kraft · "))
        // Stations follow the equipment: SkiErg, sled and wall balls are in.
        let stations = plan.days.first { $0.workout.discipline == .hyrox }!.workout.blocks!.map(\.title)
        XCTAssertTrue(stations.contains("SkiErg") && stations.contains("Schlitten schieben"))
        XCTAssertGreaterThanOrEqual(stations.filter { $0 == "Lauf" }.count, 4)
        // No two running-type days in a row (Mon, Tue, Thu, Sat).
        let families = plan.days.map { family($0.workout) }
        XCTAssertNotEqual(families[0], families[1])
    }

    func testHyroxWithoutStationsUsesBodyWeightStations() {
        let plan = plan([.hyrox], days: [3], equipment: [])
        let blocks = plan.days[0].workout.blocks!.map(\.title)
        XCTAssertTrue(blocks.contains("Burpee Broad Jumps"))
        XCTAssertFalse(blocks.contains("SkiErg"))
    }

    func testMoreSportsThanDaysKeepsTheMostImportantOnes() {
        let plan = plan([.running, .mobility, .strength], days: [2, 5])
        XCTAssertEqual(Set(plan.days.map(\.workout.sport)), [.running, .mobility])
    }

    // MARK: Calisthenics

    func testCalisthenicsUsesOnlyBarsRingsAndBands() {
        let plan = plan([.calisthenics], days: [1, 3, 5], equipment: AvailableEquipment.typicalGym.union([.rings]))
        XCTAssertEqual(plan.name, "Mein Calisthenics-Plan")
        for day in plan.days {
            XCTAssertEqual(day.workout.discipline, .calisthenics)
            XCTAssertTrue(day.workout.title.hasPrefix("Calisthenics · "))
            for planned in day.workout.exercises {
                let needs = Set(exercise(planned.exerciseId).needs ?? [])
                XCTAssertTrue(needs.isSubset(of: [.pullUpBar, .dipBars, .rings, .bands]), "\(exercise(planned.exerciseId).name)")
            }
        }
        // Rings count as a pull-up bar: pulling movements are in.
        let ids = plan.days.flatMap(\.workout.exercises).map { exercise($0.exerciseId).movementPattern }
        XCTAssertTrue(ids.contains(.verticalPull))
    }

    // MARK: Equipment

    func testGymDefaultIsATypicalGymNotEveryHyroxStation() {
        XCTAssertTrue(TrainingLocation.gym.defaultEquipment.contains(.barbell))
        XCTAssertTrue(TrainingLocation.gym.defaultEquipment.contains(.treadmill))
        XCTAssertFalse(TrainingLocation.gym.defaultEquipment.contains(.sled))
        XCTAssertFalse(TrainingLocation.gym.defaultEquipment.contains(.pool))
        XCTAssertEqual(Set(AvailableEquipment.strengthEquipment).intersection(AvailableEquipment.cardioEquipment), [])
    }

    func testEnduranceSportFollowsTheEquipment() {
        let swim = plan([.endurance], days: [2], equipment: [.pool]).days[0].workout
        XCTAssertTrue(swim.title.hasPrefix("Schwimmen"))
        let row = plan([.endurance], days: [2], equipment: [.rower]).days[0].workout
        XCTAssertTrue(row.title.hasPrefix("Rudern"))
    }

    // MARK: Coding

    func testOldPlanDaysDecodeAndSessionsRoundTrip() throws {
        let old = #"{"id":"aa000000-0000-4000-8000-0000000000c2","title":"Push","focus":"push","exercises":[]}"#
        let workout = try SyncCoding.makeDecoder().decode(PlannedWorkout.self, from: Data(old.utf8))
        XCTAssertNil(workout.blocks)
        XCTAssertEqual(workout.sport, .strength)

        let run = plan([.running], days: [2, 4]).days[1].workout
        let data = try SyncCoding.makeEncoder().encode(run)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"recovery_minutes\""))
        XCTAssertTrue(json.contains("\"focus\":\"sport:running\""))
        XCTAssertEqual(try SyncCoding.makeDecoder().decode(PlannedWorkout.self, from: data), run)
    }

    func testSportFocusRawValues() {
        XCTAssertEqual(WorkoutFocus.sport(.teamSport).rawValue, "sport:team_sport")
        XCTAssertEqual(WorkoutFocus(rawValue: "sport:hyrox"), .sport(.hyrox))
        XCTAssertNil(WorkoutFocus(rawValue: "sport:darts"))
        XCTAssertEqual(WorkoutFocus.sport(.running).muscleGroups, [])
    }

    func testSportActivityPaceAndDistance() throws {
        let run = SportActivity(userId: user, discipline: .running, title: "Lockerer Lauf", startedAt: .now,
                                durationSeconds: 1_500, distanceMeters: 5_000, effort: 14)
        XCTAssertEqual(run.paceText, "5:00 min/km")
        XCTAssertEqual(run.distanceText, "5 km")
        XCTAssertEqual(run.effort, 10)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: SyncCoding.encodeRow(run)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set(SportActivity.tableColumns))
        XCTAssertTrue(object["notes"] is NSNull)
        XCTAssertEqual(object["discipline"] as? String, "running")
    }

    // MARK: Adapted weeks

    func testAdaptedWeekKeepsRunsAndDropsThemOnRestDays() {
        let plan = plan([.strength, .running], days: [1, 2, 4, 5])
        let runDays = plan.days.filter { $0.workout.isSession }.map(\.weekday)
        XCTAssertEqual(runDays, [2, 5])
        let request = WeekPlanner.Request(
            plan: plan,
            availability: [DayAvailability(weekday: 1, setting: .gym), DayAvailability(weekday: 2, setting: .gym),
                           DayAvailability(weekday: 4, setting: .bodyweight), DayAvailability(weekday: 5, setting: .rest)],
            bodyweightEquipment: [.pullUpBar], experience: .oneToThreeYears)
        let result = WeekPlanner.adapt(request)
        let tuesday = result.days.first { $0.weekday == 2 }
        XCTAssertEqual(tuesday?.workout.discipline, .running)
        XCTAssertNil(result.days.first { $0.weekday == 5 })
        XCTAssertTrue(result.notes.contains { $0.contains("am Freitag fällt diese Woche aus") })
        XCTAssertFalse(result.days.first { $0.weekday == 4 }!.workout.exercises.isEmpty)
    }

    // MARK: Onboarding

    func testSportsAreHeardInTheGoalAnswer() {
        let profile = GuidedOnboarding.parse("Ich mache Hyrox und gehe gern laufen, will Muskeln aufbauen", for: .goal)
        XCTAssertEqual(profile.disciplines, [.hyrox, .running, .strength])
        XCTAssertEqual(GuidedOnboarding.parse("high rocks", for: .goal).disciplines, [.hyrox])
        XCTAssertEqual(GuidedOnboarding.parse("Fußball im Verein und etwas Yoga", for: .experience).disciplines, [.teamSport, .mobility])
        // A 5-km time in the endurance answer is no sport choice.
        XCTAssertEqual(GuidedOnboarding.parse("5 km laufe ich in 25 Minuten", for: .endurance).disciplines, [])
        XCTAssertTrue(GuidedOnboarding.answeredFields("Calisthenics", for: .goal).contains(.sports))
    }

    func testEasyPaceFromTheFiveKilometreTime() {
        XCTAssertEqual(EnduranceBenchmarks(fiveKSeconds: 1_500).easyPaceSecondsPerKm, 375)
        XCTAssertNil(EnduranceBenchmarks().easyPaceSecondsPerKm)
    }
}

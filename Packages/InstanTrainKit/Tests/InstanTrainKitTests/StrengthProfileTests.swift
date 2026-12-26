import XCTest
@testable import InstanTrainKit

final class StrengthProfileTests: XCTestCase {
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    func testBenchmarksBecomeAProfileForEveryExercise() throws {
        let profile = StrengthProfileBuilder.build(
            performances: [],
            benchmarks: [StrengthBenchmark(exerciseId: lib("Bench Press").id, weight: 80, reps: 8)],
            endurance: nil, bodyWeight: 80, sex: .male, experience: .oneToThreeYears
        )
        // Bench 80×8 → e1RM ≈ 99.3 kg (Brzycki), measured from the user's own value.
        let bench = try XCTUnwrap(profile.domains["horizontal_press"])
        XCTAssertEqual(bench.referenceOneRepMax, 99.31, accuracy: 0.01)
        XCTAssertEqual(bench.source, .benchmark)
        XCTAssertEqual(profile.measuredDomainCount, 1)

        // Applied to an exercise never done: dumbbell bench (75 % total, per hand), 10 reps @ 2 RIR.
        XCTAssertEqual(profile.workingWeight(for: lib("Dumbbell Bench Press"), reps: 10), 26)
        // Other movement families: between the experience prior and the bench – closer for related ones.
        let squat = try XCTUnwrap(profile.domains["squat"])
        let incline = try XCTUnwrap(profile.domains["incline_press"])
        XCTAssertEqual(squat.source, .estimated)
        XCTAssertGreaterThan(squat.relativeToStandard, ExperienceLevel.oneToThreeYears.strengthPrior)
        XCTAssertLessThan(squat.relativeToStandard, incline.relativeToStandard)
        XCTAssertLessThan(incline.relativeToStandard, profile.strengthIndex)
        XCTAssertNotNil(profile.workingWeight(for: lib("Leg Press"), reps: 10))
    }

    func testHistoryBeatsBenchmarks() {
        let performance = ExercisePerformance(workoutId: UUID(), exerciseId: lib("Bench Press").id, date: .now,
                                              sets: [LoggedSet(setNumber: 1, weight: 90, reps: 6)])
        let profile = StrengthProfileBuilder.build(
            performances: [performance],
            benchmarks: [StrengthBenchmark(exerciseId: lib("Bench Press").id, weight: 60, reps: 8)],
            endurance: nil, bodyWeight: 80, sex: .male, experience: .new
        )
        XCTAssertEqual(profile.domains["horizontal_press"]?.source, .history)
        XCTAssertEqual(profile.domains["horizontal_press"]?.referenceOneRepMax ?? 0, 104.52, accuracy: 0.01)
    }

    func testOneRepMaxHybridIsContinuousAndCapsLongSets() {
        // Brzycki ≤ 10 reps, Epley above – both give 1.333 × weight at 10 reps.
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 1), 100)
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 5), 112.5, accuracy: 0.01)
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 10), 133.33, accuracy: 0.01)
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 100, reps: 11), 136.67, accuracy: 0.01)
        // 30 reps count as 15: no absurd 1RM from a pump set.
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 40, reps: 30), WorkoutMath.estimatedOneRepMax(weight: 40, reps: 15))
        XCTAssertEqual(WorkoutMath.estimatedOneRepMax(weight: 0, reps: 10), 0)
        // The inverse round-trips.
        for reps in [1, 3, 6, 10, 12, 15] {
            let oneRM = WorkoutMath.estimatedOneRepMax(weight: 80, reps: reps)
            XCTAssertEqual(WorkoutMath.weight(forOneRepMax: oneRM, reps: reps), 80, accuracy: 0.001, "\(reps) reps")
        }
    }

    func testASingleOutlierSessionDoesNotInflateTheProfile() {
        let bench = lib("Bench Press")
        let normal = (1...3).map { day in
            ExercisePerformance(workoutId: UUID(), exerciseId: bench.id, date: Date.now.addingTimeInterval(Double(-day) * 86_400),
                                sets: [LoggedSet(setNumber: 1, weight: 80, reps: 8)])
        }
        // Typo: 180 instead of 80.
        let typo = ExercisePerformance(workoutId: UUID(), exerciseId: bench.id, date: .now,
                                       sets: [LoggedSet(setNumber: 1, weight: 180, reps: 8)])
        let profile = StrengthProfileBuilder.build(performances: normal + [typo], benchmarks: [], endurance: nil,
                                                   bodyWeight: 80, sex: .male, experience: .oneToThreeYears)
        XCTAssertEqual(profile.domains["horizontal_press"]?.referenceOneRepMax ?? 0, 99.31, accuracy: 0.01)
        XCTAssertEqual(StrengthProfileBuilder.robustBest([100, 104]), 104, "two samples: no outlier logic")
        XCTAssertEqual(StrengthProfileBuilder.robustBest([100, 102, 104]), 104)
        XCTAssertEqual(StrengthProfileBuilder.robustBest([]), 0)
    }

    func testRetiredExercisesResolveButAreNotOffered() throws {
        let retired = try XCTUnwrap(ExerciseLibrary.exercise(named: "Cable Chest Press"))
        XCTAssertFalse(retired.isSelectable)
        let catalog = ExerciseCatalog()
        XCTAssertNotNil(catalog.exercise(id: retired.id), "old history stays readable")
        XCTAssertFalse(catalog.search("Brustpresse").contains(retired))
        XCTAssertFalse(RecommendationEngine.rankExercises(for: .push, library: catalog.all, usage: [:]).contains(retired))
        XCTAssertFalse(RecommendationEngine.alternatives(for: Fixtures.bench, library: catalog.all, usage: [:], limit: 50).contains(retired))
    }

    func testMuscleMappingAvoidsOvercounting() {
        // Squats barely grow the hamstrings; RDLs don't count as back volume.
        XCTAssertFalse(lib("Squat").secondaryMuscles.contains(.hamstrings))
        XCTAssertFalse(lib("Romanian Deadlift").secondaryMuscles.contains(.back))
        XCTAssertEqual(lib("Deadlift").muscleGroup, .glutes)
        for exercise in ExerciseLibrary.exercises {
            XCTAssertFalse(exercise.secondaryMuscles.contains(exercise.muscleGroup), exercise.name)
            XCTAssertLessThanOrEqual(exercise.secondaryMuscles.count, 2, exercise.name)
            if exercise.equipment == .machine { XCTAssertTrue((exercise.needs ?? []).contains(.machines), exercise.name) }
        }
    }

    func testWithoutDataTheExperienceLevelIsUsed() {
        let beginner = StrengthProfileBuilder.build(performances: [], benchmarks: [], endurance: nil,
                                                    bodyWeight: 70, sex: .female, experience: .new)
        let advanced = StrengthProfileBuilder.build(performances: [], benchmarks: [], endurance: nil,
                                                    bodyWeight: 70, sex: .female, experience: .moreThanThreeYears)
        XCTAssertEqual(beginner.level, .starter)
        XCTAssertEqual(advanced.level, .strong)
        let press = lib("Machine Chest Press")
        XCTAssertLessThan(beginner.workingWeight(for: press, reps: 10)!, advanced.workingWeight(for: press, reps: 10)!)
        XCTAssertTrue(beginner.domains.values.allSatisfy { $0.source == .estimated })
    }

    func testMedianIndexIsRobustAgainstOneOutlier() {
        let profile = StrengthProfileBuilder.build(
            performances: [],
            benchmarks: [
                StrengthBenchmark(exerciseId: lib("Bench Press").id, weight: 84, reps: 1),     // ratio 1.0
                StrengthBenchmark(exerciseId: lib("Squat").id, weight: 112, reps: 1),          // ratio 1.0
                StrengthBenchmark(exerciseId: lib("Barbell Curl").id, weight: 100, reps: 1),   // absurd outlier
            ],
            endurance: nil, bodyWeight: 80, sex: .male, experience: nil
        )
        XCTAssertEqual(profile.strengthIndex, 1.0, accuracy: 0.001)
        XCTAssertEqual(profile.level, .intermediate)
    }

    func testEnduranceIsAppliedToBodyweightExercises() {
        let profile = StrengthProfileBuilder.build(
            performances: [], benchmarks: [],
            endurance: EnduranceBenchmarks(fiveKSeconds: 25 * 60, maxPushUps: 30, maxPullUps: 8, plankSeconds: 90),
            bodyWeight: 80, sex: .male, experience: .oneToThreeYears, age: 30
        )
        XCTAssertEqual(profile.targetReps(for: lib("Push-Up")), 18)
        XCTAssertEqual(profile.targetReps(for: lib("Pull-Up")), 4)
        XCTAssertEqual(profile.targetReps(for: lib("Plank")), 50)
        XCTAssertEqual(profile.endurance.vo2max ?? 0, 38.3, accuracy: 0.3)
        XCTAssertEqual(profile.endurance.cardioLevel, .fair)
        XCTAssertEqual(profile.endurance.easyPaceSecondsPerKm, 366) // ≈ 6:06 min/km
    }

    func testProfileIsUsedForStartingSuggestionsOnlyAsLastResort() {
        let profile = StrengthProfileBuilder.build(
            performances: [], benchmarks: [StrengthBenchmark(exerciseId: lib("Bench Press").id, weight: 80, reps: 8)],
            endurance: nil, bodyWeight: 80, sex: .male, experience: .oneToThreeYears
        )
        let target = lib("Incline Dumbbell Press")
        let fromProfile = ConversionEngine.suggestStart(for: target, switchingFrom: nil, sourceSet: nil,
                                                        targetLastPerformance: nil, rules: [], profile: profile)
        XCTAssertTrue(fromProfile.isEstimate)
        guard case .strengthProfile = fromProfile.basis else { return XCTFail("expected profile basis") }
        XCTAssertNotNil(fromProfile.weight)

        let own = ExercisePerformance(workoutId: UUID(), exerciseId: target.id, date: .now,
                                      sets: [LoggedSet(setNumber: 1, weight: 20, reps: 10)])
        let fromHistory = ConversionEngine.suggestStart(for: target, switchingFrom: nil, sourceSet: nil,
                                                        targetLastPerformance: own, rules: [], profile: profile)
        guard case .ownHistory = fromHistory.basis else { return XCTFail("own history must win") }
    }

    func testVo2maxRejectsImplausibleTimes() {
        XCTAssertNil(StrengthProfileBuilder.vo2max(fiveKSeconds: 300))
        XCTAssertNil(StrengthProfileBuilder.vo2max(fiveKSeconds: 10_000))
        XCTAssertGreaterThan(StrengthProfileBuilder.vo2max(fiveKSeconds: 20 * 60)!, StrengthProfileBuilder.vo2max(fiveKSeconds: 30 * 60)!)
    }
}

final class PlanGeneratorTests: XCTestCase {
    private func lib(_ name: String) -> ExerciseDefinition { ExerciseLibrary.exercise(named: name)! }

    func testGymPlanUsesSplitByDaysAndSessionLength() {
        let plan = PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5],
            sessionMinutes: 60, experience: .oneToThreeYears, goal: .bulk
        ), userId: UUID())
        XCTAssertEqual(plan.days.map(\.weekday), [1, 3, 5])
        // 3 days: full body at every level – each muscle 3× per week.
        XCTAssertEqual(plan.days.map(\.workout.title), ["Ganzkörper A", "Ganzkörper B", "Ganzkörper C"])
        XCTAssertTrue(plan.days.allSatisfy { $0.workout.exercises.count == 6 })
        XCTAssertTrue(plan.days.allSatisfy { Set($0.workout.exercises.map(\.exerciseId)).count == $0.workout.exercises.count })
        XCTAssertEqual(plan.days[0].workout.exercises.first?.exerciseId, lib("Squat").id, "heavy compound first")
    }

    func testSplitsByNumberOfDays() {
        func titles(_ days: [Int], _ experience: ExperienceLevel = .oneToThreeYears) -> [String] {
            PlanGenerator.generate(PlanRequest(location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: days,
                                               sessionMinutes: 60, experience: experience, goal: .bulk), userId: UUID())
                .days.map(\.workout.title)
        }
        XCTAssertEqual(titles([1, 4]), ["Ganzkörper A", "Ganzkörper B"])
        XCTAssertEqual(titles([1, 2, 4, 5]), ["Oberkörper A", "Unterkörper A", "Oberkörper B", "Unterkörper B"])
        XCTAssertEqual(titles([1, 2, 3, 5, 6]), ["Oberkörper A", "Unterkörper A", "Push – Drücken", "Pull – Ziehen", "Beine"])
        XCTAssertEqual(titles([1, 2, 3, 4, 5, 6], .moreThanThreeYears),
                       ["Push – Drücken", "Pull – Ziehen", "Beine", "Push – Drücken", "Pull – Ziehen", "Beine"])
    }

    /// Every generated week stays inside the evidence-based volume window: no muscle above the
    /// cap (junk volume), major muscles close to the floor once there are 3+ days.
    func testWeeklyVolumeStaysInsideTheTargetForEveryLevel() {
        for experience in ExperienceLevel.allCases {
            let target = MuscleVolume.weeklyTarget(for: experience)
            for dayCount in 2...6 {
                let weekdays = PlanGenerator.suggestedWeekdays(count: dayCount)
                let plan = PlanGenerator.generate(PlanRequest(location: .gym, equipment: TrainingLocation.gym.defaultEquipment,
                                                              weekdays: weekdays, sessionMinutes: 60, experience: experience,
                                                              goal: .bulk), userId: UUID())
                let items = plan.days.flatMap(\.workout.exercises).compactMap { planned in
                    ExerciseLibrary.exercise(id: planned.exerciseId).map { (exercise: $0, sets: planned.sets) }
                }
                let volume = MuscleVolume.total(items)
                let label = "\(experience.rawValue), \(dayCount) days: \(volume.mapValues { $0 })"
                for (muscle, value) in volume {
                    XCTAssertLessThanOrEqual(value, target.upperBound + 1, "\(muscle) – \(label)")
                }
                if dayCount >= 3 {
                    for muscle in MuscleVolume.majorMuscles {
                        XCTAssertGreaterThanOrEqual(volume[muscle] ?? 0, target.lowerBound - 2, "\(muscle) – \(label)")
                    }
                }
                for day in plan.days {
                    XCTAssertTrue(day.workout.exercises.allSatisfy { (2...4).contains($0.sets) }, label)
                    // Compounds before isolation, core last.
                    let ranks = day.workout.exercises.compactMap { ExerciseLibrary.exercise(id: $0.exerciseId) }
                        .map { $0.muscleGroup == .core ? 2 : ($0.isCompound ? 0 : 1) }
                    XCTAssertEqual(ranks, ranks.sorted(), "\(day.workout.title) – \(label)")
                }
            }
        }
    }

    func testMuscleVolumeCountsSecondaryMusclesAsHalf() {
        let volume = MuscleVolume.total([(exercise: lib("Bench Press"), sets: 3), (exercise: lib("Triceps Pushdown"), sets: 2)])
        XCTAssertEqual(volume[.chest], 3)
        XCTAssertEqual(volume[.triceps], 3.5)
        XCTAssertEqual(volume[.shoulders], 1.5)
    }

    func testBeginnerGetsFullBodyAndFewerSets() {
        let plan = PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [2, 4, 6],
            sessionMinutes: 45, experience: .new, goal: .maintenance
        ), userId: UUID())
        XCTAssertTrue(plan.days.allSatisfy { $0.workout.title.hasPrefix("Ganzkörper") })
        XCTAssertTrue(plan.days.allSatisfy { $0.workout.exercises.count == 5 })
        XCTAssertTrue(plan.days.flatMap(\.workout.exercises).allSatisfy { $0.sets <= 3 })
    }

    func testHomePlanOnlyUsesAvailableEquipment() {
        let equipment: Set<AvailableEquipment> = [.dumbbells, .pullUpBar]
        let plan = PlanGenerator.generate(PlanRequest(
            location: .home, equipment: equipment, weekdays: [1, 2, 4, 5],
            sessionMinutes: 45, experience: .underOneYear, goal: .cut
        ), userId: UUID())
        let exercises = plan.days.flatMap(\.workout.exercises).compactMap { ExerciseLibrary.exercise(id: $0.exerciseId) }
        XCTAssertFalse(exercises.isEmpty)
        XCTAssertTrue(exercises.allSatisfy { $0.isAvailable(with: equipment) }, exercises.map(\.name).joined(separator: ", "))
        XCTAssertEqual(plan.days.map(\.workout.title), ["Oberkörper A", "Unterkörper A", "Oberkörper B", "Unterkörper B"])
    }

    func testInjuriesPreferencesAndSubGoals() {
        let plan = PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 4],
            sessionMinutes: 60, experience: .oneToThreeYears, goal: .bulk,
            subGoals: [.coreStrength], injuries: [.lowerBack, .shoulder],
            preferredExerciseIds: [lib("Hack Squat").id]
        ), userId: UUID())
        let names = plan.days.flatMap(\.workout.exercises).compactMap { ExerciseLibrary.exercise(id: $0.exerciseId)?.name }
        XCTAssertFalse(names.contains("Deadlift"))
        XCTAssertFalse(names.contains("Overhead Press"))
        XCTAssertTrue(names.contains("Hack Squat"), "preferred exercise is used")
        XCTAssertTrue(plan.days.allSatisfy { day in
            day.workout.exercises.contains { ExerciseLibrary.exercise(id: $0.exerciseId)?.muscleGroup == .core }
        }, "core strength sub-goal adds core work to every day")
    }

    func testStrengthGoalUsesLowRepsForMainLifts() {
        let plan = PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5],
            sessionMinutes: 60, experience: .moreThanThreeYears, goal: .maintenance, subGoals: [.strength]
        ), userId: UUID())
        let main = plan.days[0].workout.exercises[0]
        XCTAssertEqual(main.repMin...main.repMax, 4...6)
        XCTAssertEqual(main.sets, 4)
    }

    func testWeekdayHelpersAndDuration() {
        XCTAssertEqual(PlanGenerator.suggestedWeekdays(count: 3), [1, 3, 5])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30))!
        XCTAssertEqual(TrainingPlan.weekday(of: monday, calendar: calendar), 1)
        XCTAssertEqual(TrainingPlan.weekday(of: monday.addingTimeInterval(6 * 86_400), calendar: calendar), 7)
        let workout = PlannedWorkout(title: "x", focus: .push, exercises: [PlannedExercise(exerciseId: lib("Bench Press").id, sets: 3, repMin: 8, repMax: 10)])
        XCTAssertEqual(workout.estimatedMinutes(exercise: ExerciseLibrary.exercise(id:)), 10)
    }
}

final class BioAgeTests: XCTestCase {
    func testHealthyHabitsLowerTheEstimate() {
        let result = BioAgeEstimator.estimate(
            age: 35, sex: .male,
            answers: BioAgeAnswers(smoking: .never, sleepHours: 8, activeDaysPerWeek: 5, stress: .low, alcoholDrinksPerWeek: 1),
            vo2max: 50, maxPushUps: 40, bodyMassIndex: 23
        )
        XCTAssertLessThan(result.estimatedAge, 35)
        XCTAssertTrue(result.factors.allSatisfy { $0.years < 0 })
    }

    func testRiskFactorsRaiseTheEstimateAndAreClamped() {
        let result = BioAgeEstimator.estimate(
            age: 40, sex: .female,
            answers: BioAgeAnswers(smoking: .current, sleepHours: 5, activeDaysPerWeek: 0, stress: .high, alcoholDrinksPerWeek: 20),
            vo2max: 20, maxPushUps: 0, bodyMassIndex: 38
        )
        XCTAssertEqual(result.estimatedAge, 52, "clamped to +12 years")
        XCTAssertEqual(result.factors.first?.label, "Rauchen")
    }

    func testBMI() {
        XCTAssertEqual(BioAgeEstimator.bodyMassIndex(weightKg: 80, heightCm: 180) ?? 0, 24.69, accuracy: 0.01)
        XCTAssertNil(BioAgeEstimator.bodyMassIndex(weightKg: 80, heightCm: nil))
    }
}

final class ArticleAndExplainTests: XCTestCase {
    func testArticlesLoadAndSearch() {
        XCTAssertGreaterThanOrEqual(ArticleLibrary.bundled.count, 8)
        XCTAssertEqual(Set(ArticleLibrary.bundled.map(\.id)).count, ArticleLibrary.bundled.count)
        XCTAssertEqual(ArticleLibrary.search("Wie wachsen Muskeln").first?.slug, "wie-muskeln-wachsen")
        XCTAssertFalse(ArticleLibrary.articles(for: .chest).isEmpty)
        XCTAssertTrue(ArticleLibrary.search("xyz").isEmpty)
    }

    func testEveryArticleHasACategoryTakeawayAndValidVisuals() {
        let articles = ArticleLibrary.bundled
        XCTAssertGreaterThanOrEqual(articles.count, 12)
        XCTAssertEqual(Set(articles.map(\.category)), Set(ArticleCategory.allCases), "every category has an article")
        for article in articles {
            XCTAssertNotNil(article.takeaway, article.slug)
            XCTAssertNotEqual(article.blocks.first.map { if case .takeaway = $0 { true } else { false } }, false, article.slug)
            // Every `:::` line must parse into a known visual (no silently dropped diagrams).
            let directives = article.body.components(separatedBy: "\n").filter { $0.hasPrefix(":::") }.count
            let visuals = article.blocks.filter { if case .visual = $0 { true } else { false } }.count
            XCTAssertEqual(directives, visuals, article.slug)
            XCTAssertLessThanOrEqual(article.readingMinutes, 3, article.slug)
        }
        let used = Set(articles.flatMap(\.blocks).compactMap { block -> ArticleVisual? in
            if case .visual(let visual) = block { return visual } else { return nil }
        })
        XCTAssertEqual(used, Set(ArticleVisual.allCases), "every diagram is used somewhere")
    }

    func testArticleBlockParser() {
        let blocks = ArticleBlock.parse("> Merke\n\n### Titel\nText **fett**\n- Punkt\n2. Zweitens\n::: visual rir\n::: visual unbekannt\n3.5 kg sind kein Listenpunkt")
        XCTAssertEqual(blocks, [.takeaway("Merke"), .heading("Titel"), .paragraph("Text **fett**"), .bullet("Punkt"),
                                .numbered(2, "Zweitens"), .visual(.rir), .paragraph("3.5 kg sind kein Listenpunkt")])
        let article = Article(id: UUID(), slug: "x", title: "x", summary: "", body: "", tags: ["Schlaf"], muscleGroups: [], readingMinutes: 1)
        XCTAssertEqual(article.category, .regeneration)
    }

    func testExplainValidation() throws {
        let data = Data(#"{"success":true,"result":{"answer":"Muskeln wachsen durch Spannung.","related":["Wie Muskeln wachsen","Erfunden","Wie Muskeln wachsen"]}}"#.utf8)
        let answer = try GeminiResponseValidator.validateExplain(data, allowedTitles: ["Wie Muskeln wachsen"])
        XCTAssertEqual(answer.related, ["Wie Muskeln wachsen"])
        XCTAssertThrowsError(try GeminiResponseValidator.validateExplain(Data(#"{"answer":"  "}"#.utf8), allowedTitles: []))
        XCTAssertThrowsError(try GeminiResponseValidator.validateExplain(Data(#"{"related":[]}"#.utf8), allowedTitles: []))
        let long = String(repeating: "a", count: 1_600)
        XCTAssertThrowsError(try GeminiResponseValidator.validateExplain(Data("{\"answer\":\"\(long)\"}".utf8), allowedTitles: []))
    }

    func testEveryExerciseHasGermanNameAndNeeds() {
        for exercise in ExerciseLibrary.exercises {
            XCTAssertNotNil(exercise.displayName, exercise.name)
            XCTAssertNotNil(exercise.needs, exercise.name)
        }
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Bench Press")?.title, "Bankdrücken")
        XCTAssertFalse(ExerciseLibrary.exercise(named: "Bench Press")!.isAvailable(with: [.dumbbells]))
        XCTAssertTrue(ExerciseLibrary.exercise(named: "Push-Up")!.isAvailable(with: []))
    }
}

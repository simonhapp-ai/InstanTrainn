import Foundation
import InstanTrainKit

/// Read-side helpers for history screens. Everything is derived automatically –
/// the user never organises data themselves.
@MainActor
enum WorkoutInsights {
    static func summary(
        for session: WorkoutSession,
        repository: WorkoutRepository,
        catalog: ExerciseCatalog,
        history: [ExercisePerformance],
        unit: WeightUnit
    ) -> WorkoutSummary {
        let performed: [(exercise: ExerciseDefinition, performance: ExercisePerformance)] =
            repository.performances(for: session).compactMap { item in
                guard let exercise = catalog.exercise(id: item.entry.resolvedExerciseId) else { return nil }
                return (exercise, ExercisePerformance(workoutId: session.id, workoutExerciseId: item.entry.id,
                                                      exerciseId: exercise.id, date: session.startedAt,
                                                      sets: item.sets.map(\.asLoggedSet)))
            }
        return WorkoutSummaryBuilder.build(session: session, performed: performed, history: history, unit: unit,
                                           now: session.endedAt ?? .now)
    }

    /// The most recent improvement across the last few workouts, for the home screen.
    static func latestImprovement(
        repository: WorkoutRepository,
        catalog: ExerciseCatalog,
        history: [ExercisePerformance],
        unit: WeightUnit
    ) -> ExerciseProgressLine? {
        for session in repository.completedWorkouts().prefix(5) {
            let summary = summary(for: session, repository: repository, catalog: catalog, history: history, unit: unit)
            if let improvement = summary.improvements.first { return improvement }
        }
        return nil
    }

    /// Exercises the user has trained, most frequent first.
    static func trainedExercises(history: [ExercisePerformance], catalog: ExerciseCatalog) -> [ExerciseDefinition] {
        HistoryEngine.usageStats(history)
            .sorted { $0.value.sessionCount != $1.value.sessionCount ? $0.value.sessionCount > $1.value.sessionCount : $0.value.lastUsed > $1.value.lastUsed }
            .compactMap { catalog.exercise(id: $0.key) }
    }
}

/// Last-7-days / this-week numbers for Home, Plan and Fortschritt.
@MainActor
struct WeekStats {
    struct Day: Identifiable, Hashable {
        var id: Date { date }
        var date: Date
        var volume: Double
        var sets: Int
    }

    /// Weekdays (1 = Mo … 7 = So) of the current calendar week with a finished workout.
    var completedWeekdays: Set<Int>
    var sessionsThisWeek: Int
    /// Rolling last 7 days, oldest first.
    var days: [Day]
    /// Effective sets per muscle in the last 7 days (primary 1, secondary ½ – see `MuscleVolume`).
    var setsByMuscle: [MuscleGroup: Double]
    var volumeLast7: Double
    var volumePrevious7: Double
    var sessionsLast7: Int = 0
    var sessionsPrevious7: Int = 0
    var lastTrained: [MuscleGroup: Date]
    /// Start dates of all finished workouts (for the weekly streak).
    var workoutDates: [Date] = []

    func sets(for muscle: MuscleGroup) -> Int { Int((setsByMuscle[muscle] ?? 0).rounded()) }

    var volumeTrend: Double? {
        guard volumePrevious7 > 0 else { return nil }
        return (volumeLast7 - volumePrevious7) / volumePrevious7
    }

    static func compute(repository: WorkoutRepository, catalog: ExerciseCatalog, now: Date = .now,
                        calendar: Calendar = .current) -> WeekStats {
        let today = calendar.startOfDay(for: now)
        let start7 = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let start14 = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let weekStart = calendar.date(byAdding: .day, value: -(TrainingPlan.weekday(of: now, calendar: calendar) - 1), to: today) ?? today

        var completed = Set<Int>()
        var sessions = 0
        var volumeByDay: [Date: Double] = [:]
        var setsByDay: [Date: Int] = [:]
        var setsByMuscle: [MuscleGroup: Double] = [:]
        var lastTrained: [MuscleGroup: Date] = [:]
        var last7 = 0.0, previous7 = 0.0
        var sessionsLast7 = 0, sessionsPrevious7 = 0
        var workoutDates: [Date] = []

        for session in repository.completedWorkouts() {
            let day = calendar.startOfDay(for: session.startedAt)
            let items = repository.performances(for: session).filter { !$0.sets.isEmpty }
            guard !items.isEmpty else { continue }
            workoutDates.append(session.startedAt)
            if day >= start7 { sessionsLast7 += 1 } else if day >= start14 { sessionsPrevious7 += 1 }
            if day >= weekStart {
                completed.insert(TrainingPlan.weekday(of: session.startedAt, calendar: calendar))
                sessions += 1
            }
            for item in items {
                guard let exercise = catalog.exercise(id: item.entry.resolvedExerciseId) else { continue }
                let volume = WorkoutMath.calculateVolume(item.sets.map(\.asLoggedSet), loadType: exercise.loadType)
                // Secondary muscles worked too (recovery shows for every muscle the set hit).
                for muscle in [exercise.muscleGroup] + exercise.secondaryMuscles {
                    lastTrained[muscle] = max(lastTrained[muscle] ?? .distantPast, session.startedAt)
                }
                if day >= start7 {
                    volumeByDay[day, default: 0] += volume
                    setsByDay[day, default: 0] += item.sets.count
                    for (muscle, value) in MuscleVolume.sets(for: exercise, count: item.sets.count) {
                        setsByMuscle[muscle, default: 0] += value
                    }
                    last7 += volume
                } else if day >= start14 {
                    previous7 += volume
                }
            }
        }
        let days = (0..<7).compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start7) else { return nil }
            return Day(date: date, volume: volumeByDay[date] ?? 0, sets: setsByDay[date] ?? 0)
        }
        return WeekStats(completedWeekdays: completed, sessionsThisWeek: sessions, days: days, setsByMuscle: setsByMuscle,
                         volumeLast7: last7, volumePrevious7: previous7, sessionsLast7: sessionsLast7,
                         sessionsPrevious7: sessionsPrevious7, lastTrained: lastTrained, workoutDates: workoutDates)
    }

    /// Up / steady / down arrow for the Home toolbar (deterministic, see `WeekTrendEngine`).
    func trend(history: [ExercisePerformance], plannedPerWeek: Int?, now: Date = .now) -> WeekTrendResult {
        WeekTrendEngine.evaluate(performances: history, volumeLast7: volumeLast7, volumePrevious7: volumePrevious7,
                                 sessionsLast7: sessionsLast7, sessionsPrevious7: sessionsPrevious7,
                                 plannedPerWeek: plannedPerWeek, now: now)
    }

    func trainingStreak(weeklyGoal: Int, now: Date = .now) -> Streak {
        StreakCalculator.weeklyStreak(sessionDates: workoutDates, weeklyGoal: weeklyGoal, now: now)
    }
}

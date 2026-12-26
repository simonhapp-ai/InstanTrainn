import Foundation

// Deterministic building blocks for tasteful, non-blocking gamification: streaks, the weekly
// trend arrow, personal records, milestones and a tangible volume comparison. No UI here.

// MARK: - Streaks

public struct Streak: Hashable, Sendable {
    /// Consecutive days (or weeks) up to today / this week.
    public var count: Int
    /// Whether today (this week) already counts. If not, the streak is still alive but open.
    public var isCurrentDone: Bool

    public init(count: Int, isCurrentDone: Bool) {
        self.count = count
        self.isCurrentDone = isCurrentDone
    }

    public static let none = Streak(count: 0, isCurrentDone: false)
}

public enum StreakCalculator {
    /// Days in a row with at least one entry. An open today doesn't break the streak:
    /// it counts up to yesterday until the day is over.
    public static func dailyStreak(days: [Date], today: Date = .now, calendar: Calendar = .current) -> Streak {
        let logged = Set(days.map { calendar.startOfDay(for: $0) })
        let start = calendar.startOfDay(for: today)
        let doneToday = logged.contains(start)
        var cursor = doneToday ? start : (calendar.date(byAdding: .day, value: -1, to: start) ?? start)
        var count = 0
        while logged.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return Streak(count: count, isCurrentDone: doneToday)
    }

    /// Weeks in a row (Monday–Sunday) that reached the weekly goal (planned sessions, at least 1).
    /// The current week only counts once its goal is reached; until then it doesn't break the streak.
    public static func weeklyStreak(sessionDates: [Date], weeklyGoal: Int, now: Date = .now,
                                    calendar: Calendar = .current) -> Streak {
        let goal = max(1, weeklyGoal)
        var perWeek: [Date: Int] = [:]
        for date in sessionDates { perWeek[weekStart(of: date, calendar: calendar), default: 0] += 1 }
        let current = weekStart(of: now, calendar: calendar)
        let currentDone = (perWeek[current] ?? 0) >= goal
        var cursor = currentDone ? current : (calendar.date(byAdding: .day, value: -7, to: current) ?? current)
        var count = 0
        while (perWeek[cursor] ?? 0) >= goal {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -7, to: cursor) else { break }
            cursor = previous
        }
        return Streak(count: count, isCurrentDone: currentDone)
    }

    /// Monday 00:00 of the week containing `date`.
    public static func weekStart(of date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = TrainingPlan.weekday(of: date, calendar: calendar) // 1 = Monday
        return calendar.date(byAdding: .day, value: -(weekday - 1), to: day) ?? day
    }
}

// MARK: - Weekly trend

public enum WeekTrend: String, Hashable, Sendable {
    /// Measurable progress: new bests, more volume or the plan fulfilled.
    case up
    /// Holding the level, or too little data to say.
    case steady
    /// Less training than the week before, or weaker on several exercises.
    case down

    public var symbol: String {
        switch self {
        case .up: "arrow.up.right"
        case .steady: "arrow.right"
        case .down: "arrow.down.right"
        }
    }
}

public struct WeekTrendResult: Hashable, Sendable {
    public var trend: WeekTrend
    /// Short German explanation for the badge (VoiceOver and detail line).
    public var reason: String
    public var progressedExercises: Int
    public var regressedExercises: Int
    /// Volume change of the last 7 days vs. the 7 days before (nil without previous volume).
    public var volumeChange: Double?
}

/// Rolling last 7 days vs. the 7 days before – fair on any weekday (no half-week comparisons).
public enum WeekTrendEngine {
    /// e1RM change of an exercise that counts as progress / regression (day-to-day noise is ±3 %).
    public static let progressThreshold = 0.01
    public static let regressionThreshold = 0.05

    public static func evaluate(
        performances: [ExercisePerformance],
        volumeLast7: Double,
        volumePrevious7: Double,
        sessionsLast7: Int,
        sessionsPrevious7: Int,
        plannedPerWeek: Int?,
        now: Date = .now
    ) -> WeekTrendResult {
        let (progressed, regressed) = strengthChanges(performances: performances, now: now)
        let change = volumePrevious7 > 0 ? (volumeLast7 - volumePrevious7) / volumePrevious7 : nil

        func result(_ trend: WeekTrend, _ reason: String) -> WeekTrendResult {
            WeekTrendResult(trend: trend, reason: reason, progressedExercises: progressed,
                            regressedExercises: regressed, volumeChange: change)
        }

        if sessionsLast7 == 0 && sessionsPrevious7 == 0 {
            return result(.steady, "Noch zu wenig Trainingsdaten für einen Trend")
        }
        if sessionsLast7 == 0 {
            return result(.down, "In den letzten 7 Tagen noch kein Training")
        }
        if let change, change <= -0.15, sessionsLast7 < sessionsPrevious7 {
            return result(.down, "Weniger trainiert als in der Vorwoche")
        }
        if regressed >= 2, regressed > progressed {
            return result(.down, "Bei \(regressed) Übungen schwächer als zuletzt")
        }
        if progressed >= 1, progressed >= regressed {
            return result(.up, progressed == 1 ? "Stärker bei 1 Übung" : "Stärker bei \(progressed) Übungen")
        }
        if change == nil {
            return result(.up, "Wieder im Training")
        }
        if let change, change >= 0.05 {
            return result(.up, "Mehr Volumen als in der Vorwoche")
        }
        if let planned = plannedPerWeek, planned > 0, sessionsLast7 >= planned {
            return result(.up, "Wochenplan erfüllt")
        }
        return result(.steady, "Auf dem Niveau der Vorwoche")
    }

    /// Exercises trained in the last 7 days whose best e1RM beat / fell below the session before.
    static func strengthChanges(performances: [ExercisePerformance], now: Date) -> (progressed: Int, regressed: Int) {
        let windowStart = now.addingTimeInterval(-7 * 86_400)
        let lookback = now.addingTimeInterval(-63 * 86_400)
        var progressed = 0, regressed = 0
        for (_, items) in Dictionary(grouping: performances, by: \.exerciseId) {
            let recent = items.filter { $0.date >= windowStart && $0.date <= now }
            guard let current = recent.map(bestOneRepMax).max(), current > 0,
                  let before = items.filter({ $0.date < windowStart && $0.date >= lookback }).max(by: { $0.date < $1.date }),
                  case let previous = bestOneRepMax(before), previous > 0 else { continue }
            if current >= previous * (1 + progressThreshold) { progressed += 1 }
            else if current <= previous * (1 - regressionThreshold) { regressed += 1 }
        }
        return (progressed, regressed)
    }

    static func bestOneRepMax(_ performance: ExercisePerformance) -> Double {
        performance.sets.map(\.estimatedOneRepMax).max() ?? 0
    }
}

// MARK: - Personal records

public struct PersonalRecord: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        /// Heaviest weight ever on this exercise.
        case weight
        /// Best estimated one-rep max (more reps at a known weight).
        case estimatedOneRepMax
    }

    public var exerciseId: UUID
    public var kind: Kind
    /// New best (kg, logged unit) – the weight or the e1RM.
    public var value: Double
    public var previous: Double

    public var title: String {
        switch kind {
        case .weight: "Neues Bestgewicht"
        case .estimatedOneRepMax: "Neue Bestleistung"
        }
    }
}

public enum PersonalRecordDetector {
    /// Minimum e1RM gain that counts (filters rounding noise).
    public static let minimumOneRepMaxGain = 0.005

    /// Compares a just-completed set with everything before it (history and today's earlier sets).
    /// The very first time an exercise is done is no record – there is nothing to beat yet.
    public static func record(for set: LoggedSet, exercise: ExerciseDefinition, previous: [LoggedSet]) -> PersonalRecord? {
        guard exercise.unitType == .weightReps, set.weight > 0, set.reps > 0 else { return nil }
        let earlier = previous.filter { $0.weight > 0 && $0.reps > 0 }
        guard !earlier.isEmpty else { return nil }
        switch exercise.loadType {
        case .assistance:
            return nil
        case .bodyweight:
            let best = earlier.map(\.weight).max() ?? 0
            return set.weight > best
                ? PersonalRecord(exerciseId: exercise.id, kind: .weight, value: set.weight, previous: best) : nil
        case .total, .perHand:
            let bestWeight = earlier.map(\.weight).max() ?? 0
            if set.weight > bestWeight {
                return PersonalRecord(exerciseId: exercise.id, kind: .weight, value: set.weight, previous: bestWeight)
            }
            let bestOneRM = earlier.map(\.estimatedOneRepMax).max() ?? 0
            if set.estimatedOneRepMax > bestOneRM * (1 + minimumOneRepMaxGain) {
                return PersonalRecord(exerciseId: exercise.id, kind: .estimatedOneRepMax,
                                      value: set.estimatedOneRepMax, previous: bestOneRM)
            }
            return nil
        }
    }
}

// MARK: - Milestones and comparisons

public enum Milestones {
    public static let workoutCounts = [1, 5, 10, 25, 50, 75, 100, 150, 200, 250, 300, 400, 500, 750, 1000]

    /// The workout-count milestone reached by going from `previous` to `current` workouts.
    public static func workoutMilestone(previous: Int, current: Int) -> Int? {
        workoutCounts.last { $0 > previous && $0 <= current }
    }

    public static func workoutText(_ count: Int) -> String {
        count == 1 ? "Dein erstes Training" : "\(count). Training"
    }
}

/// Makes a workout's volume tangible ("so viel wie 3 Pferde").
public enum VolumeComparison {
    struct Thing {
        var kg: Double
        var singular: String
        var plural: String
    }

    static let things: [Thing] = [
        Thing(kg: 70, singular: "eine Waschmaschine", plural: "Waschmaschinen"),
        Thing(kg: 500, singular: "ein Konzertflügel", plural: "Konzertflügel"),
        Thing(kg: 600, singular: "ein Pferd", plural: "Pferde"),
        Thing(kg: 1_000, singular: "ein Kleinwagen", plural: "Kleinwagen"),
        Thing(kg: 2_300, singular: "ein Nashorn", plural: "Nashörner"),
        Thing(kg: 5_000, singular: "ein Elefant", plural: "Elefanten"),
    ]

    /// nil below 70 kg (nothing worth comparing).
    public static func text(forKilograms kg: Double) -> String? {
        guard let thing = things.last(where: { $0.kg <= kg }) else { return nil }
        let count = Int(kg / thing.kg)
        return count >= 2 ? "So viel wie \(count) \(thing.plural)" : "So viel wie \(thing.singular)"
    }
}

// MARK: - Coach

/// One short, friendly line for overview screens. Deterministic rules decide the text.
public struct CoachMessage: Hashable, Sendable {
    public enum Mood: Hashable, Sendable { case cheer, celebrate, rest, nudge }

    public var title: String
    public var text: String
    public var mood: Mood

    public init(title: String, text: String, mood: Mood) {
        self.title = title
        self.text = text
        self.mood = mood
    }
}

public enum CoachEngine {
    public struct HomeContext: Sendable {
        public var isWorkoutActive = false
        public var trainedToday = false
        public var plannedTodayTitle: String?
        public var nextPlanned: String?
        public var sessionsThisWeek = 0
        public var weeklyGoal = 0
        public var trend: WeekTrend = .steady

        public init(isWorkoutActive: Bool = false, trainedToday: Bool = false, plannedTodayTitle: String? = nil,
                    nextPlanned: String? = nil, sessionsThisWeek: Int = 0, weeklyGoal: Int = 0, trend: WeekTrend = .steady) {
            self.isWorkoutActive = isWorkoutActive
            self.trainedToday = trainedToday
            self.plannedTodayTitle = plannedTodayTitle
            self.nextPlanned = nextPlanned
            self.sessionsThisWeek = sessionsThisWeek
            self.weeklyGoal = weeklyGoal
            self.trend = trend
        }
    }

    public static func home(_ context: HomeContext) -> CoachMessage {
        if context.isWorkoutActive {
            return CoachMessage(title: "Dein Training läuft", text: "Mach weiter, wo du aufgehört hast.", mood: .nudge)
        }
        if context.trainedToday {
            return CoachMessage(title: "Stark gemacht!", text: "Heute erledigt. Jetzt zählen Eiweiß und Schlaf.", mood: .celebrate)
        }
        if context.weeklyGoal > 0, context.sessionsThisWeek >= context.weeklyGoal {
            return CoachMessage(title: "Wochenziel geschafft",
                                text: "\(context.sessionsThisWeek) von \(context.weeklyGoal) Einheiten – alles Weitere ist Bonus.",
                                mood: .celebrate)
        }
        if let title = context.plannedTodayTitle {
            return CoachMessage(title: "Heute: \(title)", text: "Ein Tipp auf LOS – deine Gewichte sind schon vorbereitet.", mood: .cheer)
        }
        if context.trend == .down {
            return CoachMessage(title: "Kleiner Durchhänger?", text: "Eine kurze Einheit reicht, um wieder reinzukommen.", mood: .nudge)
        }
        let next = context.nextPlanned.map { " Nächstes Training: \($0)." } ?? ""
        return CoachMessage(title: "Heute ist Pause", text: "Erholung macht dich stärker.\(next)", mood: .rest)
    }

    public struct NutritionContext: Sendable {
        public var calories: Double
        public var calorieTarget: Double?
        public var protein: Double
        public var proteinTarget: Double?
        public var streak: Streak
        public var hour: Int

        public init(calories: Double, calorieTarget: Double?, protein: Double, proteinTarget: Double?, streak: Streak, hour: Int) {
            self.calories = calories
            self.calorieTarget = calorieTarget
            self.protein = protein
            self.proteinTarget = proteinTarget
            self.streak = streak
            self.hour = hour
        }
    }

    public static func nutrition(_ context: NutritionContext) -> CoachMessage {
        if !context.streak.isCurrentDone {
            return context.streak.count > 0
                ? CoachMessage(title: "Halte deine Serie",
                               text: "Trag heute eine Mahlzeit ein – dann wird es Tag \(context.streak.count + 1).", mood: .nudge)
                : CoachMessage(title: "Leg los", text: "Eine Mahlzeit eintragen startet deine Serie.", mood: .cheer)
        }
        if let target = context.proteinTarget, target > 0, context.protein >= target {
            return CoachMessage(title: "Eiweißziel erreicht", text: "Deine Muskeln haben heute, was sie brauchen.", mood: .celebrate)
        }
        if let target = context.proteinTarget, target > 0, context.hour >= 15, context.protein < target * 0.5 {
            let open = Int((target - context.protein).rounded())
            return CoachMessage(title: "Noch Eiweiß offen", text: "Noch \(open) g – z. B. Skyr, Quark, Eier oder Hähnchen.", mood: .nudge)
        }
        if let target = context.calorieTarget, target > 0, context.calories > target * 1.1 {
            return CoachMessage(title: "Über dem Ziel", text: "Kein Problem – ein Tag zählt wenig, die Woche zählt.", mood: .rest)
        }
        let days = context.streak.count
        return CoachMessage(title: "Heute gezählt",
                            text: days == 1 ? "Tag 1 deiner Serie – weiter so." : "\(days) Tage in Folge – weiter so.", mood: .celebrate)
    }
}

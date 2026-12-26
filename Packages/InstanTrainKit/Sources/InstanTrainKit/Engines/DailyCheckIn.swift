import Foundation

/// How the user feels today – the five levels of the check-in slider.
public enum Feeling: Int, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case sick = 1, drained = 2, tired = 3, normal = 4, strong = 5

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .sick: "Krank"
        case .drained: "Sehr schlapp"
        case .tired: "Bisschen müde"
        case .normal: "Normal"
        case .strong: "Kraftvoll"
        }
    }

    public var symbol: String {
        switch self {
        case .sick: "thermometer.medium"
        case .drained: "battery.0percent"
        case .tired: "battery.25percent"
        case .normal: "battery.75percent"
        case .strong: "bolt.fill"
        }
    }
}

/// "Essen heute": a quick self-report until a nutrition app delivers real data.
public enum FoodStatus: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case onTrack = "on_track"
    case soSo = "so_so"
    case off

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .onTrack: "On Track"
        case .soSo: "Geht so"
        case .off: "Daneben"
        }
    }
}

/// The daily check-in (first app open of the day). One per user and day – the id is derived
/// from both, so two devices write the same row (last write wins). Synced to `daily_checkins`.
public struct DailyCheckIn: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    /// Local calendar day, "yyyy-MM-dd".
    public var day: String
    public var feeling: Feeling
    public var food: FoodStatus?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(userId: UUID, day: Date, feeling: Feeling, food: FoodStatus? = nil, now: Date = .now,
                calendar: Calendar = .current) {
        let key = Self.dayKey(day, calendar: calendar)
        self.id = Self.id(userId: userId, day: key)
        self.userId = userId
        self.day = key
        self.feeling = feeling
        self.food = food
        self.createdAt = now
        self.updatedAt = now
        self.deletedAt = nil
    }

    public static func id(userId: UUID, day: String) -> UUID { StableUUID.make("checkin:\(userId.uuidString.lowercased()):\(day)") }

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Start of the check-in's day in `calendar`.
    public func date(calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, day, feeling, food
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

/// The daily streak – retention without forcing a workout every day:
/// - a planned training day counts once the training is fully logged (every planned exercise with
///   all its sets) – or when the check-in says "krank" (it becomes a rest day);
/// - a free day counts with the check-in (or any training).
/// An open today never breaks the streak; it counts once done.
public enum DailyStreak {
    public struct Day: Sendable {
        public var planned: Bool
        public var trainedFully: Bool
        public var trainedAny: Bool
        public var feeling: Feeling?

        public init(planned: Bool, trainedFully: Bool, trainedAny: Bool, feeling: Feeling?) {
            self.planned = planned
            self.trainedFully = trainedFully
            self.trainedAny = trainedAny
            self.feeling = feeling
        }

        public var counts: Bool {
            if planned { return trainedFully || feeling == .sick }
            return feeling != nil || trainedAny
        }
    }

    public static func streak(today: Date = .now, calendar: Calendar = .current, maxDays: Int = 730,
                              day: (Date) -> Day) -> Streak {
        let start = calendar.startOfDay(for: today)
        let doneToday = day(start).counts
        var cursor = doneToday ? start : (calendar.date(byAdding: .day, value: -1, to: start) ?? start)
        var count = 0
        while count < maxDays, day(cursor).counts {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return Streak(count: count, isCurrentDone: doneToday)
    }

    /// What is still missing today for the streak (nil = done).
    public static func todo(for today: Day) -> String? {
        guard !today.counts else { return nil }
        if today.planned { return today.trainedAny ? "Training komplett eintragen" : "Heutiges Training" }
        return "Kurzer Check-in"
    }
}

/// Whether a workout fulfilled its plan: every planned exercise (or the one it was switched to)
/// with all planned sets logged.
public enum TrainingCompletion {
    public struct Logged: Sendable {
        public var exerciseId: UUID
        public var sourceExerciseId: UUID?
        public var sets: Int

        public init(exerciseId: UUID, sourceExerciseId: UUID? = nil, sets: Int) {
            self.exerciseId = exerciseId
            self.sourceExerciseId = sourceExerciseId
            self.sets = sets
        }
    }

    public static func isComplete(planned: PlannedWorkout, logged: [Logged]) -> Bool {
        guard !planned.exercises.isEmpty else { return logged.contains { $0.sets > 0 } }
        return planned.exercises.allSatisfy { item in
            logged.contains { ($0.exerciseId == item.exerciseId || $0.sourceExerciseId == item.exerciseId) && $0.sets >= item.sets }
        }
    }
}

/// The quiet regeneration picture on "Heute": sleep, feeling, food and recent training load.
/// Deterministic and only a hint – it never blocks training.
public enum Recovery {
    public enum Level: String, Sendable, Hashable {
        case good, okay, low, rest

        public var displayName: String {
            switch self {
            case .good: "Gut erholt"
            case .okay: "Okay"
            case .low: "Etwas müde – heute ruhiger"
            case .rest: "Heute lieber Pause"
            }
        }
    }

    public enum Sleep: String, Sendable, Hashable {
        case good, okay, short

        public init(hours: Double) {
            self = hours >= 7 ? .good : (hours >= 6 ? .okay : .short)
        }

        public var displayName: String {
            switch self {
            case .good: "Schlaf war gut"
            case .okay: "Schlaf war okay"
            case .short: "Wenig Schlaf"
            }
        }
    }

    public static func level(sleepHours: Double?, feeling: Feeling?, food: FoodStatus?, hardSetsLast48h: Int) -> Level {
        var score = 0
        if let sleepHours {
            switch Sleep(hours: sleepHours) {
            case .good: score += 1
            case .okay: break
            case .short: score -= 1
            }
        }
        switch feeling {
        case .strong: score += 1
        case .normal, nil: break
        case .tired: score -= 1
        case .drained: score -= 2
        case .sick: return .rest
        }
        if food == .off { score -= 1 }
        if hardSetsLast48h > 30 { score -= 1 }
        switch score {
        case 1...: return .good
        case 0: return .okay
        case -2 ... -1: return .low
        default: return .rest
        }
    }
}

/// "Kraftentwicklung": how much stronger the measured movement families got in the last weeks.
public enum StrengthTrend {
    /// Average change of the families trained in the last `days` against the profile before them
    /// (e.g. 0.04 = +4 %). nil without recent training or without an earlier value to compare.
    public static func change(
        library: [ExerciseDefinition] = ExerciseLibrary.exercises, performances: [ExercisePerformance],
        benchmarks: [StrengthBenchmark], endurance: EnduranceBenchmarks?, bodyWeight: Double?, sex: Sex?,
        experience: ExperienceLevel?, age: Int? = nil, days: Int = 28, now: Date = .now
    ) -> Double? {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let earlier = performances.filter { $0.date < cutoff }
        guard performances.contains(where: { $0.date >= cutoff }) else { return nil }
        let before = StrengthProfileBuilder.build(library: library, performances: earlier, benchmarks: benchmarks, endurance: endurance,
                                                  bodyWeight: bodyWeight, sex: sex, experience: experience, age: age, now: cutoff)
        let after = StrengthProfileBuilder.build(library: library, performances: performances, benchmarks: benchmarks, endurance: endurance,
                                                 bodyWeight: bodyWeight, sex: sex, experience: experience, age: age, now: now)
        let ratios = after.domains.values.compactMap { domain -> Double? in
            guard domain.source == .history, let old = before.domains[domain.domain], old.source != .estimated,
                  old.referenceOneRepMax > 0 else { return nil }
            return domain.referenceOneRepMax / old.referenceOneRepMax
        }
        guard !ratios.isEmpty else { return nil }
        return ratios.reduce(0, +) / Double(ratios.count) - 1
    }
}

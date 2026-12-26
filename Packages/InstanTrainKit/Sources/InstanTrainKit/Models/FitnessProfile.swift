import Foundation

public enum Sex: String, Codable, CaseIterable, Sendable, Hashable {
    case male, female, diverse

    public var displayName: String {
        switch self {
        case .male: "Männlich"
        case .female: "Weiblich"
        case .diverse: "Divers"
        }
    }
}

public enum ExperienceLevel: String, Codable, CaseIterable, Sendable, Hashable {
    case new
    case underOneYear = "under_one_year"
    case oneToThreeYears = "one_to_three_years"
    case moreThanThreeYears = "more_than_three_years"

    public var displayName: String {
        switch self {
        case .new: "Neu dabei"
        case .underOneYear: "Unter 1 Jahr"
        case .oneToThreeYears: "1–3 Jahre"
        case .moreThanThreeYears: "Über 3 Jahre"
        }
    }

    public var detail: String {
        switch self {
        case .new: "Ich fange gerade an oder starte neu."
        case .underOneYear: "Ich kenne die Grundübungen."
        case .oneToThreeYears: "Ich trainiere regelmäßig und steigere mich."
        case .moreThanThreeYears: "Ich trainiere seit Jahren strukturiert."
        }
    }

    /// Prior for the strength index when no lifts are known (1.0 = intermediate standard).
    public var strengthPrior: Double {
        switch self {
        case .new: 0.5
        case .underOneYear: 0.72
        case .oneToThreeYears: 1.0
        case .moreThanThreeYears: 1.25
        }
    }
}

/// A lift the user reports, e.g. bench press 80 kg × 8. Weight in kg as logged (per hand for dumbbells).
public struct StrengthBenchmark: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { exerciseId }
    public var exerciseId: UUID
    public var weight: Double
    public var reps: Int

    public init(exerciseId: UUID, weight: Double, reps: Int) {
        self.exerciseId = exerciseId
        self.weight = weight
        self.reps = reps
    }

    enum CodingKeys: String, CodingKey {
        case weight, reps
        case exerciseId = "exercise_id"
    }
}

/// Endurance values the user enters (no Apple Health data – that stays on the device).
public struct EnduranceBenchmarks: Codable, Hashable, Sendable {
    public var fiveKSeconds: Int?
    public var maxPushUps: Int?
    public var maxPullUps: Int?
    public var plankSeconds: Int?

    public init(fiveKSeconds: Int? = nil, maxPushUps: Int? = nil, maxPullUps: Int? = nil, plankSeconds: Int? = nil) {
        self.fiveKSeconds = fiveKSeconds
        self.maxPushUps = maxPushUps
        self.maxPullUps = maxPullUps
        self.plankSeconds = plankSeconds
    }

    public var isEmpty: Bool { fiveKSeconds == nil && maxPushUps == nil && maxPullUps == nil && plankSeconds == nil }

    /// Easy running pace (seconds per km): 5-km pace plus ≈ 75 s – conversational, zone 2.
    public var easyPaceSecondsPerKm: Int? {
        fiveKSeconds.flatMap { $0 > 0 ? $0 / 5 + 75 : nil }
    }

    enum CodingKeys: String, CodingKey {
        case fiveKSeconds = "five_k_seconds"
        case maxPushUps = "max_push_ups"
        case maxPullUps = "max_pull_ups"
        case plankSeconds = "plank_seconds"
    }
}

public enum Injury: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case shoulder, knee, lowerBack = "lower_back", elbow, wrist

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shoulder: "Schulter"
        case .knee: "Knie"
        case .lowerBack: "Unterer Rücken"
        case .elbow: "Ellbogen"
        case .wrist: "Handgelenk"
        }
    }

    /// Exercises left out of generated plans for this limitation.
    public func excludes(_ exercise: ExerciseDefinition) -> Bool {
        let name = exercise.name
        switch self {
        case .shoulder:
            return ["Overhead Press", "Dips", "Pike Push-Up", "Machine Shoulder Press"].contains(name)
        case .knee:
            return exercise.movementPattern == .lunge || ["Leg Extension", "Hack Squat", "Squat"].contains(name)
        case .lowerBack:
            return ["Deadlift", "Barbell Row", "Romanian Deadlift", "Squat", "Dumbbell Romanian Deadlift"].contains(name)
        case .elbow:
            return ["Overhead Triceps Extension", "Barbell Curl", "Dips"].contains(name)
        case .wrist:
            return ["Push-Up", "Pike Push-Up", "Barbell Curl"].contains(name)
        }
    }
}

public enum SubGoal: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case strength, muscle, endurance
    case coreStrength = "core_strength"
    case posture
    case upperBody = "upper_body"
    case legsGlutes = "legs_glutes"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .strength: "Maximalkraft"
        case .muscle: "Muskelaufbau"
        case .endurance: "Kraftausdauer"
        case .coreStrength: "Core-Stärke"
        case .posture: "Haltung & Dysbalancen"
        case .upperBody: "Fokus Oberkörper"
        case .legsGlutes: "Fokus Beine & Po"
        }
    }

    public var symbol: String {
        switch self {
        case .strength: "bolt.fill"
        case .muscle: "figure.strengthtraining.traditional"
        case .endurance: "repeat"
        case .coreStrength: "figure.core.training"
        case .posture: "figure.stand"
        case .upperBody: "figure.arms.open"
        case .legsGlutes: "figure.step.training"
        }
    }
}

/// Equipment that can be available at a training location.
/// How hard and how many sets: the usual volume style or few sets to failure (top set + back-off).
public enum TrainingStyle: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case volume
    case fewToFailure = "few_to_failure"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .volume: "Mehrere Sätze"
        case .fewToFailure: "Wenige Sätze bis zum Versagen"
        }
    }

    public var example: String {
        switch self {
        case .volume: "Bankdrücken: 3 × 8–10, jeweils 1–3 Wiederholungen im Tank"
        case .fewToFailure: "Bankdrücken: aufwärmen → 1 Satz bis nichts mehr geht → 1 Satz mit 10 % weniger, wieder bis zum Versagen"
        }
    }
}

public enum AvailableEquipment: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case barbell, rack, bench, dumbbells
    case pullUpBar = "pull_up_bar"
    case dipBars = "dip_bars"
    case machines, cables
    case kettlebells, bands, rings
    case treadmill, bike, rower
    case skiErg = "ski_erg"
    case sled
    case medicineBall = "medicine_ball"
    case pool

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .barbell: "Langhantel"
        case .rack: "Rack / Ständer"
        case .bench: "Hantelbank"
        case .dumbbells: "Kurzhanteln"
        case .pullUpBar: "Klimmzugstange"
        case .dipBars: "Dip-Barren"
        case .machines: "Maschinen"
        case .cables: "Kabelzug"
        case .kettlebells: "Kettlebells"
        case .bands: "Widerstandsbänder"
        case .rings: "Turnringe"
        case .treadmill: "Laufband"
        case .bike: "Rad / Ergometer"
        case .rower: "Rudergerät"
        case .skiErg: "SkiErg"
        case .sled: "Schlitten"
        case .medicineBall: "Medizinball"
        case .pool: "Schwimmbad"
        }
    }

    /// Strength equipment and cardio machines are shown as two groups.
    public var isCardio: Bool {
        switch self {
        case .treadmill, .bike, .rower, .skiErg, .sled, .pool: true
        default: false
        }
    }

    public static let strengthEquipment: [AvailableEquipment] = allCases.filter { !$0.isCardio }
    public static let cardioEquipment: [AvailableEquipment] = allCases.filter(\.isCardio)

    /// What a normal gym has (Hyrox stations and a pool only when the user says so).
    public static let typicalGym: Set<AvailableEquipment> = [
        .barbell, .rack, .bench, .dumbbells, .pullUpBar, .dipBars, .machines, .cables, .kettlebells, .bands,
        .treadmill, .bike, .rower,
    ]

    /// Body-weight training: bars, rings and bands (rings replace bars).
    public static let bodyweightTools: Set<AvailableEquipment> = [.pullUpBar, .dipBars, .rings, .bands]

    /// Rings can do everything a pull-up bar and dip bars can.
    public static func effective(_ equipment: Set<AvailableEquipment>) -> Set<AvailableEquipment> {
        equipment.contains(.rings) ? equipment.union([.pullUpBar, .dipBars]) : equipment
    }
}

public enum TrainingLocation: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    /// Calisthenics isn't a sport of its own but a place: a park with bars (or a hotel gym-less week).
    case gym, home, park, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gym: "Gym"
        case .home: "Zuhause"
        case .park: "Calisthenics-Park"
        case .other: "Unterwegs"
        }
    }

    public var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .home: "house.fill"
        case .park: "figure.gymnastics"
        case .other: "suitcase.fill"
        }
    }

    public var defaultEquipment: Set<AvailableEquipment> {
        switch self {
        case .gym: AvailableEquipment.typicalGym
        case .home: [.dumbbells]
        case .park: [.pullUpBar, .dipBars]
        case .other: []
        }
    }
}

/// How the training week is divided. `.automatic` lets the generator pick the best fit.
public enum PlanSplit: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case automatic
    case fullBody = "full_body"
    case upperLower = "upper_lower"
    case pushPullLegs = "push_pull_legs"
    case arnold

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "Automatisch"
        case .fullBody: "Ganzkörper"
        case .upperLower: "Ober-/Unterkörper"
        case .pushPullLegs: "Push / Pull / Beine"
        case .arnold: "Arnold-Split"
        }
    }

    public var detail: String {
        switch self {
        case .automatic: "Passend zu deinen Tagen"
        case .fullBody: "Jeder Muskel an jedem Tag"
        case .upperLower: "Oben und unten im Wechsel"
        case .pushPullLegs: "Drücken · Ziehen · Beine"
        case .arnold: "Brust & Rücken · Schultern & Arme · Beine"
        }
    }

    /// Splits with three day types need at least three days, otherwise a muscle group gets no day.
    public func suits(days: Int) -> Bool {
        switch self {
        case .automatic, .fullBody: days >= 1
        case .upperLower: days >= 2
        case .pushPullLegs, .arnold: days >= 3
        }
    }
}

/// What a single day of an adapted week offers.
public enum DaySetting: String, Codable, CaseIterable, Sendable, Hashable {
    /// The plan's normal equipment (gym, or the home setup of the plan).
    case gym
    /// Only the body weight (calisthenics), plus the bars the user has.
    case bodyweight
    case rest

    public var displayName: String {
        switch self {
        case .gym: "Gym"
        case .bodyweight: "Körpergewicht"
        case .rest: "Pause"
        }
    }

    public var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .bodyweight: "figure.cross.training"
        case .rest: "moon.zzz.fill"
        }
    }
}

/// Why a week looks different (shown on the plan, never changes the goals).
public enum WeekReason: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case vacation, travel, busy, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vacation: "Urlaub"
        case .travel: "Reise"
        case .busy: "Wenig Zeit"
        case .other: "Anders als sonst"
        }
    }

    public var symbol: String {
        switch self {
        case .vacation: "sun.max.fill"
        case .travel: "suitcase.fill"
        case .busy: "clock.fill"
        case .other: "calendar"
        }
    }
}

public struct DayAvailability: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { weekday }
    /// 1 = Monday … 7 = Sunday.
    public var weekday: Int
    public var setting: DaySetting

    public init(weekday: Int, setting: DaySetting) {
        self.weekday = weekday
        self.setting = setting
    }
}

/// One week of a plan adapted to what is possible that week (holiday, travel, little time).
/// The goals stay the same; only the days and exercises change. Stored on the plan.
public struct WeekOverride: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// Monday 00:00 (local) of the adapted week.
    public var weekStart: Date
    public var reason: WeekReason?
    public var availability: [DayAvailability]
    /// Equipment on body-weight days (pull-up bar, dip bars).
    public var bodyweightEquipment: [AvailableEquipment]
    public var sessionMinutes: Int
    /// The complete week as it will be trained (days before the change stay as planned).
    public var days: [PlanDay]
    public var createdAt: Date

    public init(id: UUID = UUID(), weekStart: Date, reason: WeekReason?, availability: [DayAvailability],
                bodyweightEquipment: [AvailableEquipment], sessionMinutes: Int, days: [PlanDay], createdAt: Date = .now) {
        self.id = id
        self.weekStart = weekStart
        self.reason = reason
        self.availability = availability.sorted { $0.weekday < $1.weekday }
        self.bodyweightEquipment = bodyweightEquipment
        self.sessionMinutes = sessionMinutes
        self.days = days.sorted { $0.weekday < $1.weekday }
        self.createdAt = createdAt
    }

    public func setting(for weekday: Int) -> DaySetting? { availability.first { $0.weekday == weekday }?.setting }

    enum CodingKeys: String, CodingKey {
        case id, reason, availability, days
        case weekStart = "week_start"
        case bodyweightEquipment = "bodyweight_equipment"
        case sessionMinutes = "session_minutes"
        case createdAt = "created_at"
    }
}

/// One exercise in a planned workout. Target weights are computed live from history
/// and the strength profile, so a plan never goes stale.
public struct PlannedExercise: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { exerciseId }
    public var exerciseId: UUID
    public var sets: Int
    public var repMin: Int
    public var repMax: Int
    /// Rest after each set (seconds); nil = recommendation for the exercise type.
    public var restSeconds: Int?
    /// "Wenige Sätze bis zum Versagen": set 1 is a top set to failure, the next sets are back-off
    /// sets ≈ 10 % lighter (after a warm-up that isn't logged). nil = the usual 1–3 reps in reserve.
    public var toFailure: Bool?

    public init(exerciseId: UUID, sets: Int, repMin: Int, repMax: Int, restSeconds: Int? = nil, toFailure: Bool? = nil) {
        self.exerciseId = exerciseId
        self.sets = sets
        self.repMin = repMin
        self.repMax = repMax
        self.restSeconds = restSeconds
        self.toFailure = toFailure
    }

    public var isToFailure: Bool { toFailure == true }

    enum CodingKeys: String, CodingKey {
        case sets
        case exerciseId = "exercise_id"
        case repMin = "rep_min"
        case repMax = "rep_max"
        case restSeconds = "rest_seconds"
        case toFailure = "to_failure"
    }
}

public struct PlannedWorkout: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var focus: WorkoutFocus
    public var exercises: [PlannedExercise]
    /// Running, endurance, Hyrox, mobility and athletics sessions: blocks instead of exercises.
    public var blocks: [SessionBlock]?
    /// The sport of the day (nil = strength, plans from before sports existed).
    public var discipline: TrainingDiscipline?

    public init(id: UUID = UUID(), title: String, focus: WorkoutFocus, exercises: [PlannedExercise],
                blocks: [SessionBlock]? = nil, discipline: TrainingDiscipline? = nil) {
        self.id = id
        self.title = title
        self.focus = focus
        self.exercises = exercises
        self.blocks = blocks?.isEmpty == true ? nil : blocks
        self.discipline = discipline
    }

    /// A structured session (run, ride, Hyrox, mobility) rather than sets and reps.
    public var isSession: Bool { !(blocks ?? []).isEmpty }

    public var sport: TrainingDiscipline { discipline ?? .strength }

    /// Rough duration: work time per set plus rest (longer for compound lifts), or the blocks' time.
    public func estimatedMinutes(paceSecondsPerKm: Int = 360, exercise: (UUID) -> ExerciseDefinition?) -> Int {
        if let blocks, !blocks.isEmpty {
            let minutes = blocks.reduce(0.0) { $0 + $1.totalMinutes(paceSecondsPerKm: paceSecondsPerKm) }
            return max(10, Int((minutes / 5).rounded()) * 5)
        }
        let seconds = exercises.reduce(0.0) { total, planned in
            let compound = exercise(planned.exerciseId)?.isCompound ?? false
            return total + Double(planned.sets) * (45 + (compound ? 120 : 75))
        }
        return max(10, Int((seconds / 60 / 5).rounded()) * 5)
    }
}

/// A workout scheduled on a weekday (1 = Monday … 7 = Sunday).
public struct PlanDay: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { weekday }
    public var weekday: Int
    public var workout: PlannedWorkout

    public init(weekday: Int, workout: PlannedWorkout) {
        self.weekday = weekday
        self.workout = workout
    }

    public static func shortName(_ weekday: Int) -> String {
        ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][max(0, min(6, weekday - 1))]
    }

    public static func longName(_ weekday: Int) -> String {
        ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"][max(0, min(6, weekday - 1))]
    }
}

/// A training plan for one location. Synced to `training_plans`.
public struct TrainingPlan: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var name: String
    public var location: TrainingLocation
    public var equipment: [AvailableEquipment]
    public var sessionMinutes: Int
    public var subGoals: [SubGoal]
    public var preferredExerciseIds: [UUID]
    public var days: [PlanDay]
    /// The user's split choice (nil = automatic).
    public var split: PlanSplit?
    /// What the plan trains, most important first (nil = strength only, plans from before sports existed).
    public var disciplines: [TrainingDiscipline]?
    /// Weeks adapted to holidays, travel or little time (newest last, old weeks pruned).
    public var weekOverrides: [WeekOverride]?
    public var isActive: Bool
    public var startsOn: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, name: String, location: TrainingLocation, equipment: [AvailableEquipment],
        sessionMinutes: Int, subGoals: [SubGoal], preferredExerciseIds: [UUID], days: [PlanDay], split: PlanSplit? = nil,
        disciplines: [TrainingDiscipline]? = nil, weekOverrides: [WeekOverride]? = nil, isActive: Bool = true,
        startsOn: Date = .now, createdAt: Date = .now, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.name = name
        self.location = location
        self.equipment = equipment
        self.sessionMinutes = sessionMinutes
        self.subGoals = subGoals
        self.preferredExerciseIds = preferredExerciseIds
        self.days = days.sorted { $0.weekday < $1.weekday }
        self.split = split
        self.disciplines = disciplines
        self.weekOverrides = weekOverrides
        self.isActive = isActive
        self.startsOn = startsOn
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    public var weekdays: [Int] { days.map(\.weekday) }

    /// What the plan trains (strength for plans from before sports existed).
    public var sports: [TrainingDiscipline] { disciplines?.isEmpty == false ? disciplines! : [.strength] }

    public func day(for weekday: Int) -> PlanDay? { days.first { $0.weekday == weekday } }

    /// Monday 00:00 of the week containing `date`.
    public static func weekStart(of date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -(weekday(of: start, calendar: calendar) - 1), to: start) ?? start
    }

    /// The adapted week containing `date`, if there is one.
    public func override(forWeekOf date: Date, calendar: Calendar = .current) -> WeekOverride? {
        let start = Self.weekStart(of: date, calendar: calendar)
        return weekOverrides?.last { calendar.isDate($0.weekStart, inSameDayAs: start) }
    }

    /// The days that apply in the week of `date`: the adapted week, or the normal plan.
    public func days(forWeekOf date: Date, calendar: Calendar = .current) -> [PlanDay] {
        override(forWeekOf: date, calendar: calendar)?.days ?? days
    }

    /// A copy whose `days` are the ones that apply in the week of `date` (adapted or normal).
    /// For display only – save the original plan, never this copy.
    public func forWeek(of date: Date = .now, calendar: Calendar = .current) -> TrainingPlan {
        var copy = self
        copy.days = days(forWeekOf: date, calendar: calendar)
        return copy
    }

    /// The workout planned on `date` (adapted weeks included).
    public func day(on date: Date, calendar: Calendar = .current) -> PlanDay? {
        let weekday = Self.weekday(of: date, calendar: calendar)
        return days(forWeekOf: date, calendar: calendar).first { $0.weekday == weekday }
    }

    /// Stores an adapted week (replacing one for the same week) and drops weeks older than 4 weeks.
    public mutating func setOverride(_ week: WeekOverride?, forWeekOf date: Date, now: Date = .now, calendar: Calendar = .current) {
        let start = Self.weekStart(of: date, calendar: calendar)
        let oldest = calendar.date(byAdding: .day, value: -28, to: Self.weekStart(of: now, calendar: calendar)) ?? now
        var list = (weekOverrides ?? []).filter { !calendar.isDate($0.weekStart, inSameDayAs: start) && $0.weekStart >= oldest }
        if let week { list.append(week) }
        weekOverrides = list.isEmpty ? nil : list
    }

    /// 1 = Monday … 7 = Sunday.
    public static func weekday(of date: Date, calendar: Calendar = .current) -> Int {
        let sundayBased = calendar.component(.weekday, from: date) // 1 = Sunday
        return (sundayBased + 5) % 7 + 1
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, location, equipment, days, split, disciplines
        case userId = "user_id"
        case weekOverrides = "week_overrides"
        case sessionMinutes = "session_minutes"
        case subGoals = "sub_goals"
        case preferredExerciseIds = "preferred_exercise_ids"
        case isActive = "is_active"
        case startsOn = "starts_on"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

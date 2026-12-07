import Foundation

/// What someone trains – the first question of the plan setup. Strength and calisthenics use the
/// exercise generator; running, endurance, Hyrox, mobility and team-sport athletics get structured
/// sessions (blocks with time/distance and intensity). More sports plug in here later.
public enum TrainingDiscipline: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case strength, calisthenics, running, hyrox, endurance, mobility
    case teamSport = "team_sport"

    public var id: String { rawValue }

    /// What the app offers to choose: the gym and Hyrox (trained in the gym too). The other sports
    /// stay decodable so older plans and profiles still load – they are just not offered any more.
    public static let offered: [TrainingDiscipline] = [.strength, .hyrox]

    public var displayName: String {
        switch self {
        case .strength: "Gym & Gewichte"
        case .calisthenics: "Calisthenics"
        case .running: "Laufen"
        case .hyrox: "Hyrox"
        case .endurance: "Ausdauer"
        case .mobility: "Mobility & Yoga"
        case .teamSport: "Athletik für Teamsport"
        }
    }

    public var detail: String {
        switch self {
        case .strength: "Maschinen, Hanteln, Körpergewicht"
        case .calisthenics: "Kraft mit dem eigenen Körper"
        case .running: "Locker, Intervalle, langer Lauf"
        case .hyrox: "Laufen, Kraft und Stationen"
        case .endurance: "Rad, Rudern oder Schwimmen"
        case .mobility: "Beweglich und schmerzfrei"
        case .teamSport: "Schneller, sprungkräftiger, robuster"
        }
    }

    public var symbol: String {
        switch self {
        case .strength: "dumbbell.fill"
        case .calisthenics: "figure.strengthtraining.functional"
        case .running: "figure.run"
        case .hyrox: "figure.mixed.cardio"
        case .endurance: "figure.outdoor.cycle"
        case .mobility: "figure.yoga"
        case .teamSport: "figure.soccer"
        }
    }

    /// Equipment worth asking about for this sport (the "Was hast du?" step shows these first).
    public var relevantEquipment: [AvailableEquipment] {
        switch self {
        case .strength: [.barbell, .rack, .bench, .dumbbells, .kettlebells, .machines, .cables, .pullUpBar, .dipBars]
        case .calisthenics: [.pullUpBar, .dipBars, .rings, .bands]
        case .running: [.treadmill]
        case .hyrox: [.treadmill, .rower, .skiErg, .sled, .medicineBall, .kettlebells, .dumbbells]
        case .endurance: [.bike, .rower, .pool, .treadmill]
        case .mobility: [.bands]
        case .teamSport: [.dumbbells, .kettlebells, .barbell, .rack, .bands]
        }
    }
}

public enum SessionIntensity: String, Codable, CaseIterable, Sendable, Hashable {
    case easy, moderate, hard, max

    public var displayName: String {
        switch self {
        case .easy: "locker"
        case .moderate: "zügig"
        case .hard: "hart"
        case .max: "maximal"
        }
    }
}

/// One part of a session: "Einlaufen 10 min locker", "6 × 3 min hart, 2 min Trab", "30 Wall Balls".
public struct SessionBlock: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var minutes: Double?
    public var meters: Int?
    public var repeats: Int
    /// Easy recovery between repeats, in minutes.
    public var recoveryMinutes: Double?
    public var intensity: SessionIntensity
    /// Pace, reps or a cue ("≈ 6:10 min/km", "Unterhaltung möglich").
    public var note: String?

    public init(id: UUID = UUID(), title: String, minutes: Double? = nil, meters: Int? = nil, repeats: Int = 1,
                recoveryMinutes: Double? = nil, intensity: SessionIntensity, note: String? = nil) {
        self.id = id
        self.title = title
        self.minutes = minutes
        self.meters = meters
        self.repeats = max(1, repeats)
        self.recoveryMinutes = recoveryMinutes
        self.intensity = intensity
        self.note = note
    }

    /// Minutes this block takes (distance blocks are estimated from `pace` seconds per km).
    public func totalMinutes(paceSecondsPerKm: Int = 360) -> Double {
        let work = minutes ?? meters.map { Double($0) / 1_000 * Double(paceSecondsPerKm) / 60 } ?? 2
        return Double(repeats) * work + Double(max(0, repeats - 1)) * (recoveryMinutes ?? 0)
    }

    /// "6 × 3 min · hart · 2 min Pause" / "1 km · zügig" / "10 min · locker".
    public var summary: String {
        var parts: [String] = []
        let amount: String? = minutes.map { "\(Self.number($0)) min" } ?? meters.map { $0 >= 1_000 ? "\(Self.number(Double($0) / 1_000)) km" : "\($0) m" }
        if let amount { parts.append(repeats > 1 ? "\(repeats) × \(amount)" : amount) } else if repeats > 1 { parts.append("\(repeats) Runden") }
        parts.append(intensity.displayName)
        if let recoveryMinutes, repeats > 1 { parts.append("\(Self.number(recoveryMinutes)) min Pause") }
        return parts.joined(separator: " · ")
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    enum CodingKeys: String, CodingKey {
        case id, title, minutes, meters, repeats, intensity, note
        case recoveryMinutes = "recovery_minutes"
    }
}

/// Builds the non-strength sessions of a week. Deterministic, scaled by experience and time.
public enum SportSessionBuilder {
    public struct Context: Sendable {
        public var experience: ExperienceLevel
        public var sessionMinutes: Int
        public var equipment: Set<AvailableEquipment>
        /// Easy running pace from the endurance profile (seconds per km), if known.
        public var easyPaceSecondsPerKm: Int?

        public init(experience: ExperienceLevel, sessionMinutes: Int, equipment: Set<AvailableEquipment>, easyPaceSecondsPerKm: Int? = nil) {
            self.experience = experience
            self.sessionMinutes = sessionMinutes
            self.equipment = equipment
            self.easyPaceSecondsPerKm = easyPaceSecondsPerKm
        }

        var level: Int {
            switch experience {
            case .new: 0
            case .underOneYear: 1
            case .oneToThreeYears: 2
            case .moreThanThreeYears: 3
            }
        }

        func pace(faster seconds: Int) -> String? {
            easyPaceSecondsPerKm.map { pace in
                let value = max(150, pace - seconds)
                return "≈ \(value / 60):\(String(format: "%02d", value % 60)) min/km"
            }
        }
    }

    /// The session for the `occurrence`-th time a sport appears in the week.
    public static func session(_ discipline: TrainingDiscipline, occurrence: Int, context: Context) -> PlannedWorkout {
        switch discipline {
        case .running: running(occurrence, context)
        case .endurance: endurance(occurrence, context)
        case .hyrox: hyroxSimulation(context)
        case .mobility: mobility(context)
        case .teamSport: athletics(context)
        case .strength, .calisthenics:
            PlannedWorkout(title: discipline.displayName, focus: .sport(discipline), exercises: [], discipline: discipline)
        }
    }

    static func running(_ occurrence: Int, _ context: Context) -> PlannedWorkout {
        let minutes = Double(max(25, context.sessionMinutes))
        let kinds = ["easy", "intervals", "long", "tempo"]
        let kind = kinds[occurrence % kinds.count]
        let blocks: [SessionBlock]
        let title: String
        switch kind {
        case "intervals":
            title = "Intervall-Lauf"
            let repeats = [4, 5, 6, 8][context.level]
            blocks = [
                SessionBlock(title: "Einlaufen", minutes: 10, intensity: .easy, note: context.pace(faster: 0)),
                SessionBlock(title: "Intervalle", minutes: 3, repeats: repeats, recoveryMinutes: 2, intensity: .hard,
                             note: context.pace(faster: 75) ?? "Schnell, aber gleichmäßig – die letzte Wiederholung so schnell wie die erste"),
                SessionBlock(title: "Auslaufen", minutes: 8, intensity: .easy),
            ]
        case "long":
            title = "Langer Lauf"
            blocks = [SessionBlock(title: "Langer, lockerer Lauf", minutes: (minutes * 1.4).rounded(), intensity: .easy,
                                   note: context.pace(faster: -15) ?? "So langsam, dass du dich unterhalten kannst")]
        case "tempo":
            title = "Tempolauf"
            blocks = [
                SessionBlock(title: "Einlaufen", minutes: 10, intensity: .easy),
                SessionBlock(title: "Tempo", minutes: 8, repeats: context.level >= 2 ? 3 : 2, recoveryMinutes: 2, intensity: .moderate,
                             note: context.pace(faster: 40) ?? "Zügig – kurze Sätze sind noch möglich"),
                SessionBlock(title: "Auslaufen", minutes: 6, intensity: .easy),
            ]
        default:
            title = "Lockerer Lauf"
            blocks = [SessionBlock(title: "Lockerer Lauf", minutes: minutes, intensity: .easy,
                                   note: context.pace(faster: 0) ?? "Zone 2 – du kannst dich noch unterhalten")]
        }
        return PlannedWorkout(title: title, focus: .sport(.running), exercises: [], blocks: blocks, discipline: .running)
    }

    static func endurance(_ occurrence: Int, _ context: Context) -> PlannedWorkout {
        let sport: (name: String, verb: String)
        if context.equipment.contains(.pool) { sport = ("Schwimmen", "Schwimmen") }
        else if context.equipment.contains(.rower) && !context.equipment.contains(.bike) { sport = ("Rudern", "Rudern") }
        else { sport = ("Rad", "Radfahren") }
        let minutes = Double(max(30, context.sessionMinutes))
        if occurrence % 2 == 1 {
            return PlannedWorkout(title: "\(sport.name): Intervalle", focus: .sport(.endurance), exercises: [], blocks: [
                SessionBlock(title: "Warm machen", minutes: 10, intensity: .easy),
                SessionBlock(title: "Intervalle", minutes: 4, repeats: [3, 4, 5, 6][context.level], recoveryMinutes: 3, intensity: .hard),
                SessionBlock(title: "Locker ausklingen", minutes: 8, intensity: .easy),
            ], discipline: .endurance)
        }
        return PlannedWorkout(title: "\(sport.name): Grundlage", focus: .sport(.endurance), exercises: [], blocks: [
            SessionBlock(title: "\(sport.verb) locker", minutes: minutes, intensity: .easy, note: "Gleichmäßig, Unterhaltung möglich"),
        ], discipline: .endurance)
    }

    /// Run + station rounds, stations picked from what is available.
    static func hyroxSimulation(_ context: Context) -> PlannedWorkout {
        var stations: [(String, String)] = []
        if context.equipment.contains(.skiErg) { stations.append(("SkiErg", "500 m")) }
        if context.equipment.contains(.sled) { stations.append(("Schlitten schieben", "25 m")) }
        stations.append(("Burpee Broad Jumps", "20 Wdh."))
        if context.equipment.contains(.rower) { stations.append(("Rudern", "500 m")) }
        if context.equipment.contains(.kettlebells) || context.equipment.contains(.dumbbells) { stations.append(("Farmer's Carry", "100 m")) }
        stations.append(("Ausfallschritte", "20 m"))
        if context.equipment.contains(.medicineBall) { stations.append(("Wall Balls", "30 Wdh.")) }
        let rounds = min(stations.count, [3, 4, 5, 6][context.level])
        var blocks = [SessionBlock(title: "Warm machen", minutes: 10, intensity: .easy)]
        for station in stations.prefix(rounds) {
            blocks.append(SessionBlock(title: "Lauf", meters: 1_000, intensity: .moderate, note: context.pace(faster: 45)))
            blocks.append(SessionBlock(title: station.0, intensity: .hard, note: station.1))
        }
        blocks.append(SessionBlock(title: "Auslaufen", minutes: 5, intensity: .easy))
        return PlannedWorkout(title: "Hyrox-Simulation", focus: .sport(.hyrox), exercises: [], blocks: blocks, discipline: .hyrox)
    }

    static func mobility(_ context: Context) -> PlannedWorkout {
        let each = Double(max(6, min(12, context.sessionMinutes / 4)))
        return PlannedWorkout(title: "Mobility", focus: .sport(.mobility), exercises: [], blocks: [
            SessionBlock(title: "Hüfte & unterer Rücken", minutes: each, intensity: .easy, note: "Langsam, ruhig atmen"),
            SessionBlock(title: "Schultern & Brustwirbelsäule", minutes: each, intensity: .easy),
            SessionBlock(title: "Beine & Waden", minutes: each, intensity: .easy),
            SessionBlock(title: "Atmung & Entspannung", minutes: 4, intensity: .easy),
        ], discipline: .mobility)
    }

    static func athletics(_ context: Context) -> PlannedWorkout {
        PlannedWorkout(title: "Sprints & Sprünge", focus: .sport(.teamSport), exercises: [], blocks: [
            SessionBlock(title: "Warm machen & Lauf-ABC", minutes: 12, intensity: .easy),
            SessionBlock(title: "Sprints 30 m", repeats: [4, 6, 6, 8][context.level], recoveryMinutes: 1.5, intensity: .max,
                         note: "Volle Pause – jeder Sprint maximal schnell"),
            SessionBlock(title: "Sprünge (Broad Jumps)", repeats: 3, recoveryMinutes: 1, intensity: .hard, note: "5 Sprünge pro Runde"),
            SessionBlock(title: "Richtungswechsel", minutes: 2, repeats: 4, recoveryMinutes: 1, intensity: .hard),
            SessionBlock(title: "Auslaufen", minutes: 5, intensity: .easy),
        ], discipline: .teamSport)
    }
}

/// Spreads the chosen sports over the training days and fills each day: weight-training days come
/// from `PlanGenerator` (gym equipment), calisthenics days from the generator with bars/rings/bands
/// only, everything else from `SportSessionBuilder`. Hyrox mixes simulation, strength and runs; team
/// sport mixes sprints & jumps with strength. The same kind is not put on two days in a row where the
/// week allows it, and the long run lands on the last running day.
public enum SportWeekBuilder {
    enum DayKind: Hashable {
        /// A weight-training day (for strength, Hyrox or team sport).
        case gym(TrainingDiscipline)
        case bodyweight
        case session(TrainingDiscipline)

        var family: String {
            switch self {
            case .gym, .bodyweight: "strength"
            case .session(let sport): sport == .hyrox ? "running" : sport.rawValue
            }
        }
    }

    /// How many days each sport gets: the most important sport first, every sport at least once
    /// while there are enough days.
    static func counts(for sports: [TrainingDiscipline], days: Int) -> [(TrainingDiscipline, Int)] {
        let chosen = Array(sports.prefix(max(1, days)))
        let base = days / chosen.count
        let extra = days % chosen.count
        return chosen.enumerated().map { index, sport in (sport, base + (index < extra ? 1 : 0)) }
    }

    /// Days per sport for a week (the most important sport gets the extra days).
    public static func dayCounts(sports: [TrainingDiscipline], days: Int) -> [TrainingDiscipline: Int] {
        guard days > 0, !sports.isEmpty else { return [:] }
        return Dictionary(counts(for: sports, days: days), uniquingKeysWith: +)
    }

    /// The day kinds one sport contributes.
    static func kinds(for sport: TrainingDiscipline, count: Int) -> [DayKind] {
        let cycle: [DayKind] = switch sport {
        case .strength: [.gym(.strength)]
        case .calisthenics: [.bodyweight]
        case .hyrox: [.session(.hyrox), .gym(.hyrox), .session(.running), .session(.running)]
        case .teamSport: [.session(.teamSport), .gym(.teamSport)]
        case .running, .endurance, .mobility: [.session(sport)]
        }
        return (0..<count).map { cycle[$0 % cycle.count] }
    }

    /// Orders the kinds over the week: never the same family twice in a row when avoidable,
    /// the more frequent kinds first, ties by the user's priority.
    static func arrange(_ kinds: [DayKind], priority: [TrainingDiscipline]) -> [DayKind] {
        var remaining = kinds
        var result: [DayKind] = []
        func rank(_ kind: DayKind) -> Int {
            switch kind {
            case .gym(let sport), .session(let sport): priority.firstIndex(of: sport) ?? 9
            case .bodyweight: priority.firstIndex(of: .calisthenics) ?? 9
            }
        }
        while !remaining.isEmpty {
            let previous = result.last?.family
            var families: [String: Int] = [:]
            for kind in remaining { families[kind.family, default: 0] += 1 }
            let candidates = remaining.enumerated().sorted { lhs, rhs in
                let l = (lhs.element.family == previous ? 1 : 0, -(families[lhs.element.family] ?? 0), rank(lhs.element), lhs.offset)
                let r = (rhs.element.family == previous ? 1 : 0, -(families[rhs.element.family] ?? 0), rank(rhs.element), rhs.offset)
                return l < r
            }
            let pick = candidates[0].offset
            result.append(remaining.remove(at: pick))
        }
        return result
    }

    /// The week as kinds per weekday.
    static func layout(_ request: PlanRequest, weekdays: [Int]) -> [(weekday: Int, kind: DayKind)] {
        let kinds = counts(for: request.disciplines, days: weekdays.count).flatMap { kinds(for: $0.0, count: $0.1) }
        return Array(zip(weekdays, arrange(kinds, priority: request.disciplines))).map { ($0.0, $0.1) }
    }

    public static func plan(
        _ request: PlanRequest, userId: UUID, library: [ExerciseDefinition] = ExerciseLibrary.exercises,
        usage: [UUID: ExerciseUsage] = [:], now: Date = .now
    ) -> TrainingPlan {
        let weekdays = request.weekdays.isEmpty
            ? PlanGenerator.suggestedWeekdays(count: max(3, request.disciplines.count))
            : Array(request.weekdays.prefix(7))
        let week = layout(request, weekdays: weekdays)
        var days: [PlanDay] = []

        // Weight-training days: one generator run over all gym days (balanced weekly volume).
        let gymDays = week.filter { if case .gym = $0.kind { true } else { false } }
        if !gymDays.isEmpty {
            var gym = request
            gym.disciplines = [.strength]
            gym.weekdays = gymDays.map(\.weekday)
            gym.equipment = request.equipment.subtracting(AvailableEquipment.cardioEquipment)
            if !request.disciplines.contains(.strength) || !request.split.suits(days: gymDays.count) { gym.split = .fullBody }
            let generated = PlanGenerator.strengthPlan(gym, userId: userId, library: library, usage: usage, now: now)
            for day in generated.days {
                var workout = day.workout
                if case .gym(let sport) = gymDays.first(where: { $0.weekday == day.weekday })?.kind, sport != .strength {
                    workout.title = "Kraft · \(workout.title)"
                }
                workout.discipline = .strength
                days.append(PlanDay(weekday: day.weekday, workout: workout))
            }
        }

        // Calisthenics days: bars, rings and bands only.
        let bodyweightDays = week.filter { $0.kind == .bodyweight }
        if !bodyweightDays.isEmpty {
            var bodyweight = request
            bodyweight.disciplines = [.strength]
            bodyweight.weekdays = bodyweightDays.map(\.weekday)
            bodyweight.equipment = AvailableEquipment.effective(request.equipment.intersection(AvailableEquipment.bodyweightTools))
            bodyweight.split = .automatic
            let generated = PlanGenerator.strengthPlan(bodyweight, userId: userId, library: library, usage: usage, now: now)
            for day in generated.days {
                var workout = day.workout
                workout.title = "Calisthenics · \(workout.title)"
                workout.discipline = .calisthenics
                days.append(PlanDay(weekday: day.weekday, workout: workout))
            }
        }

        // Sessions: runs in the order easy → intervals → tempo → long (the long run last).
        let context = SportSessionBuilder.Context(experience: request.experience, sessionMinutes: request.sessionMinutes,
                                                  equipment: request.equipment, easyPaceSecondsPerKm: request.easyPaceSecondsPerKm)
        var occurrences: [TrainingDiscipline: [Int]] = [:]
        for sport in TrainingDiscipline.allCases {
            let count = week.filter { $0.kind == .session(sport) }.count
            var order = Array(0..<count)
            if sport == .running, count >= 3 { order = order.filter { $0 != 2 } + [2] }
            occurrences[sport] = order
        }
        var seen: [TrainingDiscipline: Int] = [:]
        for entry in week {
            guard case .session(let sport) = entry.kind else { continue }
            let index = seen[sport, default: 0]
            seen[sport] = index + 1
            let occurrence = occurrences[sport]?[safe: index] ?? index
            days.append(PlanDay(weekday: entry.weekday,
                                workout: SportSessionBuilder.session(sport, occurrence: occurrence, context: context)))
        }

        return TrainingPlan(
            userId: userId,
            name: request.name,
            location: request.location,
            equipment: AvailableEquipment.allCases.filter(request.equipment.contains),
            sessionMinutes: request.sessionMinutes,
            subGoals: request.subGoals,
            preferredExerciseIds: request.preferredExerciseIds,
            days: days,
            split: request.split == .automatic ? nil : request.split,
            disciplines: request.disciplines,
            startsOn: now,
            createdAt: now
        )
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

import Foundation

/// Re-plans one week around what is possible – holiday with two gym visits and calisthenics,
/// a hotel room, little time – **without touching the goals**. Deterministic and explainable:
///
/// 1. What the adapted days would normally train (exercises, sets, effective sets per muscle).
/// 2. Every exercise gets a priority: heavy compounds and the user's focus muscles first,
///    strength goals push main lifts further up, core and small isolation work come last.
/// 3. In that order each exercise goes to the best open session: its own exercise where the
///    equipment allows it (keeps the progression), heavy lifts on gym days, the same muscle
///    spread over the week and not heavy on two days in a row. Otherwise a body-weight variant
///    of the same movement. No room left → dropped (lowest priority first).
/// 4. Focus muscles still below their usual volume get extra sets where a session has time.
public enum WeekPlanner {
    public struct Request: Sendable {
        public var plan: TrainingPlan
        /// The days being adapted (e.g. today … Sunday, or the whole next week).
        public var availability: [DayAvailability]
        /// Equipment on body-weight days (pull-up bar, dip bars).
        public var bodyweightEquipment: Set<AvailableEquipment>
        public var sessionMinutes: Int
        public var experience: ExperienceLevel
        public var goal: GoalPhase
        /// Goals of the user and the plan – they decide the priorities, they are never changed.
        public var subGoals: [SubGoal]
        public var injuries: [Injury]
        /// Weekdays already trained this week – their planned work is not planned again.
        public var completedWeekdays: Set<Int>

        public init(plan: TrainingPlan, availability: [DayAvailability], bodyweightEquipment: Set<AvailableEquipment> = [],
                    sessionMinutes: Int? = nil, experience: ExperienceLevel = .underOneYear, goal: GoalPhase = .maintenance,
                    subGoals: [SubGoal]? = nil, injuries: [Injury] = [], completedWeekdays: Set<Int> = []) {
            self.plan = plan
            self.availability = availability.sorted { $0.weekday < $1.weekday }
            self.bodyweightEquipment = bodyweightEquipment
            self.sessionMinutes = sessionMinutes ?? plan.sessionMinutes
            self.experience = experience
            self.goal = goal
            self.subGoals = subGoals ?? plan.subGoals
            self.injuries = injuries
            self.completedWeekdays = completedWeekdays
        }

        var editableWeekdays: Set<Int> { Set(availability.map(\.weekday)) }
    }

    /// An exercise that was replaced on a day (e.g. Bizepscurl → Klimmzug im Untergriff).
    public struct Swap: Hashable, Sendable {
        public var weekday: Int
        public var from: UUID
        public var to: UUID
    }

    /// An extra exercise for a focus muscle (e.g. pull-ups on the calisthenics day).
    public struct Extra: Hashable, Sendable {
        public var weekday: Int
        public var exerciseId: UUID
    }

    /// The movement that trains a muscle first.
    static let mainSlot: [MuscleGroup: PlanGenerator.Slot] = [
        .chest: PlanGenerator.horizontalPress, .back: PlanGenerator.verticalPull, .shoulders: PlanGenerator.verticalPress,
        .biceps: PlanGenerator.biceps, .triceps: PlanGenerator.triceps, .quads: PlanGenerator.squat,
        .hamstrings: PlanGenerator.hinge, .glutes: PlanGenerator.glutes, .calves: PlanGenerator.calves, .core: PlanGenerator.core,
    ]

    public struct Result: Sendable {
        /// The adapted training days (only days with a session).
        public var days: [PlanDay]
        /// Effective sets per muscle the adapted days would normally have trained.
        public var usualVolume: [MuscleGroup: Double]
        /// Effective sets per muscle of the adapted days.
        public var newVolume: [MuscleGroup: Double]
        public var focusMuscles: [MuscleGroup]
        public var swaps: [Swap]
        /// Extra blocks for focus muscles on days that had time left.
        public var extras: [Extra]
        /// Exercises that found no place (ids of the planned exercises).
        public var dropped: [UUID]
        /// Planned exercises that stay exactly as they are (same exercise, history continues).
        public var keptExercises: Int
        /// Heavy compound lifts that stay loaded (on days with the normal equipment).
        public var heavyLifts: [UUID]
        /// Short German explanations, most important first.
        public var notes: [String]

        /// Share of the usual volume for these muscles (capped per muscle at 100 %).
        public func coverage(of muscles: [MuscleGroup]) -> Double {
            let usual = muscles.reduce(0.0) { $0 + (usualVolume[$1] ?? 0) }
            guard usual > 0 else { return 1 }
            let kept = muscles.reduce(0.0) { $0 + min(newVolume[$1] ?? 0, usualVolume[$1] ?? 0) }
            return kept / usual
        }

        public var focusCoverage: Double { coverage(of: focusMuscles.isEmpty ? MuscleGroup.allCases : focusMuscles) }
    }

    public static let upperBody: [MuscleGroup] = [.chest, .back, .shoulders, .biceps, .triceps]
    public static let lowerBody: [MuscleGroup] = [.quads, .hamstrings, .glutes, .calves]

    /// Muscles the goals put first.
    public static func focusMuscles(for subGoals: [SubGoal]) -> [MuscleGroup] {
        var result: [MuscleGroup] = []
        func add(_ muscles: [MuscleGroup]) { for muscle in muscles where !result.contains(muscle) { result.append(muscle) } }
        if subGoals.contains(.upperBody) { add(upperBody) }
        if subGoals.contains(.legsGlutes) { add(lowerBody) }
        if subGoals.contains(.posture) { add([.back, .shoulders]) }
        if subGoals.contains(.coreStrength) { add([.core]) }
        return result
    }

    // MARK: Internals

    struct Demand {
        var planned: PlannedExercise
        var exercise: ExerciseDefinition
        var slot: PlanGenerator.Slot
        var weekday: Int
        var order: Int
        var isMain: Bool
        var priority: Double
    }

    struct Placed {
        var exercise: ExerciseDefinition
        var slot: PlanGenerator.Slot
        var sets: Int
        var reps: ClosedRange<Int>
        var origin: UUID
        var isMain: Bool
    }

    struct Session {
        var weekday: Int
        var setting: DaySetting
        var equipment: Set<AvailableEquipment>
        var budget: Int
        var cap: Int
        var items: [Placed] = []
        var usedSets: Int { items.reduce(0) { $0 + $1.sets } }
        func has(_ id: UUID) -> Bool { items.contains { $0.exercise.id == id } }
    }

    // MARK: Adapt

    public static func adapt(_ request: Request, library: [ExerciseDefinition] = ExerciseLibrary.exercises,
                             usage: [UUID: ExerciseUsage] = [:]) -> Result {
        let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let focus = focusMuscles(for: request.subGoals)
        let strength = request.subGoals.contains(.strength)
        let generatorRequest = PlanRequest(
            location: request.plan.location, equipment: Set(request.plan.equipment), weekdays: request.plan.weekdays,
            sessionMinutes: request.sessionMinutes, experience: request.experience, goal: request.goal,
            subGoals: request.subGoals, injuries: request.injuries, preferredExerciseIds: request.plan.preferredExerciseIds
        )

        // 1. What these days would normally train.
        var demand: [Demand] = []
        for day in request.plan.days where request.editableWeekdays.contains(day.weekday)
            && !request.completedWeekdays.contains(day.weekday) {
            var seenSlots = Set<String>()
            for (index, planned) in day.workout.exercises.enumerated() {
                guard let exercise = byId[planned.exerciseId] else { continue }
                let slot = PlanGenerator.slot(for: exercise)
                let isMain = slot.isMain && exercise.isCompound && !seenSlots.contains(slot.label)
                seenSlots.insert(slot.label)
                var priority = Double(planned.sets)
                if isMain { priority += 30 }
                if focus.contains(exercise.muscleGroup) { priority += 20 }
                if strength && isMain { priority += 10 }
                if exercise.isCompound { priority += 5 }
                if exercise.muscleGroup == .core { priority -= 5 }
                demand.append(Demand(planned: planned, exercise: exercise, slot: slot, weekday: day.weekday,
                                     order: index, isMain: isMain, priority: priority))
            }
        }
        let usualVolume = MuscleVolume.total(demand.map { ($0.exercise, $0.planned.sets) })

        // 2. The sessions of the adapted week.
        let budget = PlanGenerator.setBudget(minutes: request.sessionMinutes)
        let cap = PlanGenerator.exerciseCount(minutes: request.sessionMinutes) + 1
        // Runs, rides, Hyrox and mobility sessions stay on their day unless it became a rest day.
        let plannedSessions = request.plan.days.filter { $0.workout.isSession && request.editableWeekdays.contains($0.weekday) }
        let keptSessions = plannedSessions.filter { planned in
            request.availability.first { $0.weekday == planned.weekday }?.setting != .rest
        }
        let droppedSessions = plannedSessions.filter { session in !keptSessions.contains { $0.weekday == session.weekday } }
        let sessionWeekdays = Set(keptSessions.map(\.weekday))
        var sessions: [Session] = request.availability.filter { !sessionWeekdays.contains($0.weekday) }.compactMap { day in
            switch day.setting {
            case .rest: nil
            case .gym: Session(weekday: day.weekday, setting: .gym, equipment: Set(request.plan.equipment), budget: budget, cap: cap)
            case .bodyweight: Session(weekday: day.weekday, setting: .bodyweight, equipment: request.bodyweightEquipment,
                                      budget: budget, cap: cap)
            }
        }

        func usable(_ exercise: ExerciseDefinition, in session: Session) -> Bool {
            exercise.isSelectable && exercise.isAvailable(with: session.equipment)
                && !request.injuries.contains { $0.excludes(exercise) } && !session.has(exercise.id)
        }

        /// Same movement first, then the same primary muscle, then a compound that trains it secondarily.
        func substitute(for item: Demand, in session: Session) -> (exercise: ExerciseDefinition, tier: Int)? {
            candidate(slot: item.slot, muscle: item.exercise.muscleGroup, compound: item.exercise.isCompound, in: session)
        }

        func candidate(slot: PlanGenerator.Slot, muscle: MuscleGroup, compound: Bool,
                       in session: Session) -> (exercise: ExerciseDefinition, tier: Int)? {
            let candidates = library.filter { $0.isSystem && usable($0, in: session) }
            func substituteScore(_ exercise: ExerciseDefinition, index: Int) -> Double {
                var score = PlanGenerator.score(exercise, slot: slot, preferred: Set(request.plan.preferredExerciseIds),
                                                usage: usage, usedInPlan: [:], request: generatorRequest, index: index)
                // Strength on body weight: the harder variant (fewer reps possible) keeps it heavy.
                if strength && exercise.loadType == .bodyweight { score += Double(max(0, 20 - exercise.targetReps)) * 0.6 }
                if !strength && exercise.loadType == .bodyweight { score -= abs(Double(exercise.targetReps - 12)) * 0.2 }
                if exercise.isCompound == compound { score += 2 }
                return score
            }
            let tiers: [[ExerciseDefinition]] = [
                candidates.filter { exercise in
                    (exercise.conversionGroup.map(slot.groups.contains) ?? false)
                        || (slot.patterns.contains(exercise.movementPattern)
                            && (slot.muscles.isEmpty || slot.muscles.contains(exercise.muscleGroup)))
                },
                candidates.filter { $0.muscleGroup == muscle },
                candidates.filter { $0.isCompound && $0.secondaryMuscles.contains(muscle) },
            ]
            for (level, tier) in tiers.enumerated() where !tier.isEmpty {
                if let best = tier.enumerated().max(by: { lhs, rhs in
                    substituteScore(lhs.element, index: lhs.offset) < substituteScore(rhs.element, index: rhs.offset)
                })?.element {
                    return (best, level)
                }
            }
            return nil
        }

        // 3. Place by priority.
        var swaps: [Swap] = []
        var dropped: [UUID] = []
        var kept = 0
        let ordered = demand.sorted { lhs, rhs in
            lhs.priority != rhs.priority ? lhs.priority > rhs.priority
                : (lhs.weekday != rhs.weekday ? lhs.weekday < rhs.weekday : lhs.order < rhs.order)
        }
        for item in ordered {
            var best: (index: Int, exercise: ExerciseDefinition, original: Bool, score: Double)?
            for (index, session) in sessions.enumerated() {
                guard session.items.count < session.cap, session.usedSets + PlanGenerator.minimumSets <= session.budget else { continue }
                let original = usable(item.exercise, in: session)
                let replacement = original ? nil : substitute(for: item, in: session)
                guard let exercise = original ? item.exercise : replacement?.exercise else { continue }
                // Main lifts keep their exercise (progression, strength); smaller work may switch.
                var score = original ? (item.isMain ? 20.0 : 8) : -Double(replacement?.tier ?? 0) * 4
                // Focus muscles: as often as possible in the week (frequency beats one big day).
                if focus.contains(exercise.muscleGroup), !session.items.contains(where: { $0.exercise.muscleGroup == exercise.muscleGroup }) {
                    score += 12
                }
                if item.isMain && session.setting == .gym { score += 10 }
                if item.isMain && strength && session.setting != .gym { score -= 6 }
                score -= Double(session.items.filter { $0.exercise.muscleGroup == exercise.muscleGroup }.count) * 4
                if session.items.contains(where: { $0.slot.label == item.slot.label }) { score -= 10 }
                // Recovery: heavy work for the same muscle on the day before or after.
                if item.isMain, sessions.contains(where: { other in
                    abs(other.weekday - session.weekday) == 1
                        && other.items.contains { $0.isMain && $0.exercise.muscleGroup == exercise.muscleGroup }
                }) { score -= 8 }
                if session.weekday == item.weekday { score += 2 }
                score += Double(session.budget - session.usedSets) * 0.5
                if best == nil || score > best!.score { best = (index, exercise, original, score) }
            }
            guard let best else {
                dropped.append(item.exercise.id)
                continue
            }
            let session = sessions[best.index]
            let sets = max(PlanGenerator.minimumSets, min(item.planned.sets, session.budget - session.usedSets))
            let reps = best.original
                ? item.planned.repMin...max(item.planned.repMin, item.planned.repMax)
                : PlanGenerator.repRange(for: best.exercise, slot: item.slot, request: generatorRequest)
            sessions[best.index].items.append(Placed(exercise: best.exercise, slot: item.slot, sets: sets, reps: reps,
                                                     origin: item.exercise.id, isMain: item.isMain))
            if best.original { kept += 1 } else { swaps.append(Swap(weekday: session.weekday, from: item.exercise.id, to: best.exercise.id)) }
        }

        // 4. Focus muscles below their usual volume: one more set per pass where time allows.
        let topUp = focus.isEmpty ? MuscleVolume.majorMuscles : focus
        for _ in 0..<40 {
            let volume = MuscleVolume.total(sessions.flatMap { $0.items.map { ($0.exercise, $0.sets) } })
            guard let muscle = topUp.first(where: { (volume[$0] ?? 0) + 0.5 < (usualVolume[$0] ?? 0) }) else { break }
            var added = false
            for index in sessions.indices where sessions[index].usedSets < sessions[index].budget {
                if let item = sessions[index].items.firstIndex(where: {
                    $0.exercise.muscleGroup == muscle && $0.sets < PlanGenerator.maximumSets
                }) {
                    sessions[index].items[item].sets += 1
                    added = true
                    break
                }
            }
            if !added { break }
        }

        // 5. Frequency for the focus: a session with time left gets a short block for a focus muscle
        //    it does not train yet (pull-ups on the calisthenics day) – never above the weekly target.
        var extras: [Extra] = []
        let target = MuscleVolume.weeklyTarget(for: request.experience, phase: request.goal)
        for index in sessions.indices {
            for muscle in focus {
                let session = sessions[index]
                guard session.items.count < session.cap, session.usedSets + PlanGenerator.minimumSets <= session.budget,
                      !session.items.contains(where: { $0.exercise.muscleGroup == muscle }),
                      let slot = Self.mainSlot[muscle] else { continue }
                let volume = MuscleVolume.total(sessions.flatMap { $0.items.map { ($0.exercise, $0.sets) } })
                let sets = min(3, session.budget - session.usedSets)
                guard (volume[muscle] ?? 0) + Double(sets) <= target.upperBound,
                      let found = candidate(slot: slot, muscle: muscle, compound: slot.isMain, in: session), found.tier == 0 else { continue }
                sessions[index].items.append(Placed(exercise: found.exercise, slot: slot, sets: sets,
                                                    reps: PlanGenerator.repRange(for: found.exercise, slot: slot, request: generatorRequest),
                                                    origin: found.exercise.id, isMain: false))
                extras.append(Extra(weekday: session.weekday, exerciseId: found.exercise.id))
            }
        }

        // Days: ordered like the generator (heavy compounds first), titled by what they train.
        let strengthDays: [PlanDay] = sessions.filter { !$0.items.isEmpty }.map { session in
            let items = PlanGenerator.ordered(session.items.map {
                PlanGenerator.Item(exercise: $0.exercise, slot: $0.slot, sets: $0.sets, reps: $0.reps, isFirstOfSlot: $0.isMain)
            })
            let named = Self.title(for: session.items.map(\.exercise), setting: session.setting, location: request.plan.location)
            return PlanDay(weekday: session.weekday, workout: PlannedWorkout(
                title: named.0, focus: named.1,
                exercises: items.map { PlannedExercise(exerciseId: $0.exercise.id, sets: $0.sets, repMin: $0.reps.lowerBound,
                                                       repMax: $0.reps.upperBound,
                                                       restSeconds: PlanGenerator.restSeconds(for: $0, request: generatorRequest)) }
            ))
        }
        let days = (strengthDays + keptSessions).sorted { $0.weekday < $1.weekday }
        let newVolume = MuscleVolume.total(sessions.flatMap { $0.items.map { ($0.exercise, $0.sets) } })
        let heavy = sessions.filter { $0.setting == .gym }.flatMap { $0.items.filter { $0.isMain && $0.exercise.loadType != .bodyweight } }
            .map(\.exercise.id)

        var result = Result(days: days, usualVolume: usualVolume, newVolume: newVolume, focusMuscles: focus, swaps: swaps,
                            extras: extras, dropped: dropped, keptExercises: kept, heavyLifts: heavy, notes: [])
        result.notes = notes(for: result, request: request, byId: byId, sessions: sessions)
            + droppedSessions.map { "\($0.workout.title) am \(PlanDay.longName($0.weekday)) fällt diese Woche aus." }
        return result
    }

    /// The complete week to store: days before the adapted range keep the normal plan.
    public static func week(_ request: Request, result: Result, weekOf date: Date, reason: WeekReason?,
                            now: Date = .now, calendar: Calendar = .current) -> WeekOverride {
        let untouched = request.plan.days.filter { !request.editableWeekdays.contains($0.weekday) }
        return WeekOverride(weekStart: TrainingPlan.weekStart(of: date, calendar: calendar), reason: reason,
                            availability: request.availability,
                            bodyweightEquipment: AvailableEquipment.allCases.filter(request.bodyweightEquipment.contains),
                            sessionMinutes: request.sessionMinutes, days: untouched + result.days, createdAt: now)
    }

    static func title(for exercises: [ExerciseDefinition], setting: DaySetting, location: TrainingLocation) -> (String, WorkoutFocus) {
        let muscles = exercises.map(\.muscleGroup).filter { $0 != .core }
        let upper = muscles.filter(upperBody.contains).count
        let lower = muscles.filter(lowerBody.contains).count
        let (name, focus): (String, WorkoutFocus) = lower == 0 && upper > 0 ? ("Oberkörper", .upper)
            : (upper == 0 && lower > 0 ? ("Beine & Po", .legs) : ("Ganzkörper", .fullBody))
        switch setting {
        case .bodyweight: return ("Calisthenics · \(name)", focus)
        case .gym: return (location == .gym ? "\(name) · Gym" : name, focus)
        case .rest: return (name, focus)
        }
    }

    static func notes(for result: Result, request: Request, byId: [UUID: ExerciseDefinition], sessions: [Session]) -> [String] {
        func names(_ ids: [UUID], limit: Int = 3) -> String {
            var seen = Set<UUID>()
            let titles = ids.filter { seen.insert($0).inserted }.compactMap { byId[$0]?.title }
            return (titles.prefix(limit) + (titles.count > limit ? ["…"] : [])).joined(separator: ", ")
        }
        func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }
        let strength = request.subGoals.contains(.strength)
        var notes: [String] = []

        if !result.heavyLifts.isEmpty {
            notes.append(strength
                ? "Schwere Grundübungen bleiben an deinen Gym-Tagen: \(names(result.heavyLifts)) – so baust du weiter Kraft auf."
                : "Die Grundübungen bleiben im Plan: \(names(result.heavyLifts)).")
        }
        if !result.swaps.isEmpty {
            let first = result.swaps[0]
            let example = [byId[first.from]?.title, byId[first.to]?.title].compactMap { $0 }.joined(separator: " → ")
            notes.append("\(result.swaps.count) \(result.swaps.count == 1 ? "Übung" : "Übungen") durch gleiche Bewegungen ersetzt (z. B. \(example)).")
        }
        let upper = result.coverage(of: upperBody)
        let lower = result.coverage(of: lowerBody)
        let usualUpper = upperBody.reduce(0.0) { $0 + (result.usualVolume[$1] ?? 0) }
        let usualLower = lowerBody.reduce(0.0) { $0 + (result.usualVolume[$1] ?? 0) }
        if usualUpper > 0 && usualLower > 0 {
            notes.append("Oberkörper \(percent(upper)) · Beine \(percent(lower)) deines üblichen Wochenvolumens.")
        }
        let weakest = [(upper, "Oberkörper", usualUpper), (lower, "Beine", usualLower)].filter { $0.2 > 0 }.min { $0.0 < $1.0 }
        if let weakest, weakest.0 < 0.7, weakest.0 > 0 {
            notes.append("Weniger für \(weakest.1) ist für eine Woche kein Problem: Zum Halten reicht etwa ein Drittel des Volumens.")
        }
        if !result.extras.isEmpty {
            let list = result.extras.prefix(3).compactMap { extra in
                byId[extra.exerciseId].map { "\($0.title) (\(PlanDay.shortName(extra.weekday)))" }
            }
            notes.append("Extra für deinen Fokus, weil Zeit übrig ist: \(list.joined(separator: ", ")).")
        }
        if !result.dropped.isEmpty {
            notes.append("Diese Woche ohne: \(names(result.dropped, limit: 4)).")
        }
        if strength && sessions.contains(where: { $0.setting == .bodyweight && !$0.items.isEmpty }) {
            notes.append("Körpergewicht & Kraft: die schwerere Variante wählen und 3 Sekunden ablassen – so bleibt es fordernd.")
        }
        return notes
    }
}

// MARK: - Understanding the wish ("Urlaub: nur 2× Gym, sonst Calisthenics")

/// What the user said about the week – parsed on the device, deterministic.
public struct WeekWish: Hashable, Sendable {
    public var reason: WeekReason?
    public var nextWeek = false
    public var gymSessions: Int?
    public var bodyweightSessions: Int?
    public var totalSessions: Int?
    /// "sonst Calisthenics": the remaining training days become body-weight days.
    public var bodyweightFillsRest = false
    /// Nothing but body weight (no gym at all).
    public var onlyBodyweight = false
    public var mentionsBodyweight = false
    public var explicitDays: [DayAvailability] = []
    public var equipment: Set<AvailableEquipment> = []
    public var sessionMinutes: Int?

    public init() {}

    public var isEmpty: Bool { labels.isEmpty }

    /// Recognised pieces as short chips ("Urlaub", "2× Gym", "Klimmzugstange").
    public var labels: [String] {
        var result: [String] = []
        if let reason { result.append(reason.displayName) }
        if nextWeek { result.append("Nächste Woche") }
        if let gymSessions { result.append("\(gymSessions)× Gym") }
        if let bodyweightSessions { result.append("\(bodyweightSessions)× Körpergewicht") }
        else if bodyweightFillsRest { result.append("Sonst Körpergewicht") }
        else if onlyBodyweight { result.append("Nur Körpergewicht") }
        else if mentionsBodyweight { result.append("Calisthenics") }
        if let totalSessions { result.append("\(totalSessions) Einheiten") }
        for day in explicitDays { result.append("\(PlanDay.shortName(day.weekday)): \(day.setting.displayName)") }
        if equipment.contains(.pullUpBar) { result.append("Klimmzugstange") }
        if equipment.contains(.dipBars) { result.append("Dip-Barren") }
        if let sessionMinutes { result.append("\(sessionMinutes) min") }
        return result
    }

    /// Turns the wish into a setting per day. Without numbers the normal plan days are kept
    /// (as body-weight days when only body weight is possible).
    public func availability(planWeekdays: [Int], editable: [Int]) -> [DayAvailability] {
        let editable = editable.sorted()
        let planned = planWeekdays.filter(editable.contains)
        var settings: [Int: DaySetting] = [:]
        for day in editable { settings[day] = planned.contains(day) ? (onlyBodyweight ? DaySetting.bodyweight : .gym) : .rest }

        if gymSessions != nil || bodyweightSessions != nil || totalSessions != nil {
            let gym = onlyBodyweight ? 0 : gymSessions
            let total = totalSessions ?? max(planned.count, (gym ?? 0) + (bodyweightSessions ?? 0))
            // "sonst Calisthenics" means at least one body-weight day, even when few days are left.
            let fill = bodyweightFillsRest || mentionsBodyweight || onlyBodyweight
            let bodyweight = bodyweightSessions ?? (fill ? max(bodyweightFillsRest ? 1 : 0, total - (gym ?? 0)) : 0)
            let gymCount = min(gym ?? max(0, total - bodyweight), editable.count)
            let count = min(gymCount + bodyweight, editable.count)
            let chosen = Self.choose(count, from: editable, preferring: planned)
            // Gym on the usual plan days first (that is when the user normally goes), spread out.
            let usual = chosen.filter(planned.contains)
            let gymDays = Set(usual.count >= gymCount
                ? Self.spread(gymCount, in: usual)
                : usual + Self.spread(gymCount - usual.count, in: chosen.filter { !usual.contains($0) }))
            for day in editable {
                settings[day] = chosen.contains(day) ? (gymDays.contains(day) ? .gym : .bodyweight) : .rest
            }
        }
        for day in explicitDays where settings[day.weekday] != nil { settings[day.weekday] = day.setting }
        return editable.map { DayAvailability(weekday: $0, setting: settings[$0] ?? .rest) }
    }

    /// `count` days, the plan's own days first, extra days as far from the others as possible.
    static func choose(_ count: Int, from days: [Int], preferring planned: [Int]) -> [Int] {
        guard count > 0 else { return [] }
        if planned.count >= count { return spread(count, in: planned) }
        var chosen = planned
        while chosen.count < count, let next = days.filter({ !chosen.contains($0) }).max(by: { lhs, rhs in
            let left = chosen.map { abs($0 - lhs) }.min() ?? 7
            let right = chosen.map { abs($0 - rhs) }.min() ?? 7
            return left != right ? left < right : lhs > rhs
        }) {
            chosen.append(next)
        }
        return chosen.sorted()
    }

    /// `count` evenly spread entries (first and last included).
    static func spread(_ count: Int, in days: [Int]) -> [Int] {
        guard count > 0, !days.isEmpty else { return [] }
        if count >= days.count { return days }
        if count == 1 { return [days[0]] }
        return (0..<count).map { days[Int((Double($0) * Double(days.count - 1) / Double(count - 1)).rounded())] }
    }
}

public enum WeekWishParser {
    static let weekdayNames = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"]
    static let bodyweightWords = ["calisthenics", "kalisthenics", "körpergewicht", "koerpergewicht", "bodyweight", "eigengewicht",
                                  "ohne geräte", "ohne gerät", "ohne hanteln", "hotelzimmer", "hotel", "liegestütz", "outdoor"]
    static let gymWords = ["gym", "fitnessstudio", "studio", "hanteln", "geräte"]
    static let restWords = ["pause", "frei", "kein training", "ruhetag", "ruhe", "nicht trainieren", "keine zeit"]
    static let count = "(\\d|ein|einmal|zwei|drei|vier|fünf|sechs|sieben)"

    public static func parse(_ raw: String) -> WeekWish {
        let text = OnboardingTextParser.normalize(raw)
            .replacingOccurrences(of: "einmal", with: "1 mal").replacingOccurrences(of: "zweimal", with: "2 mal")
            .replacingOccurrences(of: "dreimal", with: "3 mal").replacingOccurrences(of: "viermal", with: "4 mal")
            .replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: "fuer", with: "für")
        var wish = WeekWish()

        if text.contains("urlaub") || text.contains("ferien") { wish.reason = .vacation }
        else if ["dienstreise", "geschäftsreise", "reise", "unterwegs", "verreist"].contains(where: text.contains) { wish.reason = .travel }
        else if ["wenig zeit", "keine zeit", "stress", "prüfung", "viel arbeit", "kaum zeit"].contains(where: text.contains) { wish.reason = .busy }
        wish.nextWeek = ["nächste woche", "naechste woche", "kommende woche", "nächster woche"].contains(where: text.contains)

        wish.mentionsBodyweight = bodyweightWords.contains(where: text.contains)
        let noGymPhrases = ["kein gym", "ohne gym", "kein fitnessstudio", "kein studio", "keine hanteln", "keine geräte"]
        let noGym = noGymPhrases.contains(where: text.contains)
        // "ohne Geräte" / "kein Gym" must not count as a gym mention.
        let gymText = (bodyweightWords + noGymPhrases).reduce(text) { $0.replacingOccurrences(of: $1, with: " ") }
        let mentionsGym = gymWords.contains(where: gymText.contains)
        wish.onlyBodyweight = (wish.mentionsBodyweight || noGym) && !mentionsGym
        wish.bodyweightFillsRest = wish.mentionsBodyweight && mentionsGym
            && ["sonst", "ansonsten", "restlichen", "rest der", "übrigen", "dazu"].contains(where: text.contains)

        func number(_ token: Substring) -> Int? { OnboardingTextParser.number(token) ?? (token == "einmal" ? 1 : nil) }
        let separator = "\\s*(?:mal|x)\\s*(?:die woche|pro woche|in der woche|diese woche)?\\s*(?:ins|in das|ins|zum|im|in)?\\s*"
        if let match = try? Regex("\(count)\(separator)(?:gym|fitnessstudio|studio)").firstMatch(in: text),
           let value = match.output[1].substring.flatMap(number) {
            wish.gymSessions = min(7, value)
        } else if let match = try? Regex("(?:gym|fitnessstudio|studio)\\D{0,12}?\(count)\\s*(?:mal|x)").firstMatch(in: text),
                  let value = match.output[1].substring.flatMap(number) {
            wish.gymSessions = min(7, value)
        }
        if let match = try? Regex("\(count)\(separator)(?:calisthenics|körpergewicht|bodyweight|eigengewicht|outdoor|zuhause)").firstMatch(in: text),
           let value = match.output[1].substring.flatMap(number) {
            wish.bodyweightSessions = min(7, value)
        }
        if let match = try? Regex("\(count)\\s*(?:mal|x|einheiten|trainings|tage)\\s*(?:trainieren|training|einheiten|insgesamt)").firstMatch(in: text),
           let value = match.output[1].substring.flatMap(number), wish.gymSessions != value {
            wish.totalSessions = min(7, value)
        }
        if let match = text.firstMatch(of: /(\d{2,3})\s*(?:min|minuten)/), let value = Int(match.1), (15...180).contains(value) {
            wish.sessionMinutes = value
        }

        if ["klimmzugstange", "stange", "reck", "ringe", "park", "spielplatz"].contains(where: text.contains) { wish.equipment.insert(.pullUpBar) }
        if ["barren", "dip", "park"].contains(where: text.contains) { wish.equipment.insert(.dipBars) }

        // "Montag und Donnerstag Gym, Samstag Calisthenics, Mittwoch frei"
        let clauses = text.split(whereSeparator: { ",.;".contains($0) })
            .flatMap { $0.components(separatedBy: " sonst ") }
            .flatMap { $0.components(separatedBy: " aber ") }
        for rawClause in clauses {
            let days = weekdayNames.enumerated().filter { rawClause.contains($0.element) }.map { $0.offset + 1 }
            guard !days.isEmpty else { continue }
            // Without the day names ("freitag" contains "frei").
            let clause = weekdayNames.reduce(String(rawClause)) { $0.replacingOccurrences(of: $1, with: " ") }
            let setting: DaySetting? = restWords.contains(where: clause.contains) ? .rest
                : (bodyweightWords.contains(where: clause.contains) ? .bodyweight
                    : (gymWords.contains(where: clause.contains) || clause.contains("training") || clause.contains("trainier") ? .gym : nil))
            guard let setting else { continue }
            for day in days where !wish.explicitDays.contains(where: { $0.weekday == day }) {
                wish.explicitDays.append(DayAvailability(weekday: day, setting: setting))
            }
        }
        wish.explicitDays.sort { $0.weekday < $1.weekday }
        return wish
    }
}

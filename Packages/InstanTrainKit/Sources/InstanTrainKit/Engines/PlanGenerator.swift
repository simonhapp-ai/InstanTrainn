import Foundation

/// Everything the onboarding / plan setup collects to build a plan.
public struct PlanRequest: Hashable, Sendable {
    public var name: String
    public var location: TrainingLocation
    public var equipment: Set<AvailableEquipment>
    /// 1 = Monday … 7 = Sunday.
    public var weekdays: [Int]
    public var sessionMinutes: Int
    public var experience: ExperienceLevel
    public var goal: GoalPhase
    public var subGoals: [SubGoal]
    public var injuries: [Injury]
    public var preferredExerciseIds: [UUID]
    /// How the week is divided; `.automatic` picks the best fit for the number of days.
    public var split: PlanSplit
    /// Rest after every set in seconds (nil = fitting the exercise: heavy compounds longer).
    public var restSeconds: Int?
    /// What the user trains, most important first (strength, running, Hyrox …).
    public var disciplines: [TrainingDiscipline]
    /// Easy running pace from the endurance profile (seconds per km) for pace hints.
    public var easyPaceSecondsPerKm: Int?
    /// Volume style (default) or few sets to failure.
    public var style: TrainingStyle = .volume

    public init(
        name: String? = nil, location: TrainingLocation, equipment: Set<AvailableEquipment>, weekdays: [Int],
        sessionMinutes: Int, experience: ExperienceLevel, goal: GoalPhase, subGoals: [SubGoal] = [],
        injuries: [Injury] = [], preferredExerciseIds: [UUID] = [], split: PlanSplit = .automatic,
        restSeconds: Int? = nil, disciplines: [TrainingDiscipline] = [.strength], easyPaceSecondsPerKm: Int? = nil
    ) {
        var sports: [TrainingDiscipline] = []
        for sport in disciplines where !sports.contains(sport) { sports.append(sport) }
        self.disciplines = sports.isEmpty ? [.strength] : sports
        self.easyPaceSecondsPerKm = easyPaceSecondsPerKm
        self.name = name ?? Self.defaultName(sports: self.disciplines, location: location)
        self.location = location
        self.equipment = equipment
        self.weekdays = Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
        self.sessionMinutes = sessionMinutes
        self.experience = experience
        self.goal = goal
        self.subGoals = subGoals
        self.injuries = injuries
        self.preferredExerciseIds = preferredExerciseIds
        self.split = split
        self.restSeconds = restSeconds
    }

    public func with(style: TrainingStyle) -> PlanRequest {
        var copy = self
        copy.style = style
        return copy
    }

    /// Only weight training (the classic plan without sport sessions).
    public var isStrengthOnly: Bool { disciplines == [.strength] }

    static func defaultName(sports: [TrainingDiscipline], location: TrainingLocation) -> String {
        guard sports.count == 1, let sport = sports.first else { return "Mein Trainingsplan" }
        switch sport {
        case .strength: return "Mein \(location.displayName)-Plan"
        case .calisthenics: return "Mein Calisthenics-Plan"
        case .running: return "Mein Laufplan"
        case .hyrox: return "Mein Hyrox-Plan"
        case .endurance: return "Mein Ausdauerplan"
        case .mobility: return "Mein Mobility-Plan"
        case .teamSport: return "Mein Athletikplan"
        }
    }
}

/// Deterministic plan generator – no AI. Picks a split from the number of days,
/// fills each day with slots (movement families), chooses exercises that fit the
/// equipment, limitations, preferences and history, then balances the week:
///
/// - Split: 1–3 days full body · 4 days upper/lower · 5 days upper/lower + push/pull/legs ·
///   6 days push/pull/legs twice – or the user's own choice (`PlanSplit`, e.g. the Arnold split
///   chest & back · shoulders & arms · legs) when it suits the number of days.
/// - Volume: effective weekly sets per muscle (`MuscleVolume`) inside the experience
///   target (≈ 6–10 for beginners up to 12–16 for advanced lifters). Sets above the cap are
///   removed from isolation work first (no junk volume); major muscles below the floor get
///   an extra set where the session has time.
/// - Order: heavy compounds first, then other compounds, isolation, core last.
public enum PlanGenerator {
    /// A slot accepts exercises from these conversion groups / movement patterns.
    struct Slot {
        var label: String
        var groups: [String]
        var patterns: [MovementPattern]
        var muscles: [MuscleGroup]
        var isMain: Bool = false
    }

    enum DayKind {
        case fullBody(Int), push, pull, legs, upper(Int), lower(Int), chestBack, shouldersArms

        var title: String {
            switch self {
            case .fullBody(let variant): "Ganzkörper \(["A", "B", "C"][variant % 3])"
            case .push: "Push – Drücken"
            case .pull: "Pull – Ziehen"
            case .legs: "Beine"
            case .upper(let variant): "Oberkörper \(["A", "B"][variant % 2])"
            case .lower(let variant): "Unterkörper \(["A", "B"][variant % 2])"
            case .chestBack: "Brust & Rücken"
            case .shouldersArms: "Schultern & Arme"
            }
        }

        var focus: WorkoutFocus {
            switch self {
            case .fullBody: .fullBody
            case .push: .push
            case .pull: .pull
            case .legs: .legs
            case .upper, .chestBack, .shouldersArms: .upper
            case .lower: .lower
            }
        }
    }

    // MARK: Slots per day

    static let horizontalPress = Slot(label: "Brust drücken", groups: ["horizontal_press"], patterns: [.horizontalPush], muscles: [.chest], isMain: true)
    static let inclinePress = Slot(label: "Schrägbank", groups: ["incline_press"], patterns: [.inclinePush], muscles: [.chest])
    static let verticalPress = Slot(label: "Schulter drücken", groups: ["vertical_press"], patterns: [.verticalPush], muscles: [.shoulders], isMain: true)
    static let verticalPull = Slot(label: "Vertikal ziehen", groups: ["vertical_pull"], patterns: [.verticalPull], muscles: [.back], isMain: true)
    static let row = Slot(label: "Rudern", groups: ["horizontal_row"], patterns: [.horizontalPull], muscles: [.back], isMain: true)
    static let squat = Slot(label: "Kniebeuge-Muster", groups: ["squat"], patterns: [.squat], muscles: [.quads], isMain: true)
    static let hinge = Slot(label: "Hüftbeuge", groups: ["hinge"], patterns: [.hinge], muscles: [.hamstrings], isMain: true)
    static let lunge = Slot(label: "Einbeinig", groups: ["lunge"], patterns: [.lunge], muscles: [.quads])
    static let glutes = Slot(label: "Po", groups: ["hip_thrust"], patterns: [.hipExtension], muscles: [.glutes])
    static let legCurl = Slot(label: "Beinbeuger", groups: ["leg_curl"], patterns: [.kneeFlexion], muscles: [.hamstrings])
    static let legExtension = Slot(label: "Beinstrecker", groups: ["leg_extension"], patterns: [.kneeExtension], muscles: [.quads])
    static let calves = Slot(label: "Waden", groups: ["calf_raise"], patterns: [.calfRaise], muscles: [.calves])
    static let chestFly = Slot(label: "Brust isoliert", groups: ["chest_fly"], patterns: [.chestFly], muscles: [.chest])
    static let lateralRaise = Slot(label: "Seitliche Schulter", groups: ["lateral_raise"], patterns: [.shoulderAbduction], muscles: [.shoulders])
    static let rearDelt = Slot(label: "Hintere Schulter", groups: ["rear_delt"], patterns: [.rearDeltFly], muscles: [.shoulders])
    static let biceps = Slot(label: "Bizeps", groups: ["curl"], patterns: [.elbowFlexion], muscles: [.biceps])
    static let triceps = Slot(label: "Trizeps", groups: ["triceps_extension"], patterns: [.elbowExtension], muscles: [.triceps])
    static let core = Slot(label: "Core", groups: ["core_flexion"], patterns: [.coreFlexion, .antiExtension], muscles: [.core])

    static func slots(for kind: DayKind) -> [Slot] {
        switch kind {
        case .fullBody(let variant):
            switch variant % 3 {
            case 0: return [squat, horizontalPress, row, hinge, lateralRaise, biceps, core]
            case 1: return [hinge, verticalPress, verticalPull, lunge, chestFly, triceps, core]
            default: return [squat, inclinePress, row, glutes, legCurl, rearDelt, core]
            }
        case .push: return [horizontalPress, verticalPress, inclinePress, lateralRaise, triceps, chestFly, core]
        case .pull: return [verticalPull, row, row, rearDelt, biceps, core]
        case .legs: return [squat, hinge, lunge, legCurl, calves, glutes, core]
        case .upper(let variant):
            return variant % 2 == 0
                ? [horizontalPress, row, verticalPull, verticalPress, chestFly, biceps, triceps]
                : [inclinePress, verticalPull, row, lateralRaise, triceps, biceps, rearDelt]
        case .lower(let variant):
            return variant % 2 == 0
                ? [squat, hinge, lunge, legCurl, calves, core, legExtension]
                : [hinge, squat, glutes, legExtension, calves, core, legCurl]
        case .chestBack: return [horizontalPress, verticalPull, inclinePress, row, chestFly, core]
        case .shouldersArms: return [verticalPress, lateralRaise, biceps, triceps, rearDelt, biceps, triceps]
        }
    }

    /// Every slot the generator knows – used to find the movement family of any exercise.
    static let allSlots: [Slot] = [
        horizontalPress, inclinePress, verticalPress, verticalPull, row, squat, hinge, lunge, glutes, legCurl,
        legExtension, calves, chestFly, lateralRaise, rearDelt, biceps, triceps, core,
    ]

    /// The slot an exercise fills (conversion group first, then pattern + muscle, then pattern).
    static func slot(for exercise: ExerciseDefinition) -> Slot {
        if let group = exercise.conversionGroup, let slot = allSlots.first(where: { $0.groups.contains(group) }) { return slot }
        if let slot = allSlots.first(where: { $0.patterns.contains(exercise.movementPattern) && $0.muscles.contains(exercise.muscleGroup) }) {
            return slot
        }
        if let slot = allSlots.first(where: { $0.patterns.contains(exercise.movementPattern) }) { return slot }
        return Slot(label: exercise.name, groups: [], patterns: [exercise.movementPattern], muscles: [exercise.muscleGroup])
    }

    static func split(days: Int, experience: ExperienceLevel, preference: PlanSplit = .automatic) -> [DayKind] {
        let count = max(1, min(days, 6))
        if preference != .automatic, preference.suits(days: count) {
            let cycle: [DayKind] = switch preference {
            case .fullBody: [.fullBody(0), .fullBody(1), .fullBody(2)]
            case .upperLower: [.upper(0), .lower(0), .upper(1), .lower(1)]
            case .pushPullLegs: [.push, .pull, .legs]
            case .arnold: [.chestBack, .shouldersArms, .legs]
            case .automatic: []
            }
            return (0..<count).map { cycle[$0 % cycle.count] }
        }
        switch days {
        case ...1: return [.fullBody(0)]
        case 2: return [.fullBody(0), .fullBody(1)]
        // Full body 3× trains every muscle 3× a week – the best fit at every level.
        case 3: return [.fullBody(0), .fullBody(1), .fullBody(2)]
        case 4: return [.upper(0), .lower(0), .upper(1), .lower(1)]
        case 5: return [.upper(0), .lower(0), .push, .pull, .legs]
        default: return [.push, .pull, .legs, .push, .pull, .legs]
        }
    }

    /// Hard sets that fit into a session (≈ 3,5 min per set incl. rest and changing over).
    static func setBudget(minutes: Int) -> Int { max(10, minutes / 3) }

    static func exerciseCount(minutes: Int) -> Int {
        switch minutes {
        case ..<35: 4
        case ..<50: 5
        case ..<65: 6
        default: 7
        }
    }

    // MARK: Generate

    /// The plan for the request: weight training only, or a week that mixes the chosen sports.
    public static func generate(
        _ request: PlanRequest,
        userId: UUID,
        library: [ExerciseDefinition] = ExerciseLibrary.exercises,
        usage: [UUID: ExerciseUsage] = [:],
        now: Date = .now
    ) -> TrainingPlan {
        if request.isStrengthOnly {
            return strengthPlan(request, userId: userId, library: library, usage: usage, now: now)
        }
        return SportWeekBuilder.plan(request, userId: userId, library: library, usage: usage, now: now)
    }

    /// The weight-training plan (full body, upper/lower, PPL, Arnold …).
    static func strengthPlan(
        _ request: PlanRequest,
        userId: UUID,
        library: [ExerciseDefinition] = ExerciseLibrary.exercises,
        usage: [UUID: ExerciseUsage] = [:],
        now: Date = .now
    ) -> TrainingPlan {
        let weekdays = request.weekdays.isEmpty ? [1, 3, 5] : Array(request.weekdays.prefix(6))
        let kinds = split(days: weekdays.count, experience: request.experience, preference: request.split)
        let available = library.filter { exercise in
            exercise.isSelectable && exercise.isAvailable(with: request.equipment)
                && !request.injuries.contains { $0.excludes(exercise) }
        }
        let count = exerciseCount(minutes: request.sessionMinutes)
        var usedInPlan: [UUID: Int] = [:]

        var week: [[Item]] = kinds.prefix(weekdays.count).map { kind in
            var slots = slots(for: kind)
            slots = adjust(slots, for: request.subGoals, kind: kind)
            var chosen: [Item] = []
            var usedToday = Set<UUID>()
            for slot in slots where chosen.count < count {
                guard let exercise = pick(slot, from: available, request: request, usage: usage,
                                          usedToday: usedToday, usedInPlan: usedInPlan) else { continue }
                usedToday.insert(exercise.id)
                usedInPlan[exercise.id, default: 0] += 1
                let firstOfSlot = !chosen.contains { $0.slot.label == slot.label }
                chosen.append(Item(exercise: exercise, slot: slot, sets: sets(for: slot, request: request),
                                   reps: repRange(for: exercise, slot: slot, request: request), isFirstOfSlot: firstOfSlot))
            }
            return chosen
        }
        balance(&week, request: request)

        let days = zip(weekdays, zip(kinds, week)).map { weekday, pair -> PlanDay in
            let exercises = ordered(pair.1).map {
                PlannedExercise(exerciseId: $0.exercise.id, sets: $0.sets, repMin: $0.reps.lowerBound, repMax: $0.reps.upperBound,
                                restSeconds: restSeconds(for: $0, request: request),
                                toFailure: request.style == .fewToFailure && $0.exercise.usesWeight ? true : nil)
            }
            return PlanDay(weekday: weekday, workout: PlannedWorkout(title: pair.0.title, focus: pair.0.focus, exercises: exercises))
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
            disciplines: request.isStrengthOnly ? nil : request.disciplines,
            startsOn: now,
            createdAt: now
        )
    }

    struct Item {
        var exercise: ExerciseDefinition
        var slot: Slot
        var sets: Int
        var reps: ClosedRange<Int>
        /// The second row on a pull day is extra volume, not a main lift.
        var isFirstOfSlot = true

        var isMainCompound: Bool { slot.isMain && exercise.isCompound && isFirstOfSlot }
        /// 0 heavy compound · 1 other compound · 2 isolation · 3 core.
        var orderRank: Int {
            if exercise.muscleGroup == .core { return 3 }
            if isMainCompound { return 0 }
            return exercise.isCompound ? 1 : 2
        }
    }

    static let minimumSets = 2
    static let maximumSets = 4

    /// Heavy compounds first (fresh, best technique), isolation after, core last.
    static func ordered(_ items: [Item]) -> [Item] {
        items.enumerated().sorted { lhs, rhs in
            lhs.element.orderRank != rhs.element.orderRank
                ? lhs.element.orderRank < rhs.element.orderRank : lhs.offset < rhs.offset
        }.map(\.element)
    }

    static func weeklyVolume(_ week: [[Item]]) -> [MuscleGroup: Double] {
        MuscleVolume.total(week.flatMap { $0.map { (exercise: $0.exercise, sets: $0.sets) } })
    }

    /// Brings every muscle into the experience target: trims junk volume above the cap
    /// (isolation first, then the latest exercise of the week) and tops up major muscles below
    /// the floor where the session still has time.
    static func balance(_ week: inout [[Item]], request: PlanRequest) {
        let target = weeklyTarget(for: request)
        let budget = setBudget(minutes: request.sessionMinutes)
        let maxSets = request.style == .fewToFailure ? 2 : maximumSets

        // 1. Cap: never more than the upper end (+ one set of slack for the secondary halves).
        func reduce(_ muscle: MuscleGroup) -> Bool {
            var best: (day: Int, index: Int, score: Int)?
            for (day, items) in week.enumerated() {
                for (index, item) in items.enumerated() where item.sets > minimumSets {
                    guard (MuscleVolume.sets(for: item.exercise, count: 1)[muscle] ?? 0) > 0 else { continue }
                    let primary = item.exercise.muscleGroup == muscle
                    let score = (primary ? 100 : 0) + (item.isMainCompound ? 0 : 50) + item.sets * 5 + day
                    if best == nil || score > best!.score { best = (day, index, score) }
                }
            }
            if let best {
                week[best.day][best.index].sets -= 1
                return true
            }
            // Everything is at the minimum: drop the latest non-main exercise for that muscle.
            for day in week.indices.reversed() where week[day].count > 3 {
                if let index = week[day].lastIndex(where: { $0.exercise.muscleGroup == muscle && !$0.isMainCompound }) {
                    week[day].remove(at: index)
                    return true
                }
            }
            return false
        }
        for _ in 0..<300 {
            let over = weeklyVolume(week).filter { $0.value > target.upperBound + 1 }.sorted { $0.value > $1.value }
            guard !over.isEmpty, over.contains(where: { reduce($0.key) }) else { break }
        }

        // 2. Floor: major muscles below the target get one more set per pass on their own exercises.
        for _ in 0..<60 {
            let volume = weeklyVolume(week)
            guard let muscle = MuscleVolume.majorMuscles.first(where: { (volume[$0] ?? 0) < target.lowerBound }) else { break }
            var added = false
            for day in week.indices {
                let daySets = week[day].reduce(0) { $0 + $1.sets }
                guard daySets < budget,
                      let index = week[day].firstIndex(where: { $0.exercise.muscleGroup == muscle && $0.sets < maxSets })
                else { continue }
                // Never push another muscle over its cap.
                let extra = MuscleVolume.sets(for: week[day][index].exercise, count: 1)
                guard extra.allSatisfy({ (volume[$0.key] ?? 0) + $0.value <= target.upperBound + 1 }) else { continue }
                week[day][index].sets += 1
                added = true
                break
            }
            if !added { break }
        }
    }

    /// Sub-goals reshape the day: extra core, posture work, regional focus.
    static func adjust(_ slots: [Slot], for subGoals: [SubGoal], kind: DayKind) -> [Slot] {
        var result = slots
        func promote(_ slot: Slot, to position: Int) {
            result.removeAll { $0.label == slot.label }
            result.insert(slot, at: min(position, result.count))
        }
        if subGoals.contains(.coreStrength) { promote(core, to: 3) }
        if subGoals.contains(.posture) {
            switch kind {
            case .push, .legs, .lower: break
            default: promote(rearDelt, to: 3); promote(row, to: 1)
            }
        }
        if subGoals.contains(.legsGlutes) {
            switch kind {
            case .legs, .lower, .fullBody: promote(glutes, to: 2)
            default: break
            }
        }
        if subGoals.contains(.upperBody) {
            switch kind {
            case .fullBody: promote(inclinePress, to: 3)
            default: break
            }
        }
        return result
    }

    static func pick(
        _ slot: Slot,
        from library: [ExerciseDefinition],
        request: PlanRequest,
        usage: [UUID: ExerciseUsage],
        usedToday: Set<UUID>,
        usedInPlan: [UUID: Int]
    ) -> ExerciseDefinition? {
        let matching = library.filter { exercise in
            !usedToday.contains(exercise.id)
                && ((exercise.conversionGroup.map(slot.groups.contains) ?? false)
                    || slot.patterns.contains(exercise.movementPattern)
                    && (slot.muscles.isEmpty || slot.muscles.contains(exercise.muscleGroup)))
        }
        let preferred = Set(request.preferredExerciseIds)
        return matching.enumerated().max { lhs, rhs in
            score(lhs.element, slot: slot, preferred: preferred, usage: usage, usedInPlan: usedInPlan, request: request, index: lhs.offset)
                < score(rhs.element, slot: slot, preferred: preferred, usage: usage, usedInPlan: usedInPlan, request: request, index: rhs.offset)
        }?.element
    }

    static func score(
        _ exercise: ExerciseDefinition, slot: Slot, preferred: Set<UUID>, usage: [UUID: ExerciseUsage],
        usedInPlan: [UUID: Int], request: PlanRequest, index: Int
    ) -> Double {
        var score = 0.0
        if preferred.contains(exercise.id) { score += 100 }
        if let used = usage[exercise.id] { score += Double(min(used.sessionCount, 10)) * 4 }
        if slot.isMain && exercise.isCompound { score += 12 }
        if exercise.conversionGroup.map(slot.groups.contains) ?? false { score += 6 }
        // The slot's target muscle as the primary mover (RDL before deadlift for "Hüftbeuge").
        if slot.muscles.contains(exercise.muscleGroup) { score += 3 }
        // Beginners: machines and dumbbells before heavy barbell lifts.
        if request.experience == .new && exercise.equipment == .barbell { score -= 6 }
        // Posture: unilateral and supported rows.
        if request.subGoals.contains(.posture) && (exercise.loadType == .perHand || exercise.name == "Chest Supported Row") { score += 5 }
        // Variety: the same exercise on several days is fine, but less likely.
        score -= Double(usedInPlan[exercise.id] ?? 0) * 9
        score -= Double(index) * 0.01
        return score
    }

    static func repRange(for exercise: ExerciseDefinition, slot: Slot, request: PlanRequest) -> ClosedRange<Int> {
        if exercise.unitType == .duration { return exercise.repRange }
        if exercise.unitType == .bodyweightReps && exercise.loadType == .bodyweight { return max(min(5, exercise.targetReps), exercise.targetReps - 4)...exercise.targetReps }
        if request.subGoals.contains(.strength) && slot.isMain && exercise.isCompound { return 4...6 }
        if request.subGoals.contains(.endurance) { return 12...15 }
        // Main lifts: maingain and cut keep them heavy (5–8 – strength is what's kept on a cut),
        // bulk a little higher (6–10) for more volume per set.
        if slot.isMain && exercise.isCompound { return request.goal == .bulk ? 6...10 : 5...8 }
        return exercise.repRange
    }

    /// The planned rest: the user's choice, else by exercise – heavy compounds 3 min for strength
    /// goals (2 min otherwise), other compounds 2 min, isolation 90 s, core and endurance work 60 s.
    static func restSeconds(for item: Item, request: PlanRequest) -> Int {
        if let chosen = request.restSeconds { return chosen }
        if request.subGoals.contains(.endurance) { return 60 }
        if item.isMainCompound { return request.subGoals.contains(.strength) || request.style == .fewToFailure ? 180 : 150 }
        return RestTimer.recommendedSeconds(for: item.exercise)
    }

    static func sets(for slot: Slot, request: PlanRequest) -> Int {
        if request.style == .fewToFailure { return 2 } // top set + back-off
        let base: Int
        switch request.experience {
        case .new: base = slot.isMain ? 3 : 2
        case .underOneYear, .oneToThreeYears: base = 3
        case .moreThanThreeYears: base = slot.isMain ? 4 : 3
        }
        return request.goal == .cut ? max(minimumSets, base - 1) : base
    }

    /// Weekly hard sets per muscle for the request: experience × phase; sets to failure count
    /// about double, so that style aims for roughly half (≥ 4 – two per session at 2×/week).
    static func weeklyTarget(for request: PlanRequest) -> ClosedRange<Double> {
        let target = MuscleVolume.weeklyTarget(for: request.experience, phase: request.goal)
        guard request.style == .fewToFailure else { return target }
        return max(4, (target.lowerBound / 2).rounded())...max(6, (target.upperBound / 2).rounded())
    }

    /// Suggested training days for a number of sessions (spread with rest days).
    public static func suggestedWeekdays(count: Int) -> [Int] {
        switch count {
        case ...1: [3]
        case 2: [1, 4]
        case 3: [1, 3, 5]
        case 4: [1, 2, 4, 5]
        case 5: [1, 2, 3, 5, 6]
        default: [1, 2, 3, 4, 5, 6]
        }
    }
}

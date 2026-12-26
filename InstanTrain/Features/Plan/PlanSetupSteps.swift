import SwiftUI
import InstanTrainKit

// Plan setup steps, shared by the onboarding and the "Plan erstellen/anpassen" sheet.

struct StepHeader: View {
    let eyebrow: String
    let title: String
    var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow.uppercased()).font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(Theme.accent)
            Text(title).font(.largeTitle.bold()).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(message).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PlanLocationStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Trainingsplan", title: "Wo trainierst du?",
                       message: "Und was hast du dort zur Auswahl? Der Plan nutzt nur, was es dort auch gibt.")
            HStack(spacing: 10) {
                ForEach(TrainingLocation.allCases) { location in
                    Button {
                        withAnimation(Theme.Motion.standard) {
                            draft.location = location
                            draft.equipment = location.defaultEquipment
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: location.symbol).font(.title2.weight(.bold)).foregroundStyle(Theme.accent)
                            Text(location.displayName).font(.subheadline.weight(.heavy))
                        }
                        .frame(maxWidth: .infinity, minHeight: 88)
                    }
                    .buttonStyle(.tile(selected: draft.location == location))
                    .accessibilityAddTraits(draft.location == location ? .isSelected : [])
                }
            }
            EquipmentPicker(equipment: $draft.equipment, title: "Was hast du dort?", sports: draft.sports)
        }
    }
}

struct PlanScheduleStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Trainingsplan", title: "Wie viel willst du trainieren?",
                       message: "Wähle deine Trainingstage. Pausentage dazwischen helfen bei der Erholung.")
            VStack(alignment: .leading, spacing: 10) {
                Text("Tage").font(.headline)
                HStack(spacing: 6) {
                    ForEach(1...7, id: \.self) { weekday in
                        let selected = draft.weekdays.contains(weekday)
                        Button {
                            if selected { draft.weekdays.removeAll { $0 == weekday } }
                            else if draft.weekdays.count < maxDays { draft.weekdays = (draft.weekdays + [weekday]).sorted() }
                        } label: {
                            Text(PlanDay.shortName(weekday)).font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(selected ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(PlanDay.longName(weekday))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                HStack {
                    Text("\(draft.weekdays.count)× pro Woche").font(.subheadline.weight(.semibold))
                    Spacer()
                    Menu("Vorschlag") {
                        ForEach(2...maxDays, id: \.self) { count in
                            Button("\(count) Tage") { draft.weekdays = PlanGenerator.suggestedWeekdays(count: count) }
                        }
                    }
                    .font(.subheadline)
                }
            }
            if draft.sports.count > draft.weekdays.count, !draft.weekdays.isEmpty {
                Label("Für \(draft.sports.count) Sportarten brauchst du \(draft.sports.count) Tage – sonst fällt \(draft.sports.last!.displayName) weg.",
                      systemImage: "exclamationmark.circle")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            MinutesPicker(minutes: $draft.sessionMinutes)
            if draft.hasStrengthDays { RestPicker(restSeconds: $draft.restSeconds) }
            if draft.sports.contains(.strength) {
                SplitPicker(split: $draft.split,
                            days: SportWeekBuilder.dayCounts(sports: draft.sports, days: draft.weekdays.count)[.strength] ?? 1)
            }
        }
    }

    /// Weight training needs rest days; a mixed week may use all seven (easy runs, mobility).
    private var maxDays: Int { draft.sports == [.strength] ? 6 : 7 }
}

struct PlanPreferencesStep: View {
    @Binding var draft: OnboardingDraft
    @State private var query = ""

    var body: some View {
        let available = ExerciseLibrary.exercises.filter { exercise in
            exercise.isAvailable(with: draft.equipment) && !draft.injuries.contains { $0.excludes(exercise) }
        }
        VStack(alignment: .leading, spacing: 20) {
            StepHeader(eyebrow: "Trainingsplan", title: "Lieblingsübungen?",
                       message: "Was du gerne machst, kommt bevorzugt in deinen Plan. Optional.")
            TextField("Übung suchen", text: $query)
                .padding(12)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            ForEach(MuscleGroup.allCases) { group in
                let exercises = available.filter { $0.muscleGroup == group && (query.isEmpty || $0.matches(query)) }
                if !exercises.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        FlowLayout {
                            ForEach(exercises) { exercise in
                                ChoiceChip(title: exercise.title, isSelected: draft.preferredExerciseIds.contains(exercise.id)) {
                                    if let index = draft.preferredExerciseIds.firstIndex(of: exercise.id) {
                                        draft.preferredExerciseIds.remove(at: index)
                                    } else {
                                        draft.preferredExerciseIds.append(exercise.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Phase (Bulk · Maingain · Cut) and style – the two things that shape weights, reps and sets.
struct PlanGoalsStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Trainingsplan", title: "Phase & Stil",
                       message: "Stärker werden willst du so oder so. Die Phase und dein Stil bestimmen, wie viele Sätze du machst und wann das Gewicht steigt.")
            PhaseSlider(phase: $draft.goal)
            VStack(alignment: .leading, spacing: 10) {
                Text("Wie trainierst du am liebsten?").font(.headline)
                ForEach(TrainingStyle.allCases) { style in
                    Button { withAnimation(Theme.Motion.standard) { draft.style = style } } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(style.displayName).font(.body.weight(.heavy))
                                Text(style.example).font(.subheadline).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: draft.style == style ? "checkmark.circle.fill" : "circle")
                                .font(.title3.weight(.bold)).foregroundStyle(draft.style == style ? Theme.accent : Theme.border)
                        }
                        .padding(14)
                    }
                    .buttonStyle(.tile(selected: draft.style == style))
                    .accessibilityAddTraits(draft.style == style ? .isSelected : [])
                }
                if draft.style == .fewToFailure {
                    Text("Kniebeuge und Kreuzheben gehen bis 1 Wiederholung vor dem Versagen – echtes Versagen ist dort ohne Sicherung riskant.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Generated plan with the starting weights the app would suggest today.
struct PlanPreview: View {
    let plan: TrainingPlan
    var profile: StrengthProfile?
    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(plan.days) { day in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(PlanDay.longName(day.weekday)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("ca. \(day.workout.estimatedMinutes(exercise: workout.catalog.exercise(id:))) min")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Label(day.workout.title, systemImage: day.workout.daySymbol).font(.headline)
                    if let blocks = day.workout.blocks {
                        SessionBlocksList(blocks: blocks)
                    }
                    ForEach(day.workout.exercises) { planned in
                        if let exercise = workout.catalog.exercise(id: planned.exerciseId) {
                            PlannedExerciseRow(planned: planned, exercise: exercise, profile: profile)
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        }
    }
}

struct PlannedExerciseRow: View {
    let planned: PlannedExercise
    let exercise: ExerciseDefinition
    var profile: StrengthProfile?
    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ExerciseThumb(exercise: exercise, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.title).font(.subheadline)
                Text("\(planned.sets) × \(planned.repMin)–\(planned.repMax)\(exercise.unitType == .duration ? " s" : "")"
                     + (planned.restSeconds.map { " · Pause \($0 / 60):\(String(format: "%02d", $0 % 60))" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(target).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }

    private var target: String {
        let display = session.weightDisplay
        if let profile, workout.lastPerformance(for: exercise.id) == nil {
            if let weight = profile.workingWeight(for: exercise, reps: planned.repMax) {
                return "≈ \(display.load(weight, exercise: exercise))"
            }
            if let reps = profile.targetReps(for: exercise) {
                return exercise.unitType == .duration ? "≈ \(reps) s" : "≈ \(reps) Wdh."
            }
            return ""
        }
        let suggestion = workout.suggestedStart(for: exercise, reps: planned.repMax)
        guard let weight = suggestion.weight, weight > 0 else {
            return suggestion.reps.map { exercise.unitType == .duration ? "\($0) s" : "\($0) Wdh." } ?? ""
        }
        return "\(suggestion.isEstimate ? "≈ " : "")\(display.load(weight, exercise: exercise))"
    }
}

// MARK: - Shared pickers (onboarding + plan setup)

/// Minutes per session as 3D keys.
struct MinutesPicker: View {
    @Binding var minutes: Int
    static let choices = [30, 45, 60, 75, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Zeit pro Training").font(.headline)
            HStack(spacing: 6) {
                ForEach(Self.choices, id: \.self) { value in
                    Button { minutes = value } label: {
                        VStack(spacing: 0) {
                            Text("\(value)").font(.headline.weight(.heavy)).monospacedDigit()
                            Text("min").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: minutes == value, corner: 12))
                    .accessibilityLabel("\(value) Minuten")
                    .accessibilityAddTraits(minutes == value ? .isSelected : [])
                }
            }
        }
    }
}

/// How the week is divided – only splits that suit the number of days; "Automatisch" explains
/// what the app picks.
struct SplitPicker: View {
    @Binding var split: PlanSplit?
    let days: Int

    var body: some View {
        let current = split ?? .automatic
        VStack(alignment: .leading, spacing: 10) {
            Text("Aufteilung").font(.headline)
            FlowLayout(spacing: 8) {
                ForEach(PlanSplit.allCases.filter { $0.suits(days: days) }) { item in
                    ChoiceChip(title: item.displayName, symbol: item == .automatic ? "sparkles" : nil, isSelected: current == item) {
                        split = item == .automatic ? nil : item
                    }
                }
            }
            Text(current == .automatic ? Self.recommendation(days: days) : current.detail)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: days) { _, count in
            if let split, !split.suits(days: count) { self.split = nil }
        }
    }

    static func recommendation(days: Int) -> String {
        switch days {
        case ...3: "Empfohlen bei \(days) Tagen: Ganzkörper – jeder Muskel mehrmals pro Woche."
        case 4: "Empfohlen bei 4 Tagen: Ober-/Unterkörper im Wechsel."
        case 5: "Empfohlen bei 5 Tagen: Ober-/Unterkörper + Push/Pull/Beine."
        default: "Empfohlen bei 6 Tagen: Push/Pull/Beine zweimal."
        }
    }
}

/// Optional emphasis on top of the main goal (Oberkörper, Beine & Po, Core, Haltung).
struct FocusPicker: View {
    @Binding var subGoals: [SubGoal]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Schwerpunkt (optional)").font(.headline)
            FlowLayout(spacing: 8) {
                ForEach(OnboardingDraft.focusGoals) { goal in
                    ChoiceChip(title: goal.displayName, symbol: goal.symbol, isSelected: subGoals.contains(goal)) {
                        if subGoals.contains(goal) { subGoals.removeAll { $0 == goal } } else { subGoals.append(goal) }
                    }
                }
            }
            Text("Bekommt mehr Sätze und hat Vorrang, wenn eine Woche mal anders läuft.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Equipment as chips in two groups: strength and cardio machines / Hyrox stations. Endurance
/// sports show the cardio group first.
struct EquipmentPicker: View {
    @Binding var equipment: Set<AvailableEquipment>
    var title = "Was hast du dort?"
    var sports: [TrainingDiscipline] = [.strength]

    var body: some View {
        let cardioFirst = [.running, .endurance, .hyrox].contains(sports.first ?? .strength)
        let groups: [(String, [AvailableEquipment])] = [
            ("Kraft", AvailableEquipment.strengthEquipment),
            ("Ausdauer & Stationen", AvailableEquipment.cardioEquipment),
        ]
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            ForEach(cardioFirst ? groups.reversed() : groups, id: \.0) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.0).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    FlowLayout(spacing: 8) {
                        ForEach(group.1) { item in
                            ChoiceChip(title: item.displayName, isSelected: equipment.contains(item)) {
                                if equipment.contains(item) { equipment.remove(item) } else { equipment.insert(item) }
                            }
                        }
                    }
                }
            }
            Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hint: String {
        if sports.contains(.hyrox) { return "Fehlende Hyrox-Stationen ersetzt der Plan durch Laufen und Körpergewicht." }
        if sports.contains(.calisthenics) { return "Ringe ersetzen Klimmzugstange und Dip-Barren." }
        if sports.allSatisfy({ [.running, .mobility].contains($0) }) { return "Zum Laufen brauchst du nichts – das Laufband ist optional." }
        return equipment.isEmpty ? "Ohne Ausstattung baut die App einen Körpergewicht-Plan (Calisthenics)." : "Nur Übungen, die damit gehen."
    }
}

/// The week the app builds from the answers: day, title and what it trains.
struct WeekPlanSummary: View {
    let plan: TrainingPlan
    var goals: [SubGoal] = []

    var body: some View {
        Card {
            HStack {
                SectionLabel("Dein Plan daraus")
                Spacer()
                Text("\(plan.days.count)× pro Woche · \(plan.sessionMinutes) min").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            ForEach(plan.days) { day in
                HStack(spacing: 10) {
                    Text(PlanDay.shortName(day.weekday)).font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Theme.training, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(day.workout.title).font(.subheadline.weight(.bold))
                        Text(Self.detail(day)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(day.workout.isSession ? "ca. \(day.workout.estimatedMinutes { ExerciseLibrary.exercise(id: $0) }) min"
                         : "\(day.workout.exercises.count) Übungen")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if !goals.isEmpty {
                Label(goals.map(\.displayName).joined(separator: " · "), systemImage: "target")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }

    /// Muscles of a strength day, the blocks of a session ("Einlaufen · Intervalle · Auslaufen").
    static func detail(_ day: PlanDay) -> String {
        if let blocks = day.workout.blocks {
            var titles: [String] = []
            for block in blocks where !titles.contains(block.title) { titles.append(block.title) }
            return titles.prefix(4).joined(separator: " · ")
        }
        return muscles(day)
    }

    static func muscles(_ day: PlanDay) -> String {
        var seen: [MuscleGroup] = []
        for planned in day.workout.exercises {
            if let group = ExerciseLibrary.exercise(id: planned.exerciseId)?.muscleGroup, group != .core, !seen.contains(group) {
                seen.append(group)
            }
        }
        return seen.prefix(4).map(\.displayName).joined(separator: " · ")
    }
}

/// Rest between sets: fitting the exercise (recommended) or a fixed 1, 2 or 3 minutes.
struct RestPicker: View {
    @Binding var restSeconds: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pause zwischen den Sätzen").font(.headline)
            FlowLayout(spacing: 8) {
                ChoiceChip(title: "Passend zur Übung", symbol: "sparkles", isSelected: restSeconds == nil) { restSeconds = nil }
                ForEach([60, 120, 180], id: \.self) { seconds in
                    ChoiceChip(title: "\(seconds / 60) min", isSelected: restSeconds == seconds) { restSeconds = seconds }
                }
            }
            Text(restSeconds == nil ? "Schwere Grundübungen 2–3 min, Isolation 1,5 min, Core 1 min." : "Gilt für jede Übung – der Sperrbildschirm startet genau diese Pause.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

import SwiftUI
import InstanTrainKit

/// First run in under a minute: goal, experience, where and when you train → your plan.
/// Then Apple Health (steps + sleep, optional) and how to save. Everything else – body data,
/// strength benchmarks, endurance, limitations, preferences, bio age – comes later as
/// optional cards on Home and in the profile (progressive disclosure). Replaying from the
/// profile shows every step.
struct OnboardingFlow: View {
    /// Only used to re-answer the questions from the profile (new users get `QuickOnboardingFlow`).
    enum Mode {
        case update(UserProfile, TrainingPlan?)
    }

    enum Step: Int, CaseIterable {
        case about, goal, experience, strength, endurance, limits
        case location, schedule, preferences, subGoals, summary, health, bioAge

    }

    let mode: Mode
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = OnboardingDraft()
    @State private var step: Step = .about
    @State private var didLoad = false

    private var steps: [Step] { Step.allCases }

    private var position: Int { steps.firstIndex(of: step) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch step {
                case .about: scroll { AboutStep(draft: $draft) }
                case .goal: scroll { GoalStep(draft: $draft) }
                case .experience: scroll { ExperienceStep(draft: $draft) }
                case .strength: StrengthStep(draft: $draft)
                case .endurance: EnduranceStep(draft: $draft)
                case .limits: scroll { LimitsStep(draft: $draft) }
                case .location: scroll { PlanLocationStep(draft: $draft) }
                case .schedule: scroll { PlanScheduleStep(draft: $draft) }
                case .preferences: scroll { PlanPreferencesStep(draft: $draft) }
                case .subGoals: scroll { PlanGoalsStep(draft: $draft) }
                case .summary: scroll { SummaryStep(draft: draft) }
                case .health: scroll { HealthStep(draft: $draft) }
                case .bioAge: BioAgeStep(draft: $draft)
                }
            }
            .frame(maxHeight: .infinity)
            .id(step)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                              removal: .move(edge: .leading).combined(with: .opacity)))
            bottomBar
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear(perform: load)
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            if position > 0 {
                Button { go(-1) } label: { Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44) }
                    .accessibilityLabel("Zurück")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
            ChunkyProgressBar(value: Double(position + 1) / Double(steps.count), height: 14)
                .accessibilityElement()
                .accessibilityLabel("Schritt \(position + 1) von \(steps.count)")
            Button("Abbrechen") { model.isOnboardingReplayPresented = false }.font(.subheadline)
        }
        .padding(.horizontal)
        .frame(height: 52)
    }

    private var bottomBar: some View {
        Button {
            if isLastStep {
                model.applyReplayedOnboarding(draft)
            } else {
                go(1)
            }
        } label: {
            Text(nextTitle)
        }
        .buttonStyle(.primary)
        .disabled(!canContinue)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .sensoryFeedback(.selection, trigger: step)
    }

    private var isLastStep: Bool { position == steps.count - 1 }

    private var nextTitle: String {
        if isLastStep { return "Übernehmen" }
        switch step {
        case .summary: return "Passt so"
        default: return "Weiter"
        }
    }

    private var canContinue: Bool {
        switch step {
        case .schedule: !draft.weekdays.isEmpty
        default: true
        }
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content().padding(.horizontal, 20).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func go(_ delta: Int) {
        let target = min(max(0, position + delta), steps.count - 1)
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.86)) { step = steps[target] }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        draft.units = Locale.current.measurementSystem == .us ? .lb : .kg
        if case .update(let profile, let plan) = mode {
            draft.disciplines = plan?.sports ?? profile.disciplines
            draft.name = profile.displayName ?? ""
            draft.birthYear = profile.birthYear
            draft.sex = profile.sex
            draft.heightCm = profile.heightCm
            draft.units = profile.units
            draft.goal = profile.goalPhase
            draft.experience = profile.experience ?? .underOneYear
            draft.benchmarks = profile.strengthBenchmarks ?? []
            draft.endurance = profile.endurance ?? EnduranceBenchmarks()
            draft.injuries = profile.injuries ?? []
            draft.subGoals = profile.subGoals ?? [.muscle]
            if let plan {
                draft.location = plan.location
                draft.equipment = Set(plan.equipment)
                draft.weekdays = plan.weekdays
                draft.sessionMinutes = plan.sessionMinutes
                draft.preferredExerciseIds = plan.preferredExerciseIds
            }
        }
    }
}

// MARK: - Steps

private struct AboutStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Über dich", title: "Wer trainiert hier?",
                       message: "Damit Startgewichte und Vergleiche zu dir passen. Alles bleibt privat.")
            VStack(spacing: 12) {
                field("Name") { TextField("Vorname", text: $draft.name).textContentType(.givenName) }
                field("Geburtsjahr") {
                    TextField("z. B. 1994", text: Binding(
                        get: { draft.birthYear.map { String($0) } ?? "" },
                        set: { draft.birthYear = Int($0.filter(\.isNumber)).flatMap { (1920...2015).contains($0) ? $0 : nil } }
                    )).keyboardType(.numberPad)
                }
                field("Größe (cm)") {
                    TextField("z. B. 180", text: Binding(
                        get: { draft.heightCm.map { String(Int($0)) } ?? "" },
                        set: { draft.heightCm = Double($0.filter(\.isNumber)).flatMap { (120...230).contains($0) ? $0 : nil } }
                    )).keyboardType(.numberPad)
                }
                field("Gewicht (\(draft.units.symbol))") {
                    TextField("z. B. 80", text: Binding(
                        get: { draft.weightKg.map { SetFormatter.weight($0, unit: draft.units) } ?? "" },
                        set: { text in
                            draft.weightKg = Double(text.replacingOccurrences(of: ",", with: "."))
                                .map(draft.units.toKilograms).flatMap { (30...300).contains($0) ? $0 : nil }
                        }
                    )).keyboardType(.decimalPad)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Geschlecht (optional)").font(.headline)
                FlowLayout {
                    ForEach(Sex.allCases, id: \.self) { sex in
                        ChoiceChip(title: sex.displayName, isSelected: draft.sex == sex) { draft.sex = draft.sex == sex ? nil : sex }
                    }
                }
                Text("Hilft nur bei Kraft-Vergleichswerten.").font(.footnote).foregroundStyle(.secondary)
            }
            Picker("Einheit", selection: $draft.units) {
                Text("Kilogramm").tag(WeightUnit.kg)
                Text("Pfund").tag(WeightUnit.lb)
            }
            .pickerStyle(.segmented)
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            content().multilineTextAlignment(.trailing).frame(maxWidth: 180)
        }
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct GoalStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Ziel", title: "Was ist dein Programm?", message: "Du kannst es jederzeit im Profil ändern.")
            PhaseSlider(phase: $draft.goal)
            VStack(alignment: .leading, spacing: 10) {
                Text("Wie lange?").font(.headline)
                Picker("Dauer", selection: $draft.programWeeks) {
                    ForEach([8, 12, 16, 24], id: \.self) { Text("\($0) Wochen").tag($0) }
                }
                .pickerStyle(.segmented)
                if let end = Calendar.current.date(byAdding: .weekOfYear, value: draft.programWeeks, to: .now) {
                    Text("Bis \(DateText.day(end))").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ExperienceStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Erfahrung", title: "Wie lange trainierst du schon?",
                       message: "Ohne Bestwerte schätzt die App dein Niveau daraus.")
            VStack(spacing: 10) {
                ForEach(ExperienceLevel.allCases, id: \.self) { level in
                    SelectableCard(title: level.displayName, detail: level.detail, isSelected: draft.experience == level) {
                        draft.experience = level
                    }
                }
            }
        }
    }
}

private struct StrengthStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        Form {
            Section {
                StepHeader(eyebrow: "Was kannst du?", title: "Deine Kraft",
                           message: "Trag ein, was du ungefähr schaffst – die Live-Vorschau zeigt, wie die App dich einschätzt.")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
            }
            Section {
                StrengthPreview(profile: draft.strengthProfile())
                let example = ExerciseLibrary.exercise(named: "Incline Dumbbell Press")!
                if let weight = draft.strengthProfile().workingWeight(for: example, reps: 10) {
                    Text("Beispiel: \(example.title) ≈ \(WeightDisplay(unit: draft.units).load(weight, exercise: example)) × 10")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            BenchmarksSection(draft: $draft)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

private struct EnduranceStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        let endurance = draft.strengthProfile().endurance
        Form {
            Section {
                StepHeader(eyebrow: "Was kannst du?", title: "Deine Ausdauer",
                           message: "Optional. Daraus ergeben sich z. B. Wiederholungen für Liegestütze oder dein lockeres Lauftempo.")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
            }
            EnduranceSection(draft: $draft)
            if endurance.hasData {
                Section("So wendet die App das an") {
                    if let level = endurance.cardioLevel { LabeledContent("Ausdauer-Niveau", value: level.displayName) }
                    if let pace = endurance.easyPaceSecondsPerKm {
                        LabeledContent("Lockeres Lauftempo", value: "\(WeightDisplay.minutesSeconds(pace)) min/km")
                    }
                    ForEach(["Push-Up", "Pull-Up", "Plank"].compactMap(ExerciseLibrary.exercise(named:))) { exercise in
                        if let reps = draft.strengthProfile().targetReps(for: exercise) {
                            LabeledContent(exercise.title, value: exercise.unitType == .duration ? "\(reps) s pro Satz" : "\(reps) Wdh. pro Satz")
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

private struct LimitsStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Einschränkungen", title: "Gibt es etwas, das zwickt?",
                       message: "Übungen, die belasten könnten, lässt der Plan weg. Bei Schmerzen bitte ärztlich abklären lassen.")
            FlowLayout {
                ChoiceChip(title: "Nichts", symbol: "checkmark", isSelected: draft.injuries.isEmpty) { draft.injuries = [] }
                ForEach(Injury.allCases) { injury in
                    ChoiceChip(title: injury.displayName, isSelected: draft.injuries.contains(injury)) {
                        if let index = draft.injuries.firstIndex(of: injury) { draft.injuries.remove(at: index) } else { draft.injuries.append(injury) }
                    }
                }
            }
        }
    }
}

private struct SummaryStep: View {
    let draft: OnboardingDraft

    var body: some View {
        let profile = draft.strengthProfile()
        let plan = PlanGenerator.generate(draft.planRequest, userId: UUID())
        let display = WeightDisplay(unit: draft.units)
        VStack(alignment: .leading, spacing: 20) {
            StepHeader(eyebrow: "Fertig", title: "Dein Plan steht",
                       message: "Startgewichte sind geschätzt und werden mit jedem Satz genauer. Details wie Körperdaten oder Bestwerte kannst du später ergänzen.")
            Card {
                StrengthPreview(profile: profile)
                if let vo2 = profile.endurance.vo2max, let level = profile.endurance.cardioLevel {
                    Label("Ausdauer: \(level.displayName) · VO2max ≈ \(Int(vo2))", systemImage: "heart.fill").font(.subheadline)
                }
                Text(profile.measuredDomainCount == 0
                     ? "Geschätzt aus deiner Erfahrung – nach den ersten Trainings wird es genauer."
                     : "Aus \(profile.measuredDomainCount) Bestwert(en) abgeleitet – für alle anderen Übungen geschätzt.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Dein Plan: \(plan.days.count)× pro Woche \(draft.location == .home ? "zuhause" : "im \(draft.location.displayName)")")
                .font(.title3.weight(.semibold))
            ForEach(plan.days) { day in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(PlanDay.longName(day.weekday)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("ca. \(day.workout.estimatedMinutes(exercise: ExerciseLibrary.exercise(id:))) min").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(day.workout.title).font(.headline)
                    ForEach(day.workout.exercises) { planned in
                        if let exercise = ExerciseLibrary.exercise(id: planned.exerciseId) {
                            HStack {
                                Text(exercise.title).font(.subheadline)
                                Spacer()
                                Text(target(planned, exercise, profile, display)).font(.subheadline.weight(.semibold))
                                    .monospacedDigit().foregroundStyle(Theme.accent)
                            }
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
            Text("Alle Gewichte sind Startpunkte – du kannst jeden Wert im Training mit einem Tipp ändern.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func target(_ planned: PlannedExercise, _ exercise: ExerciseDefinition, _ profile: StrengthProfile, _ display: WeightDisplay) -> String {
        if let weight = profile.workingWeight(for: exercise, reps: planned.repMax) {
            return "\(planned.sets) × \(planned.repMax) · ≈ \(display.load(weight, exercise: exercise))"
        }
        if let reps = profile.targetReps(for: exercise) {
            return "\(planned.sets) × \(reps)\(exercise.unitType == .duration ? " s" : "")"
        }
        return "\(planned.sets) × \(planned.repMin)–\(planned.repMax)"
    }
}

private struct HealthStep: View {
    @Binding var draft: OnboardingDraft
    @Environment(AppModel.self) private var model
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: "Apple Health", title: "Schritte & Schlaf verbinden?",
                       message: "Dann siehst du auf Home, wie viel du dich bewegst und wie gut du schläfst – wichtig für Erholung und Fortschritt.")
            VStack(alignment: .leading, spacing: 14) {
                Label("Nur Schritte und Schlaf – sonst nichts", systemImage: "checkmark.shield")
                Label("Bleibt auf deinem Gerät, wird nicht hochgeladen", systemImage: "iphone")
                Label("Nie für Werbung oder Analysen", systemImage: "hand.raised")
            }
            .font(.subheadline)
            if model.health.isAvailable {
                Button {
                    Task {
                        do {
                            try await model.health.requestAuthorization()
                            draft.wantsHealth = true
                            model.analytics.track(.healthkitConnected)
                            status = "Verbunden. Du kannst das jederzeit in der Health-App ändern."
                        } catch {
                            status = "Apple Health konnte nicht verbunden werden."
                        }
                    }
                } label: {
                    Label(model.health.hasRequestedAuthorization ? "Apple Health verbunden" : "Apple Health verbinden", systemImage: "heart.fill")
                }
                .buttonStyle(.primary)
            } else {
                Text("Apple Health ist auf diesem Gerät nicht verfügbar.").foregroundStyle(.secondary)
            }
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

private struct BioAgeStep: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        Form {
            Section {
                StepHeader(eyebrow: "Bio-Age", title: "Wie alt ist dein Körper?",
                           message: "5 kurze Fragen plus deine Trainingswerte. Optional – deine Antworten bleiben auf dem Gerät.")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
            }
            BioAgeQuestions(answers: Binding(get: { draft.bioAge ?? BioAgeAnswers() }, set: { draft.bioAge = $0 }))
            if let age = draft.age {
                Section {
                    BioAgeResultView(result: BioAgeEstimator.estimate(
                        age: age, sex: draft.sex, answers: draft.bioAge ?? BioAgeAnswers(),
                        vo2max: draft.strengthProfile().endurance.vo2max, maxPushUps: draft.endurance.maxPushUps,
                        bodyMassIndex: BioAgeEstimator.bodyMassIndex(weightKg: draft.weightKg, heightCm: draft.heightCm)
                    ))
                } footer: {
                    Text("Eine grobe Schätzung – keine medizinische Aussage.")
                }
            } else {
                Section { Text("Trag dein Geburtsjahr unter „Über dich“ ein, um das Ergebnis zu sehen.").foregroundStyle(.secondary) }
            }
        }
    }
}

struct SelectableCard: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.heavy)).foregroundStyle(isSelected ? Theme.accent : .primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.bold)).foregroundStyle(isSelected ? Theme.accent : Theme.border)
            }
            .padding(16)
        }
        .buttonStyle(.tile(selected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

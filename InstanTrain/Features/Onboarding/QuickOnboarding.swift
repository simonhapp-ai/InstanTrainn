import SwiftUI
import InstanTrainKit

// First run, fast: speak for 20 seconds or tap through 4 steps, then see your strength on the
// body map with concrete start weights – and where every number comes from.

extension OnboardingDraft {
    var quickGoal: OnboardingGoal {
        get { OnboardingGoal(subGoals: subGoals) ?? .muscle }
        // The focus (Oberkörper, Core …) stays when the main goal changes.
        set { goal = newValue.phase; subGoals = newValue.subGoals + subGoals.filter(Self.focusGoals.contains) }
    }

    /// Optional emphasis on top of the main goal.
    static let focusGoals: [SubGoal] = [.upperBody, .legsGlutes, .coreStrength, .posture]

    var daysPerWeek: Int {
        get { min(6, max(2, weekdays.count)) }
        set { weekdays = PlanGenerator.suggestedWeekdays(count: newValue) }
    }

    mutating func setLocation(_ location: TrainingLocation) {
        self.location = location
        equipment = location.defaultEquipment
    }

    /// Takes over everything the voice/text onboarding recognised; unknown fields keep their value.
    mutating func apply(_ profile: OnboardingProfile) {
        if let goal = profile.goal { quickGoal = goal }
        if let experience = profile.experience { self.experience = experience }
        if let location = profile.location { setLocation(location) }
        if let days = profile.daysPerWeek { daysPerWeek = days }
        if let age = profile.age { birthYear = Calendar.current.component(.year, from: .now) - age }
        if let weight = profile.bodyWeightKg { weightKg = weight }
        if !profile.injuries.isEmpty { injuries = profile.injuries }
        if let sex = profile.sex { self.sex = sex }
        if let height = profile.heightCm { heightCm = height }
        if let target = profile.targetWeightKg { targetWeightKg = target }
        if let value = profile.endurance.fiveKSeconds { endurance.fiveKSeconds = value }
        if let value = profile.endurance.maxPushUps { endurance.maxPushUps = value }
        if let value = profile.endurance.maxPullUps { endurance.maxPullUps = value }
        if let value = profile.endurance.plankSeconds { endurance.plankSeconds = value }
        if let split = profile.split { self.split = split }
        if !profile.disciplines.isEmpty { disciplines = profile.disciplines }
        for goal in profile.focus where !subGoals.contains(goal) { subGoals.append(goal) }
        if !profile.equipment.isEmpty, location != .gym { equipment = Set(profile.equipment) }
        if let minutes = profile.sessionMinutes {
            sessionMinutes = MinutesPicker.choices.min { abs($0 - minutes) < abs($1 - minutes) } ?? minutes
        }
        for benchmark in profile.strengthBenchmarks() {
            benchmarks.removeAll { $0.exerciseId == benchmark.exerciseId }
            benchmarks.append(benchmark)
        }
    }
}

struct QuickOnboardingFlow: View {
    enum Stage: Hashable { case entry, sport, goal, place, planMode, build, anchors, voice, confirm, final, photo, account }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = OnboardingDraft()
    @State private var stage: Stage = .entry
    @State private var history: [Stage] = []
    @State private var speech = SpeechOnboardingService()
    @State private var recognized: OnboardingProfile?
    @State private var isInterpreting = false
    /// "Selbst bauen" adds a step where the user picks every day's exercises.
    @State private var buildMode: PlanBuildMode = .automatic

    private var planSteps: [Stage] { buildMode == .custom ? [.planMode, .build] : [.planMode] }
    private var tapPath: [Stage] { [.sport, .goal, .place] + planSteps + [.anchors, .final, .photo, .account] }
    private var voicePath: [Stage] { [.voice, .confirm] + planSteps + [.final, .photo, .account] }

    private var path: [Stage] { history.contains(.voice) || stage == .voice || stage == .confirm ? voicePath : tapPath }

    var body: some View {
        VStack(spacing: 0) {
            if stage != .entry { topBar }
            Group {
                switch stage {
                case .entry:
                    OnboardingEntryView(onVoice: { go(.voice) }, onTap: { go(.sport) },
                                        onDemo: { model.finishOnboarding(draft); model.startDemo() },
                                        onSignIn: { model.wantsSignIn = true })
                case .sport: scroll { PlanSportStep(draft: $draft, eyebrow: "Schritt 1 von 5") }
                case .goal: scroll { GoalExperienceFields(draft: $draft, header: true) }
                case .place: scroll { PlaceRhythmFields(draft: $draft, header: true) }
                case .planMode: scroll { PlanModeStep(mode: $buildMode) }
                case .build:
                    scroll {
                        CustomPlanBuildStep(days: Binding(get: { draft.customPlanDays ?? [] }, set: { draft.customPlanDays = $0 }),
                                            name: Binding(get: { draft.customPlanName ?? "" }, set: { draft.customPlanName = $0 }),
                                            catalog: draft.catalog) { name, muscle, equipment in
                            // Kept in the draft until the account exists; the id stays the same.
                            let custom = CustomExercise(userId: UUID(), name: name, muscleGroup: muscle, equipment: equipment)
                            draft.customExercises = (draft.customExercises ?? []) + [custom]
                            return custom.definition
                        }
                    }
                case .anchors: scroll { StrengthAnchorsStep(draft: $draft) }
                case .voice:
                    VoiceOnboardingView(speech: speech, isInterpreting: isInterpreting,
                                        onSubmit: { interpret($0, overrides: $1) }, onTypeInstead: { speech.stop(); go(.sport) })
                case .confirm: scroll { ConfirmProfileView(draft: $draft, recognized: recognized ?? OnboardingProfile()) }
                case .final: scroll { FinalStrengthStep(draft: $draft) { go(.photo) } }
                case .photo: scroll { ProfilePhotoStep(name: draft.name) { go(.account) } }
                case .account: scroll { SaveProgressStep(onLocal: start, beforeAccount: { model.stashOnboarding(draft) }) }
                }
            }
            .frame(maxHeight: .infinity)
            .id(stage)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                              removal: .move(edge: .leading).combined(with: .opacity)))
            if [.sport, .goal, .place, .planMode, .build, .anchors, .confirm].contains(stage) { bottomBar }
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            draft.units = Locale.current.measurementSystem == .us ? .lb : .kg
            #if DEBUG
            applyPreviewStage()
            #endif
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { back() } label: {
                Image(systemName: "chevron.left").font(.headline.weight(.bold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Zurück")
            let index = (path.firstIndex(of: stage) ?? 0) + 1
            ChunkyProgressBar(value: Double(index) / Double(path.count), height: 14)
                .accessibilityElement()
                .accessibilityLabel("Schritt \(index) von \(path.count)")
            if stage == .anchors {
                Button("Überspringen") { go(.final) }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal)
        .frame(height: 56)
    }

    private var bottomBar: some View {
        Button(stage == .confirm ? "Passt so" : "Weiter") { next() }
            .buttonStyle(.primary)
            .disabled((stage == .sport && (draft.disciplines ?? []).isEmpty)
                      || (stage == .build && !CustomPlanBuilder.isComplete(draft.customPlanDays ?? [])))
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .sensoryFeedback(.selection, trigger: stage)
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content().padding(.horizontal, 20).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Navigation

    private func go(_ next: Stage) {
        withAnimation(reduceMotion ? nil : Theme.Motion.step) {
            history.append(stage)
            stage = next
        }
    }

    private func back() {
        if stage == .voice { speech.reset() }
        withAnimation(reduceMotion ? nil : Theme.Motion.step) {
            stage = history.popLast() ?? .entry
        }
    }

    private func next() {
        if stage == .planMode {
            // Self-built: one card per training day; generated: nothing self-built is kept.
            draft.customPlanDays = buildMode == .custom
                ? CustomPlanBuilder.days(for: draft.weekdays, keeping: draft.customPlanDays ?? [])
                : nil
        }
        guard let index = path.firstIndex(of: stage), index + 1 < path.count else { return }
        go(path[index + 1])
    }

    /// Answers → profile: each answer is read with its question as context (on the device).
    /// With an account the AI may fill gaps (text only, ≤ 500 characters); the parser wins.
    private func interpret(_ answers: [OnboardingQuestion: String], overrides: OnboardingProfile) {
        isInterpreting = true
        Task {
            var profile = overrides.filling(from: GuidedOnboarding.profile(from: answers))
            let combined = OnboardingQuestion.allCases.compactMap { answers[$0] }.joined(separator: ". ")
            if !combined.isEmpty, let gemini = model.session?.gemini, gemini.isAvailable,
               let ai = try? await gemini.parseOnboarding(String(combined.prefix(GeminiParserRequest.maxInputLength)),
                                                          exerciseKeys: ExerciseLibrary.exercises.filter(\.isSelectable).map(\.name)) {
                profile = profile.filling(from: ai)
            }
            draft.apply(profile)
            recognized = profile
            isInterpreting = false
            go(.confirm)
        }
    }

    private func start() {
        model.finishOnboarding(draft)
        model.startLocal()
    }

    #if DEBUG
    private func applyPreviewStage() {
        guard let name = model.onboardingPreviewStage else { return }
        model.onboardingPreviewStage = nil
        let sample = "Ich bin 31 Jahre alt, wiege 82 Kilo und will Muskeln aufbauen. Ich trainiere seit zwei Jahren viermal pro Woche im Gym. Bankdrücken schaffe ich 80 kg mal 5, Kniebeuge 100 Kilo für 3. Meine Schulter zwickt manchmal."
        switch name {
        case "tap": history = [.entry]; stage = .sport
        case "planmode": history = [.entry, .sport, .goal, .place]; stage = .planMode; buildMode = .custom
        case "build":
            history = [.entry, .sport, .goal, .place, .planMode]; stage = .build; buildMode = .custom
            let pick = { (name: String) in CustomPlanBuilder.entry(for: ExerciseLibrary.exercise(named: name)!) }
            draft.customPlanName = "Push Pull Beine"
            draft.customPlanDays = [
                CustomPlanDay(weekday: 1, title: "Push", exercises: [pick("Bench Press"), pick("Pec Deck"), pick("Triceps Rope Pushdown")]),
                CustomPlanDay(weekday: 3, exercises: [pick("Lat Pulldown"), pick("Machine Row")]),
                CustomPlanDay(weekday: 5),
            ]
        case "anchors": history = [.entry, .sport, .goal, .place]; stage = .anchors
            draft.benchmarks = [StrengthBenchmark(exerciseId: ExerciseLibrary.exercise(named: "Bench Press")!.id, weight: 75, reps: 6)]
        case "voice": history = [.entry]; stage = .voice
        case "voicedemo":
            history = [.entry]; stage = .voice
            speech.preview(transcript: "Ich bin 31, männlich, 1,82 Meter groß und wiege 82 Kilo.")
        case "photo": history = [.entry, .sport, .goal, .place, .anchors, .final]; stage = .photo
        case "account": history = [.entry, .sport, .goal, .place, .anchors, .final, .photo]; stage = .account
        case "confirm", "final":
            let profile = OnboardingTextParser.parse(sample)
            draft.apply(profile)
            recognized = profile
            history = [.entry, .voice]
            stage = name == "confirm" ? .confirm : .final
            if name == "final" { history.append(.confirm) }
        default: break
        }
    }
    #endif
}

// MARK: - Entry

struct OnboardingEntryView: View {
    let onVoice: () -> Void
    let onTap: () -> Void
    let onDemo: () -> Void
    let onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer(minLength: 8)
            StepHeader(eyebrow: "Los geht's", title: "Wie möchtest du starten?",
                       message: "In unter einer Minute steht dein Plan – mit Startgewichten für jede Übung.")
            Spacer(minLength: 8)
            VStack(spacing: 12) {
                Button(action: onVoice) {
                    Label("In 20 Sek. einsprechen", systemImage: "mic.fill")
                }
                .buttonStyle(.primary)
                Text("Erzähl kurz von dir, deinem Ziel, Trainingstagen und bekannten Gewichten – wir richten alles ein.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onTap) {
                    Label("Schnell tippen (4 Schritte)", systemImage: "hand.tap.fill")
                }
                .buttonStyle(.chunky(.neutral, size: .large))
            }
            HStack(spacing: 6) {
                Button("Demo testen", action: onDemo)
                Text("·").foregroundStyle(.tertiary)
                Button("Bereits ein Konto? Anmelden", action: onSignIn)
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - Step 1 & 2 fields (also used on the confirmation screen)

struct GoalExperienceFields: View {
    @Binding var draft: OnboardingDraft
    var header = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if header { StepHeader(eyebrow: "Schritt 2 von 5", title: "Ziel & Erfahrung") }
            Text("Dein Ziel").font(.headline)
            ForEach(OnboardingGoal.allCases) { goal in
                Button { draft.quickGoal = goal } label: {
                    HStack(spacing: 12) {
                        Image(systemName: goal.symbol).font(.title3.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(goal.displayName).font(.body.weight(.heavy))
                            Text(goal.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: draft.quickGoal == goal ? "checkmark.circle.fill" : "circle")
                            .font(.title3.weight(.bold)).foregroundStyle(draft.quickGoal == goal ? Theme.accent : Theme.border)
                    }
                    .padding(14)
                }
                .buttonStyle(.tile(selected: draft.quickGoal == goal))
                .accessibilityAddTraits(draft.quickGoal == goal ? .isSelected : [])
            }
            BodyWeightGoalFields(draft: $draft)
            BasicsFields(draft: $draft)
            Text("Deine Erfahrung").font(.headline).padding(.top, 4)
            HStack(spacing: 8) {
                ForEach(ExperienceLevel.quickChoices, id: \.self) { level in
                    let isSelected = draft.experience.quickName == level.quickName
                    Button { draft.experience = level } label: {
                        Text(level.quickName).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: isSelected, corner: 14))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            FocusPicker(subGoals: $draft.subGoals)
        }
    }
}

/// "Gewicht jetzt" + "Wunschgewicht" – calories and macros are derived from these, so nobody
/// needs to know a calorie target. Both optional.
struct BodyWeightGoalFields: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dein Körpergewicht (optional)").font(.headline).padding(.top, 4)
            HStack(spacing: 10) {
                weightField("Jetzt", value: $draft.weightKg)
                Image(systemName: "arrow.right").font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                weightField("Wunsch", value: $draft.targetWeightKg)
            }
            Text("Hilft bei realistischen Startgewichten und zeigt dir später deinen Weg zum Wunschgewicht.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func weightField(_ title: String, value: Binding<Double?>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                WeightTextField(kilograms: value, unit: draft.units)
                    .font(.title3.weight(.heavy))
                    .accessibilityLabel(title == "Jetzt" ? "Aktuelles Körpergewicht" : "Wunschgewicht")
                Text(draft.units.symbol).font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// Decimal weight entry bound to kilograms; keeps what the user types ("75,").
struct WeightTextField: View {
    @Binding var kilograms: Double?
    let unit: WeightUnit
    @State private var text = ""
    @State private var didLoad = false

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(.decimalPad)
            .monospacedDigit()
            .onChange(of: text) { _, value in
                guard !value.isEmpty else { kilograms = nil; return }
                if let number = Double(value.replacingOccurrences(of: ",", with: ".")) {
                    let kg = unit.toKilograms(number)
                    kilograms = (30...300).contains(kg) ? kg : nil
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                text = kilograms.map { unit.fromKilograms($0).formatted(.number.precision(.fractionLength(0...1)).locale(DateText.locale)) } ?? ""
            }
    }
}

struct PlaceRhythmFields: View {
    @Binding var draft: OnboardingDraft
    var header = false
    private static let quickInjuries: [Injury] = [.shoulder, .lowerBack, .knee]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if header { StepHeader(eyebrow: "Schritt 3 von 5", title: "Ort & Ausstattung") }
            Text("Wo trainierst du?").font(.headline)
            HStack(spacing: 10) {
                ForEach(TrainingLocation.allCases) { location in
                    Button { draft.setLocation(location) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: location.symbol).font(.title2.weight(.bold)).foregroundStyle(Theme.accent)
                            Text(location.displayName).font(.subheadline.weight(.heavy))
                        }
                        .frame(maxWidth: .infinity, minHeight: 80)
                    }
                    .buttonStyle(.tile(selected: draft.location == location))
                    .accessibilityAddTraits(draft.location == location ? .isSelected : [])
                }
            }
            if draft.location != .gym || draft.sports != [.strength] {
                EquipmentPicker(equipment: $draft.equipment,
                                title: draft.location == .home ? "Was hast du zuhause?" : (draft.location == .gym ? "Was hat dein Gym?" : "Was gibt es dort?"),
                                sports: draft.sports)
            }
            Text("Trainingstage pro Woche").font(.headline)
            HStack(spacing: 8) {
                ForEach(2...6, id: \.self) { days in
                    Button { draft.daysPerWeek = days } label: {
                        Text("\(days)").font(.title3.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: draft.daysPerWeek == days, corner: 14))
                    .accessibilityLabel("\(days) Tage pro Woche")
                }
            }
            MinutesPicker(minutes: $draft.sessionMinutes)
            SplitPicker(split: $draft.split, days: draft.weekdays.count)
            Text("Einschränkungen (optional)").font(.headline)
            FlowLayout(spacing: 8) {
                ChoiceChip(title: "Keine", isSelected: draft.injuries.isEmpty) { draft.injuries = [] }
                ForEach(Self.quickInjuries) { injury in
                    ChoiceChip(title: injury.displayName, isSelected: draft.injuries.contains(injury)) {
                        if draft.injuries.contains(injury) { draft.injuries.removeAll { $0 == injury } } else { draft.injuries.append(injury) }
                    }
                }
            }
        }
    }
}

// MARK: - Step 3: strength anchors

struct StrengthAnchorsStep: View {
    @Binding var draft: OnboardingDraft
    static let anchors = ["Bench Press", "Squat", "Lat Pulldown"]
    /// Optional extra lifts: each measures a family the three anchors only estimate
    /// (shoulders, arms, rows, hinge, leg machines) – more measured families = a more exact profile.
    static let moreAnchors: [(title: String, names: [String])] = [
        ("Schultern", ["Overhead Press", "Lateral Raise"]),
        ("Arme", ["Barbell Curl", "Triceps Pushdown"]),
        ("Rücken & Beine", ["Seated Cable Row", "Deadlift", "Leg Press", "Leg Curl"]),
    ]
    @State private var showsMore = false

    var body: some View {
        let profile = draft.strengthProfile()
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(eyebrow: "Schritt 4 von 5 · optional", title: "Deine Kraft-Anker",
                       message: "Kennst du einen Satz, den du sauber schaffst? Schon ein Wert überträgt sich auf alle verwandten Übungen.")
            ForEach(Self.anchors.compactMap(ExerciseLibrary.exercise(named:))) { exercise in
                AnchorRow(exercise: exercise, unit: draft.units, benchmark: binding(for: exercise))
            }
            if showsMore || hasExtraValues {
                ForEach(Self.moreAnchors, id: \.title) { group in
                    SectionLabel(group.title)
                    ForEach(group.names.compactMap(ExerciseLibrary.exercise(named:))) { exercise in
                        AnchorRow(exercise: exercise, unit: draft.units, benchmark: binding(for: exercise))
                    }
                }
            } else {
                Button {
                    withAnimation(Theme.Motion.standard) { showsMore = true }
                } label: {
                    Label("Mehr Übungen: Schultern, Arme, Rücken", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
                .accessibilityHint("Weitere Übungen eintragen, damit Schultern und Arme gemessen statt geschätzt werden")
            }
            Card {
                SectionLabel("Live-Kraftprofil")
                StrengthPreview(profile: profile)
                Text(profile.measuredDomainCount == 0 ? "Noch geschätzt aus deiner Erfahrung."
                     : "Aus \(profile.measuredDomainCount) Wert(en) abgeleitet – der Rest ist geschätzt.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .animation(Theme.Motion.focus, value: draft.benchmarks)
        }
    }

    private var hasExtraValues: Bool {
        let extra = Set(Self.moreAnchors.flatMap(\.names).compactMap { ExerciseLibrary.exercise(named: $0)?.id })
        return draft.benchmarks.contains { extra.contains($0.exerciseId) }
    }

    private func binding(for exercise: ExerciseDefinition) -> Binding<StrengthBenchmark?> {
        Binding(
            get: { draft.benchmarks.first { $0.exerciseId == exercise.id } },
            set: { value in
                draft.benchmarks.removeAll { $0.exerciseId == exercise.id }
                if let value { draft.benchmarks.append(value) }
            }
        )
    }
}

/// "Weiß ich" → weight and reps with quick steppers.
struct AnchorRow: View {
    let exercise: ExerciseDefinition
    let unit: WeightUnit
    @Binding var benchmark: StrengthBenchmark?

    var body: some View {
        Card {
            HStack {
                Text(exercise.title).font(.headline)
                Spacer()
                Toggle("Weiß ich", isOn: Binding(
                    get: { benchmark != nil },
                    set: { on in benchmark = on ? StrengthBenchmark(exerciseId: exercise.id, weight: defaultWeight, reps: 8) : nil }
                ))
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityLabel("\(exercise.title) eintragen")
            }
            if let current = benchmark {
                HStack(spacing: 10) {
                    stepper(value: SetFormatter.weight(current.weight, unit: unit), label: unit.symbol,
                            minus: { update { $0.weight = max(exercise.weightStep, $0.weight - weightStep) } },
                            plus: { update { $0.weight += weightStep } })
                    stepper(value: "\(current.reps)", label: "Wdh.",
                            minus: { update { $0.reps = max(1, $0.reps - 1) } },
                            plus: { update { $0.reps = min(20, $0.reps + 1) } })
                }
            }
        }
    }

    /// 2,5 kg for bars and stacks, the dumbbell step per hand.
    private var weightStep: Double { exercise.loadType == .perHand ? exercise.weightStep : 2.5 }

    private var defaultWeight: Double {
        switch exercise.name {
        case "Squat": 60
        case "Deadlift": 80
        case "Leg Press": 100
        case "Overhead Press", "Barbell Curl": 30
        case "Triceps Pushdown", "Leg Curl": 30
        case "Lateral Raise": 8
        default: 50
        }
    }

    private func update(_ change: (inout StrengthBenchmark) -> Void) {
        guard var value = benchmark else { return }
        change(&value)
        benchmark = value
    }

    private func stepper(value: String, label: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Button(action: minus) { Image(systemName: "minus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38) }
                .buttonStyle(.tile(corner: 12)).accessibilityLabel("\(label) verringern")
            VStack(spacing: 0) {
                Text(value).font(.title3.weight(.heavy)).monospacedDigit().contentTransition(.numericText())
                Text(label).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            Button(action: plus) { Image(systemName: "plus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38) }
                .buttonStyle(.tile(corner: 12)).accessibilityLabel("\(label) erhöhen")
        }
        .padding(6)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Voice

struct VoiceOnboardingView: View {
    let speech: SpeechOnboardingService
    let isInterpreting: Bool
    let onSubmit: ([OnboardingQuestion: String], OnboardingProfile) -> Void
    let onTypeInstead: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var answers: [OnboardingQuestion: String] = [:]
    /// Values fixed by hand on a chip – they always win over what was heard.
    @State private var overrides = OnboardingProfile()
    @State private var editing: OnboardingField?
    @State private var typed = ""
    @State private var typedAt = Date()
    @State private var shownAt = Date()
    @State private var isNudging = false
    @State private var isAdvancing = false

    private let questions = OnboardingQuestion.allCases
    private var question: OnboardingQuestion { questions[index] }

    /// No microphone (declined or unavailable): the same questions, answered by typing.
    private var isTyping: Bool {
        switch speech.state {
        case .denied, .unavailable: true
        default: speech.permission == .denied
        }
    }

    private var currentAnswer: String { isTyping ? typed : speech.transcript }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StepHeader(eyebrow: "Sprach-Onboarding", title: "Erzähl kurz von dir",
                           message: "Beantworte die Fragen einfach laut – ich höre die ganze Zeit zu.")
                if speech.permission == .notDetermined && speech.state == .idle {
                    MicrophonePermissionCard {
                        Task { if await speech.requestPermissions() { await speech.start() } }
                    }
                    .transition(.opacity)
                } else {
                    progress
                    ZStack {
                        questionCard
                            .id(question)
                            .transition(cardTransition)
                    }
                    if !isTyping { RecorderBar(speech: speech) }
                    Button("Lieber Schritt für Schritt tippen", action: onTypeInstead)
                        .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            // The conversation records the whole time once the microphone is allowed.
            if speech.permission == .granted, speech.state == .idle { await speech.start() }
        }
        .task(id: index) { await watchForSilence() }
        .onDisappear { speech.stop() }
        .sheet(item: $editing) { field in
            OnboardingFieldEditor(field: field, overrides: $overrides, current: known)
                .presentationDetents([.medium, .large])
        }
    }

    /// What is known for the current question: hand-fixed values over what was heard.
    private var known: OnboardingProfile {
        overrides.filling(from: GuidedOnboarding.parse(currentAnswer, for: question))
    }

    // MARK: Pieces

    private var progress: some View {
        HStack(spacing: 6) {
            Text("Frage \(index + 1) von \(questions.count)").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            Spacer()
            ForEach(questions.indices, id: \.self) { position in
                Capsule()
                    .fill(position < index ? Theme.positive : (position == index ? Theme.accent : Theme.track))
                    .frame(width: position == index ? 18 : 8, height: 8)
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frage \(index + 1) von \(questions.count)")
    }

    private var questionCard: some View {
        let profile = known
        let answered = Set(question.fields.filter { $0.valueText(in: profile) != nil })
        let isLast = index == questions.count - 1
        return VStack(alignment: .leading, spacing: 14) {
            Text(question.title.uppercased()).font(.caption.weight(.heavy)).tracking(0.8).foregroundStyle(Theme.accent)
            Text(question.prompt).font(.title3.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 6) {
                ForEach(question.fields) { field in
                    FieldChip(field: field, profile: profile) { editing = field }
                }
            }
            .animation(reduceMotion ? nil : Theme.Motion.standard, value: answered)
            .sensoryFeedback(.selection, trigger: answered.count)

            if isTyping {
                TextField("Deine Antwort", text: $typed, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(12)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onChange(of: typed) { _, value in
                        typedAt = .now
                        if value.count > SpeechOnboardingService.maxCharacters { typed = String(value.prefix(SpeechOnboardingService.maxCharacters)) }
                    }
            } else {
                Text(speech.transcript.isEmpty ? "Ich höre zu …" : speech.transcript)
                    .font(.body)
                    .foregroundStyle(speech.transcript.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                    .animation(.default, value: speech.transcript)
            }
            if currentAnswer.isEmpty {
                Text("Zum Beispiel: \(question.example)").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .center) {
                if isNudging {
                    Label(currentAnswer.isEmpty ? "Weiß nicht? Pfeil tippen – weiter geht's" : "Fertig? Pfeil tippen – ich höre weiter zu",
                          systemImage: "arrow.right.circle.fill")
                        .font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                        .transition(.opacity)
                }
                Spacer()
                Button { advance() } label: {
                    if isInterpreting && isLast {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: isLast ? "checkmark" : "arrow.right").font(.title3.weight(.heavy))
                    }
                }
                .buttonStyle(.chunkyCircle(diameter: 58))
                .disabled(isAdvancing || isInterpreting)
                .accessibilityLabel(isLast ? "Fertig – auswerten" : "Nächste Frage")
            }
        }
        .padding(18)
        .cardSurface(highlighted: isNudging)
        // Pauses never end an answer: only the arrow moves on (a quiet hint after a longer pause).
        .accessibilityAction(named: "Nächste Frage") { advance() }
    }

    private var cardTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                              removal: .move(edge: .leading).combined(with: .opacity))
    }

    // MARK: Flow

    private func advance() {
        guard !isAdvancing else { return }
        isAdvancing = true
        Task {
            // A short grace period so the last spoken word still lands in this answer.
            if !isTyping { try? await Task.sleep(for: .milliseconds(250)) }
            let answer = isTyping ? typed.trimmingCharacters(in: .whitespacesAndNewlines) : speech.nextSegment()
            if !answer.isEmpty { answers[question] = answer }
            typed = ""
            isNudging = false
            isAdvancing = false
            if index + 1 < questions.count {
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Theme.Motion.step) { index += 1 }
            } else {
                speech.stop()
                onSubmit(answers, overrides)
            }
        }
    }

    /// Eight seconds without new words (or typing) → a quiet hint; the answer stays open until the arrow.
    private func watchForSilence() async {
        shownAt = .now
        isNudging = false
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            let last = max(shownAt, typedAt, isTyping ? shownAt : speech.lastActivity)
            let silent = Date().timeIntervalSince(last) >= 8
            if silent != isNudging {
                withAnimation(Theme.Motion.standard) { isNudging = silent }
            }
        }
    }
}

/// The running recording: live waveform, status and pause/resume.
struct RecorderBar: View {
    let speech: SpeechOnboardingService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(speech.isListening ? Theme.negative : Theme.border)
                .frame(width: 10, height: 10)
                .opacity(speech.isListening && !reduceMotion ? 0.5 + 0.5 * (speech.levels.last ?? 0) : 1)
            Waveform(levels: speech.levels, active: speech.isListening)
                .frame(height: 32)
            Button {
                if speech.isListening { speech.pause() } else { Task { await speech.start() } }
            } label: {
                Image(systemName: speech.isListening ? "pause.fill" : "mic.fill").font(.subheadline.weight(.heavy))
                    .frame(width: 40, height: 36)
            }
            .buttonStyle(.tile(corner: 12))
            .accessibilityLabel(speech.isListening ? "Aufnahme pausieren" : "Aufnahme fortsetzen")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .cardSurface(corner: 16)
        .overlay(alignment: .bottomLeading) {
            Label(speech.isListening ? (speech.isOnDevice ? "Ich höre zu – auf dem Gerät" : "Ich höre zu") : "Pausiert",
                  systemImage: "lock.fill")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .offset(x: 6, y: 18)
        }
        .padding(.bottom, 14)
    }
}

/// Asked before the voice onboarding starts: why the microphone and speech recognition are
/// needed, and that audio never leaves the device. The system dialogs follow on "Erlauben".
struct MicrophonePermissionCard: View {
    let onAllow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "mic.fill").font(.title2.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Darf die App zuhören?").font(.title3.weight(.heavy))
                    Text("Mikrofon & Spracherkennung").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Label("Nur während du die Aufnahme startest.", systemImage: "hand.tap.fill")
                Label("Die Sprache wird auf dem Gerät zu Text – Audio wird nie hochgeladen.", systemImage: "lock.fill")
                Label("Verwendet wird nur der Text (höchstens 500 Zeichen).", systemImage: "text.alignleft")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            Button(action: onAllow) { Label("Mikrofon erlauben", systemImage: "mic.fill") }
                .buttonStyle(.primary)
            Text("Danach fragt iOS zweimal nach – einmal für die Spracherkennung, einmal fürs Mikrofon.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .cardSurface()
    }
}

/// Calm bars in brand orange; flat when idle.
struct Waveform: View {
    let levels: [Double]
    let active: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(active ? Theme.accent : Theme.border)
                    .frame(width: 5, height: max(5, CGFloat(active ? level : 0) * 40))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.12), value: levels)
        .accessibilityHidden(true)
    }
}

// MARK: - Confirmation

struct ConfirmProfileView: View {
    @Binding var draft: OnboardingDraft
    let recognized: OnboardingProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(eyebrow: "\(recognized.recognizedCount) Angaben erkannt", title: "Habe ich dich richtig verstanden?",
                       message: "Tippe auf alles, was nicht stimmt. Nicht Erkanntes ist vorausgewählt und änderbar.")
            facts
            VStack(alignment: .leading, spacing: 10) {
                Text("Was du trainierst").font(.headline)
                SportPicker(sports: Binding(get: { draft.disciplines ?? [] }, set: { draft.disciplines = $0 }))
            }
            GoalExperienceFields(draft: $draft)
            PlaceRhythmFields(draft: $draft)
            if !draft.benchmarks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Erkannte Gewichte").font(.headline)
                    ForEach(draft.benchmarks) { benchmark in
                        if let exercise = ExerciseLibrary.exercise(id: benchmark.exerciseId) {
                            AnchorRow(exercise: exercise, unit: draft.units, benchmark: Binding(
                                get: { draft.benchmarks.first { $0.exerciseId == exercise.id } },
                                set: { value in
                                    draft.benchmarks.removeAll { $0.exerciseId == exercise.id }
                                    if let value { draft.benchmarks.append(value) }
                                }
                            ))
                        }
                    }
                }
            }
        }
    }

    /// Basics and endurance as chips (only what was recognised).
    private var facts: some View {
        let endurance = draft.endurance
        var items: [(String, String)] = []
        if let seconds = endurance.fiveKSeconds { items.append(("5 km in \(seconds / 60):\(String(format: "%02d", seconds % 60))", "figure.run")) }
        if let pushUps = endurance.maxPushUps { items.append(("\(pushUps) Liegestütze", "figure.strengthtraining.traditional")) }
        if let pullUps = endurance.maxPullUps { items.append(("\(pullUps) Klimmzüge", "figure.climbing")) }
        if let plank = endurance.plankSeconds { items.append(("Plank \(plank) s", "timer")) }
        return FlowLayout(spacing: 8) {
            ForEach(items, id: \.0) { item in fact(item.0, item.1) }
        }
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.subheadline.weight(.heavy))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .chunky(.selected, corner: 12, lip: 3)
    }
}

// MARK: - Final: live strength profile

struct FinalStrengthStep: View {
    @Binding var draft: OnboardingDraft
    let onStart: () -> Void
    @Environment(AppModel.self) private var model
    @State private var healthStatus: String?
    @State private var editing: MuscleGroup?

    var body: some View {
        let profile = draft.strengthProfile()
        VStack(alignment: .leading, spacing: 18) {
            StepHeader(eyebrow: "Dein Kraftprofil", title: "So stark bist du heute",
                       message: "Tippe auf einen Muskel: Level und ein konkretes Startgewicht – auch für Übungen, die du noch nie gemacht hast.")
            StrengthBodyMap(profile: profile, unit: draft.units, onEdit: { editing = $0 })
            StrengthExamples(profile: profile, unit: draft.units)
            StrengthExplanationCard(profile: profile, benchmarks: draft.benchmarks, experience: draft.experience,
                                    bodyWeightKnown: draft.weightKg != nil, hasAge: draft.age != nil, unit: draft.units)
            WeekPlanSummary(plan: PlanGenerator.generate(draft.planRequest, userId: UUID()), goals: draft.subGoals)
            LockScreenExplainer()
            if model.health.isAvailable {
                Card {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill").font(.title3).foregroundStyle(Theme.negative)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Schritte & Schlaf (optional)").font(.headline)
                            Text(healthStatus ?? "Nur diese zwei Werte, sie bleiben auf deinem Gerät.").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(draft.wantsHealth ? "Verbunden" : "Verbinden") {
                            Task {
                                do {
                                    try await model.health.requestAuthorization()
                                    draft.wantsHealth = true
                                    model.analytics.track(.healthkitConnected)
                                    healthStatus = "Verbunden – jederzeit in der Health-App änderbar."
                                } catch {
                                    healthStatus = "Apple Health konnte nicht verbunden werden."
                                }
                            }
                        }
                        .buttonStyle(.secondary)
                        .disabled(draft.wantsHealth)
                    }
                }
            }
            Button(action: onStart) {
                Label("Weiter", systemImage: "arrow.right")
            }
            .buttonStyle(.primary)
        }
        .sheet(item: $editing) { muscle in
            MuscleStrengthEditor(muscle: muscle, unit: draft.units, benchmarks: draft.benchmarks, bodyWeight: draft.weightKg,
                                 profileFor: { benchmarks, weight in
                                     var preview = draft
                                     preview.benchmarks = benchmarks
                                     preview.weightKg = weight
                                     return preview.strengthProfile()
                                 },
                                 onSave: { benchmarks, weight in
                                     draft.benchmarks = benchmarks
                                     draft.weightKg = weight
                                 })
        }
    }
}

/// An optional profile photo (camera or Photos) before the account step.
struct ProfilePhotoStep: View {
    var name: String
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            StepHeader(eyebrow: "Fast geschafft", title: "Dein Profilfoto",
                       message: "Optional – es erscheint in deinem Profil. Du kannst es jederzeit ändern.")
            ProfilePhotoPicker(userId: nil, name: name.isEmpty ? nil : name)
            Button(action: onContinue) { Label("Weiter", systemImage: "arrow.right") }
                .buttonStyle(.primary)
        }
    }
}

/// The very last step: save the progress with an account (Apple, Google, e-mail) – or go on
/// without one. The answers are stashed first and applied to whichever account starts.
struct SaveProgressStep: View {
    let onLocal: () -> Void
    let beforeAccount: () -> Void
    @Environment(AppModel.self) private var model
    @State private var showsEmail = false
    @State private var email = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var message: String?
    @FocusState private var field: Field?

    private enum Field { case email, password }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            StepHeader(eyebrow: "Letzter Schritt", title: "Sichere deinen Fortschritt",
                       message: "Mit einem Konto sind dein Plan und deine Werte auf jedem Gerät da – und nichts geht verloren.")
            if model.isCloudAvailable {
                SocialSignInButtons(beforeSignIn: beforeAccount)
                if showsEmail {
                    emailForm.transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    Button {
                        withAnimation(Theme.Motion.standard) { showsEmail = true }
                        field = .email
                    } label: {
                        Label("Mit E-Mail registrieren", systemImage: "envelope.fill")
                    }
                    .buttonStyle(.chunky(.neutral, size: .large))
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Rectangle().fill(Theme.border).frame(height: 2)
                    Text("oder").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    Rectangle().fill(Theme.border).frame(height: 2)
                }
                .padding(.vertical, 4)
            }
            Button(action: onLocal) { Text("Ohne Konto weiter") }
                .buttonStyle(.secondary)
                .frame(maxWidth: .infinity)
            Text("Dann bleibt alles nur auf diesem Gerät.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
    }

    private var emailForm: some View {
        VStack(spacing: 10) {
            TextField("E-Mail", text: $email)
                .textContentType(.emailAddress).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($field, equals: .email).submitLabel(.next).onSubmit { field = .password }
                .padding().cardSurface(corner: 14)
            SecureField("Passwort (mind. 8 Zeichen)", text: $password)
                .textContentType(.newPassword)
                .focused($field, equals: .password).submitLabel(.go).onSubmit(signUp)
                .padding().cardSurface(corner: 14)
            Button(action: signUp) {
                if isBusy { ProgressView().tint(.white) } else { Text("Konto erstellen") }
            }
            .buttonStyle(.primary)
            .disabled(isBusy || email.isEmpty || password.count < 8)
        }
    }

    private func signUp() {
        guard !isBusy else { return }
        beforeAccount()
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                if try await model.signUp(email: email, password: password) == .confirmationRequired {
                    message = "Fast fertig: Bestätige die E-Mail in deinem Postfach und melde dich dann an. Bis dahin kannst du ohne Konto weitermachen."
                }
                password = ""
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

/// The 2D body map in strength mode; tapping a muscle opens the in-map bubble (share of the
/// biological limit, main exercises with start weights, edit button).
struct StrengthBodyMap: View {
    let profile: StrengthProfile
    let unit: WeightUnit
    /// Exercise lines per muscle (signed in: own history first); default: from the profile.
    var lines: ((DetailMuscle) -> [MuscleInsight.Line])? = nil
    var onEdit: ((MuscleGroup) -> Void)? = nil
    @State private var selected: DetailMuscle?

    var body: some View {
        VStack(spacing: 12) {
            Card {
                MuscleMapView(profile: profile, height: 420, unit: unit, lines: lines, onEdit: onEdit, selected: $selected)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(BodyZone.allCases) { zone in
                        ChoiceChip(title: zone.displayName, isSelected: selected.map { zone.muscles.contains($0) } ?? false) {
                            withAnimation(Theme.Motion.focus) { selected = zone.muscles.first }
                        }
                    }
                }
            }
        }
    }
}

/// Concrete start weights for typical exercises – the proof that the profile works.
struct StrengthExamples: View {
    let profile: StrengthProfile
    let unit: WeightUnit

    var body: some View {
        let display = WeightDisplay(unit: unit)
        Card {
            HStack {
                SectionLabel("Deine Startgewichte – auch für Neues")
                Spacer()
            }
            HStack {
                Spacer()
                Text("8–12 Wdh.").frame(width: 82, alignment: .trailing)
                Text("1RM").frame(width: 64, alignment: .trailing)
            }
            .font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
            ForEach([MuscleGroup.chest, .back, .quads, .shoulders], id: \.self) { muscle in
                if let example = StrengthMap.example(for: muscle, profile: profile) {
                    let metrics = ExerciseStrength(exercise: example.exercise, profile: profile, best: nil)
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(example.exercise.title).font(.subheadline.weight(.semibold))
                            Text(example.source.displayName).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let range = metrics.rangeWeight, let oneRepMax = metrics.oneRepMax {
                            Text(display.load(range, exercise: example.exercise))
                                .font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                                .frame(width: 82, alignment: .trailing)
                            Text(display.load(WorkoutMath.roundNearest(oneRepMax, step: example.exercise.weightStep), exercise: example.exercise))
                                .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                                .frame(width: 64, alignment: .trailing)
                        } else {
                            Text("≈ \(display.load(example.weight, exercise: example.exercise)) × \(example.reps)")
                                .font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("8–12 Wiederholungen schaffst du mit diesem Gewicht auf jeden Fall – ab 12 geht es hoch.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// "Woher kommen deine Werte?" – how the inputs became the profile (onboarding + profile).
struct StrengthExplanationCard: View {
    let profile: StrengthProfile
    let benchmarks: [StrengthBenchmark]
    let experience: ExperienceLevel?
    let bodyWeightKnown: Bool
    let hasAge: Bool
    let unit: WeightUnit

    var body: some View {
        Card {
            HStack {
                SectionLabel("Woher kommen deine Werte?")
                Spacer()
                Image(systemName: "questionmark.circle.fill").foregroundStyle(Theme.accent)
            }
            let lines = StrengthMap.propagationLines(benchmarks: benchmarks, unit: unit)
            if lines.isEmpty {
                row("sparkles", "Noch keine Bestwerte: geschätzt aus deiner Erfahrung (\(experience?.quickName ?? "Einsteiger"))"
                    + (bodyWeightKnown ? " und deinem Körpergewicht." : " und einem Standard-Körpergewicht."))
            } else {
                ForEach(lines, id: \.self) { row("arrow.triangle.branch", $0) }
            }
            row("list.number", "Reihenfolge: dein Training → deine Angaben → Schätzung. Nach den ersten Sätzen rechnet die App mit deinem echten Training.")
            Divider()
            HStack {
                Text("Fitness-Fundament").font(.subheadline.weight(.semibold))
                Spacer()
                Text(profile.level.displayName).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
            }
            if let cardio = profile.endurance.cardioLevel {
                HStack {
                    Text("Ausdauer").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(cardio.displayName).font(.subheadline.weight(.heavy))
                }
            }
            Text(hasAge ? "Bio-Alter (Richtwert): mit 5 kurzen Fragen im Profil – nur eine grobe Orientierung."
                 : "Alle Werte sind Startpunkte – jeder ist im Training mit einem Tipp änderbar.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 22)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Profile → "Woher kommen deine Werte?": the same body map and explanation with live data.
struct StrengthOriginView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var editing: MuscleGroup?

    var body: some View {
        let profile = workout.strengthProfile
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StrengthBodyMap(profile: profile, unit: session.profile.units,
                                lines: { MuscleInsight.lines(for: $0, workout: workout, display: session.weightDisplay) },
                                onEdit: { editing = $0 })
                StrengthExamples(profile: profile, unit: session.profile.units)
                StrengthExplanationCard(profile: profile, benchmarks: session.profile.strengthBenchmarks ?? [],
                                        experience: session.profile.experience, bodyWeightKnown: !session.profiles.bodyWeights().isEmpty,
                                        hasAge: session.profile.birthYear != nil, unit: session.profile.units)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Woher kommen deine Werte?")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { SessionMuscleEditor(muscle: $0).environment(session).environment(workout) }
    }
}

/// One look at the lock screen during a workout: left what you did last time in this set,
/// right today's target. Shown once at the end of the onboarding.
struct LockScreenExplainer: View {
    var body: some View {
        Card {
            SectionLabel("Training auf dem Sperrbildschirm")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Bankdrücken").font(.subheadline.weight(.heavy))
                    Spacer()
                    Text("Satz 2 / 3").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("LETZTES MAL").font(.caption2.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
                        Text("80 × 8").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right").font(.caption.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text("HEUTE").font(.caption2.weight(.heavy)).foregroundStyle(Theme.accent)
                            Label("+1 Wdh.", systemImage: "arrow.up.right").font(.caption2.weight(.heavy)).foregroundStyle(Theme.positive)
                        }
                        Text("80 × 9").font(.system(size: 22, weight: .heavy, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    Label("Satz geschafft", systemImage: "checkmark").font(.caption.weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 32).background(Theme.positive, in: RoundedRectangle(cornerRadius: 10))
                    Image(systemName: "forward.end.fill").font(.caption.weight(.heavy))
                        .frame(width: 44, height: 32).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Beispiel: letztes Mal 80 Kilo mal 8, heute 80 Kilo mal 9, eine Wiederholung mehr")
            Text("Links siehst du, was du letztes Mal in diesem Satz geschafft hast, rechts dein Ziel für heute. ✓ speichert den Satz, ⏭ lässt ihn aus.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

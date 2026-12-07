import SwiftUI
import InstanTrainKit

/// "Mein Trainingsplan": locations, week path Mo–So, big LOS button, plan days.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var selectedPlanId: UUID?
    @State private var setup: SetupTarget?
    @State private var expandedDay: Int?
    @State private var adjusting: WeekTarget?
    @State private var explaining: PlanExplanation?

    /// Which plan and week the "Woche anpassen" sheet is for.
    struct WeekTarget: Identifiable {
        var plan: TrainingPlan
        var nextWeek: Bool
        var text = ""
        var scrollsToPreview = false
        var id: String { "\(plan.id)-\(nextWeek)" }
    }

    enum SetupTarget: Identifiable {
        case new, edit(TrainingPlan)
        var id: String {
            switch self {
            case .new: "new"
            case .edit(let plan): plan.id.uuidString
            }
        }
    }

    var body: some View {
        let _ = session.store.revision
        let plans = session.plans.plans().filter(\.isActive)
        let base = plans.first { $0.id == selectedPlanId } ?? session.plans.currentPlan() ?? plans.first
        // This week as it will be trained (an adapted week included); edits always go to `base`.
        let plan = base?.forWeek(of: .now)
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(plans) { item in
                                let sport = item.sports.first ?? .strength
                                ChoiceChip(title: item.sports == [.strength] ? item.location.displayName : sport.displayName,
                                           symbol: item.sports == [.strength] ? item.location.symbol : sport.symbol,
                                           isSelected: item.id == plan?.id) { selectedPlanId = item.id }
                            }
                            Button { setup = .new } label: {
                                Image(systemName: "plus").font(.subheadline.weight(.heavy)).frame(width: 41, height: 41)
                            }
                            .buttonStyle(.tile(corner: 14))
                            .accessibilityLabel("Weiteren Plan erstellen")
                        }
                    }

                    if let plan, let base {
                        let week = base.override(forWeekOf: .now)
                        let nextWeek = base.override(forWeekOf: Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now)
                        WeekPathView(plan: plan, completed: stats.completedWeekdays, isAdapted: week != nil)
                        if let week {
                            AdaptedWeekBanner(week: week, goals: session.weekGoals(for: base), title: "Diese Woche angepasst") {
                                adjusting = WeekTarget(plan: base, nextWeek: false)
                            } onReset: {
                                session.resetWeek(of: base, weekOf: .now)
                            }
                        }
                        LosButton(plan: plan, completed: stats.completedWeekdays)
                        HStack(spacing: 10) {
                            Button { adjusting = WeekTarget(plan: base, nextWeek: false) } label: {
                                Label("Woche anpassen", systemImage: "calendar.badge.clock")
                            }
                            .buttonStyle(.chunky(.training, size: .compact, fullWidth: true))
                            .accessibilityHint("Urlaub, Reise oder wenig Zeit – die Woche passt sich an, deine Ziele bleiben.")
                            Button { setup = .edit(base) } label: { Label("Plan ändern", systemImage: "slider.horizontal.3") }
                                .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                        }
                        if !workout.isActive {
                            Button { model.isEntryPresented = true } label: {
                                Label("Eigenes Training eintragen oder diktieren", systemImage: "mic.fill")
                            }
                            .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                        }
                        if let nextWeek {
                            AdaptedWeekBanner(week: nextWeek, goals: session.weekGoals(for: base), title: "Nächste Woche angepasst") {
                                adjusting = WeekTarget(plan: base, nextWeek: true)
                            } onReset: {
                                session.resetWeek(of: base, weekOf: Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now)
                            }
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Deine Woche").font(.title3.weight(.semibold))
                                Spacer()
                                Menu {
                                    Picker("Trainingsstil", selection: Binding(
                                        get: { base.style },
                                        set: { style in session.plans.save(base.applying(style, library: workout.catalog.all)) }
                                    )) {
                                        ForEach(TrainingStyle.allCases) { style in
                                            Text(style.displayName).tag(style)
                                        }
                                    }
                                } label: {
                                    Text(base.style == .fewToFailure ? "Bis Versagen" : "Volumen")
                                        .font(.caption.weight(.heavy)).foregroundStyle(Theme.training)
                                        .padding(.horizontal, 10).frame(height: 30)
                                }
                                .buttonStyle(.tile(corner: 15))
                                .frame(minHeight: 44)
                                .accessibilityLabel("Trainingsstil: \(base.style.displayName)")
                                Button {
                                    explaining = PlanExplanation.make(plan: plan, experience: session.profile.experience, phase: session.profile.goalPhase,
                                                                      library: workout.catalog.all)
                                } label: {
                                    Image(systemName: "questionmark").font(.subheadline.weight(.heavy))
                                        .foregroundStyle(Theme.training).frame(width: 30, height: 30)
                                }
                                .buttonStyle(.tile(corner: 15))
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Warum sieht mein Plan so aus?")
                            }
                            ForEach(plan.days) { day in
                                PlanDayCard(day: day, isExpanded: expandedDay == day.weekday,
                                            isDone: stats.completedWeekdays.contains(day.weekday)) {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        expandedDay = expandedDay == day.weekday ? nil : day.weekday
                                    }
                                }
                            }
                        }
                    } else {
                        Card {
                            EmptyHint(symbol: "calendar.badge.plus", title: "Noch kein Plan",
                                      message: "Sag uns, wo und wie oft du trainierst – die App baut daraus deinen Plan mit passenden Startgewichten.")
                            Button("Plan erstellen") { setup = .new }.buttonStyle(.primary)
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Mein Trainingsplan")
            .sheet(item: $adjusting) { target in
                WeekAdjustView(plan: target.plan, startsNextWeek: target.nextWeek, initialText: target.text,
                               scrollsToPreview: target.scrollsToPreview)
                    .environment(session).environment(workout)
            }
            .sheet(item: $explaining) { explanation in
                PlanExplanationView(explanation: explanation)
            }
            .onAppear(perform: openPreviewIfNeeded)
            .sheet(item: $setup) { target in
                switch target {
                case .new: PlanSetupFlow(existing: nil).environment(session).environment(workout)
                case .edit(let plan): PlanSetupFlow(existing: plan).environment(session).environment(workout)
                }
            }
        }
    }

    private func openPreviewIfNeeded() {
        #if DEBUG
        if model.opensPlanSetup {
            model.opensPlanSetup = false
            setup = .new
        }
        if model.opensPlanExplanation, let plan = session.plans.currentPlan() {
            model.opensPlanExplanation = false
            explaining = PlanExplanation.make(plan: plan, experience: session.profile.experience, library: workout.catalog.all)
        }
        guard let preview = model.weekAdjustPreview, let plan = session.plans.currentPlan() else { return }
        model.weekAdjustPreview = nil
        adjusting = WeekTarget(plan: plan, nextWeek: false, text: preview.text, scrollsToPreview: preview.scrolls)
        #endif
    }
}

/// Mo–So as connected nodes: ✓ done, planned, Pause; today highlighted. Adapted weeks show
/// their days in training blue (calisthenics days with their own symbol).
struct WeekPathView: View {
    let plan: TrainingPlan
    let completed: Set<Int>
    var isAdapted = false

    var body: some View {
        let today = TrainingPlan.weekday(of: .now)
        HStack(spacing: 0) {
            ForEach(1...7, id: \.self) { weekday in
                let planned = plan.day(for: weekday)
                let done = completed.contains(weekday)
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .fill(done ? Theme.positive : (planned != nil ? Theme.accentSoft : Theme.track))
                            .frame(width: weekday == today ? 44 : 36, height: weekday == today ? 44 : 36)
                        if weekday == today {
                            Circle().stroke(Theme.accent, lineWidth: 3.5).frame(width: 50, height: 50)
                        }
                        if done {
                            Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        } else if let planned {
                            Image(systemName: planned.workout.daySymbol)
                                .font(.caption.weight(.bold)).foregroundStyle(isAdapted ? Theme.training : Theme.accent)
                        } else {
                            Text("P").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(height: 52)
                    Text(PlanDay.shortName(weekday)).font(.caption.weight(weekday == today ? .bold : .regular))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(PlanDay.longName(weekday)): \(done ? "erledigt" : (planned?.workout.title ?? "Pause"))\(weekday == today ? ", heute" : "")")
            }
        }
        .background(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 3).padding(.horizontal, 24).offset(y: 25)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .cardSurface()
    }
}

/// The big round "LOS" button for today (or the next planned day).
struct LosButton: View {
    let plan: TrainingPlan
    let completed: Set<Int>
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let today = TrainingPlan.weekday(of: .now)
        let day = plan.day(for: today) ?? plan.days.first { $0.weekday > today } ?? plan.days.first
        HStack(spacing: 18) {
            Button {
                if workout.isActive { model.isWorkoutPresented = true } else if let day { model.start(day.workout) }
            } label: {
                VStack(spacing: 0) {
                    Image(systemName: workout.isActive ? "play.fill" : "bolt.fill").font(.headline)
                    Text(workout.isActive ? "WEITER" : "LOS").font(.title2.weight(.black))
                }
            }
            .buttonStyle(.chunkyCircle(diameter: 104))
            .firstStepBadge(!session.isDone(.workout, photos: model.photos))
            .sensoryFeedback(.impact(weight: .medium), trigger: workout.isActive)
            .accessibilityLabel(workout.isActive ? "Training fortsetzen" : "Training starten")
            VStack(alignment: .leading, spacing: 4) {
                if workout.isActive {
                    Text("Training läuft").font(.headline)
                } else if let day {
                    Text(day.weekday == today ? "Heute" : (completed.contains(today) ? "Nächstes" : "Heute Pause · nächstes"))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(day.workout.title).font(.title3.weight(.semibold))
                    Text(day.workout.subtitle(minutes: day.workout.estimatedMinutes(exercise: workout.catalog.exercise(id:))))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct PlanDayCard: View {
    let day: PlanDay
    let isExpanded: Bool
    let isDone: Bool
    let onToggle: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onToggle) {
                HStack {
                    Image(systemName: day.workout.daySymbol).font(.headline).foregroundStyle(Theme.accent).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PlanDay.longName(day.weekday)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(day.workout.title).font(.headline)
                    }
                    Spacer()
                    if isDone { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive) }
                    Image(systemName: "chevron.down").rotationEffect(.degrees(isExpanded ? 180 : 0)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isExpanded {
                if let blocks = day.workout.blocks {
                    SessionBlocksList(blocks: blocks)
                    if let last = workout.lastSportActivity(for: day.workout) { LastSessionLine(activity: last) }
                }
                ForEach(day.workout.exercises) { planned in
                    if let exercise = workout.catalog.exercise(id: planned.exerciseId) {
                        PlannedExerciseRow(planned: planned, exercise: exercise)
                    }
                }
                Button { model.start(day.workout) } label: {
                    Label(day.workout.isSession ? "Diese Einheit starten" : "Dieses Training starten", systemImage: "play.fill")
                }
                .buttonStyle(.secondary)
                .disabled(workout.isActive && !day.workout.isSession)
            }
        }
        .padding(14)
        .cardSurface()
    }
}

/// Create or adjust a plan: sport first, then place and equipment, rhythm, favourites, goals.
struct PlanSetupFlow: View {
    let existing: TrainingPlan?
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OnboardingDraft()
    @State private var step: Step = .mode
    @State private var preview: TrainingPlan?
    @State private var mode: PlanBuildMode = .automatic
    /// The self-built days ("Selbst bauen").
    @State private var customDays: [CustomPlanDay] = []
    @State private var customName = ""

    enum Step: Hashable { case mode, sport, place, schedule, build, favorites, goals, summary }

    /// Self-built: place → days → exercises per day. Automatic: favourite lifts only matter with weight-training days.
    private var steps: [Step] {
        if mode == .custom { return [.mode, .place, .schedule, .build, .summary] }
        return [.mode, .sport, .place, .schedule] + (draft.hasLiftingDays ? [.favorites] : []) + [.goals, .summary]
    }

    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ChunkyProgressBar(value: Double(index + 1) / Double(steps.count), height: 14).padding(.horizontal)
                ScrollView {
                    Group {
                        switch step {
                        case .mode: PlanModeStep(mode: $mode)
                        case .build:
                            CustomPlanBuildStep(days: $customDays, name: $customName, catalog: workout.catalog) { name, muscle, equipment in
                                let custom = session.profiles.customExercise(name: name, muscleGroup: muscle, equipment: equipment)
                                workout.reloadHistory()
                                return custom.definition
                            }
                        case .sport: PlanSportStep(draft: $draft)
                        case .place: PlanLocationStep(draft: $draft)
                        case .schedule: PlanScheduleStep(draft: $draft)
                        case .favorites: PlanPreferencesStep(draft: $draft)
                        case .goals: PlanGoalsStep(draft: $draft)
                        case .summary:
                            VStack(alignment: .leading, spacing: 20) {
                                StepHeader(eyebrow: "Zusammenfassung", title: "Dein Plan",
                                           message: mode == .custom
                                               ? "Genau so, wie du ihn gebaut hast. Startgewichte kommen aus deinem Training und Kraftprofil – jeder Wert bleibt im Training änderbar."
                                               : draft.hasLiftingDays
                                               ? "Startgewichte kommen aus deinem Training und deinem Kraftprofil – du kannst jeden Wert im Training ändern."
                                               : "Jede Einheit ist in Blöcke aufgeteilt – Tempo und Umfang passen sich deinem Niveau an.")
                                if let preview { PlanPreview(plan: preview) }
                            }
                        }
                    }
                    .padding()
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                }
                HStack {
                    if index > 0 {
                        Button("Zurück") { withAnimation(Theme.Motion.step) { step = steps[index - 1] } }
                            .buttonStyle(.secondary)
                    }
                    Button(step == .summary ? "Plan speichern" : "Weiter") { next() }
                        .buttonStyle(.primary)
                        .disabled((step == .schedule && draft.weekdays.isEmpty) || (step == .sport && (draft.disciplines ?? []).isEmpty)
                                  || (step == .build && !CustomPlanBuilder.isComplete(customDays)))
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(existing == nil ? "Plan erstellen" : "Plan anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .onAppear(perform: load)
        }
    }

    private func next() {
        if step == .summary {
            if mode == .custom {
                session.plans.save(customPlan().applying(draft.style, library: workout.catalog.all))
            } else {
                session.createPlan(from: draft.planRequest, replacing: existing)
            }
            if session.profile.goalPhase != draft.goal {
                session.updateProfile { $0.goalPhase = draft.goal; $0.goalPhaseStartedAt = .now }
            }
            dismiss()
            return
        }
        withAnimation(Theme.Motion.step) {
            step = steps[min(index + 1, steps.count - 1)]
            if step == .build {
                customDays = CustomPlanBuilder.days(for: draft.weekdays, keeping: customDays)
            }
            if step == .summary {
                preview = mode == .custom
                    ? customPlan()
                    : PlanGenerator.generate(draft.planRequest, userId: session.user.id, library: workout.catalog.all, usage: workout.usage)
            }
        }
    }

    private func customPlan() -> TrainingPlan {
        CustomPlanBuilder.plan(name: customName, userId: session.user.id, location: draft.location, equipment: draft.equipment,
                               sessionMinutes: draft.sessionMinutes, days: customDays, library: workout.catalog.all,
                               replacing: existing)
    }

    private func load() {
        let profile = session.profile
        draft.experience = profile.experience ?? .underOneYear
        draft.goal = profile.goalPhase
        draft.injuries = profile.injuries ?? []
        draft.subGoals = profile.subGoals ?? [.muscle]
        draft.endurance = profile.endurance ?? EnduranceBenchmarks()
        draft.disciplines = profile.disciplines ?? [.strength]
        if let existing {
            // Editing: start with the exercises as they are – every day can be changed by hand.
            customDays = CustomPlanBuilder.days(from: existing)
            customName = existing.name
            if existing.isSelfBuilt { mode = .custom }
            draft.style = existing.style
            draft.disciplines = existing.sports
            draft.location = existing.location
            draft.equipment = Set(existing.equipment)
            draft.weekdays = existing.weekdays
            draft.sessionMinutes = existing.sessionMinutes
            draft.subGoals = existing.subGoals
            draft.preferredExerciseIds = existing.preferredExerciseIds
            draft.split = existing.split
            // A fixed rest is the same on every exercise of the plan.
            let rests = Set(existing.days.flatMap { $0.workout.exercises.map(\.restSeconds) })
            if rests.count == 1, let only = rests.first, let fixed = only, [60, 120, 180].contains(fixed) { draft.restSeconds = fixed }
        } else if let current = session.plans.currentPlan() {
            // A second plan: probably another location.
            draft.location = current.location == .gym ? .home : .gym
            draft.equipment = draft.location.defaultEquipment
            draft.weekdays = current.weekdays
            draft.sessionMinutes = current.sessionMinutes
        }
    }
}

/// "Diese Woche angepasst · Urlaub" with the goals that stay and quick edit/reset.
struct AdaptedWeekBanner: View {
    let week: WeekOverride
    let goals: [SubGoal]
    let title: String
    let onEdit: () -> Void
    let onReset: () -> Void

    var body: some View {
        let sessions = week.days.filter { day in week.availability.contains { $0.weekday == day.weekday } }
        let gym = week.availability.filter { $0.setting == .gym }.count
        let bodyweight = week.availability.filter { $0.setting == .bodyweight }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: week.reason?.symbol ?? "calendar.badge.clock")
                    .font(.headline).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Theme.training, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(week.reason.map { "\(title) · \($0.displayName)" } ?? title).font(.headline)
                    Text([gym > 0 ? "\(gym)× Gym" : nil, bodyweight > 0 ? "\(bodyweight)× Körpergewicht" : nil,
                          sessions.isEmpty ? "Pause" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !goals.isEmpty {
                Label("Ziele bleiben: \(goals.map(\.displayName).joined(separator: " · "))", systemImage: "lock.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button("Ändern", action: onEdit).buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                Button("Normaler Plan", action: onReset).buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                    .accessibilityHint("Setzt die Woche auf deinen normalen Plan zurück")
            }
        }
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.training, lineWidth: 2))
    }
}

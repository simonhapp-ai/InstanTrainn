import SwiftUI
import InstanTrainKit

/// "Heute": everything relevant at a glance. Top: streak, strength development, profile.
/// Then "Hi …" with the coach bubble, today's workout with LOS (not on rest days – the coach says
/// "Heute ist Pause"), the strength summary and the quiet "Dein Tag" box (sleep, food, steps,
/// weight, feeling → regeneration).
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var sleepHours: Double?
    @State private var steps: Double?
    @State private var isSettingUpPlan = false
    @State private var setupSheet: SetupSheet?
    @AppStorage("home.setupCard.dismissed") private var isSetupDismissed = false

    enum SetupSheet: String, Identifiable {
        case personal, strength
        var id: String { rawValue }
    }

    var body: some View {
        // While a workout runs (or its summary is open), Heute *is* the workout – no full-screen cover.
        if workout.isActive || workout.lastSummary != nil {
            ActiveWorkoutView()
        } else {
            dashboard
        }
    }

    private var dashboard: some View {
        let _ = session.store.revision
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)
        // This week as it will be trained (an adapted holiday week included).
        let plan = session.plans.currentPlan()?.forWeek(of: .now)
        let weeklyGoal = max(1, plan?.days.count ?? 3)
        let trend = stats.trend(history: workout.history, plannedPerWeek: plan?.days.count)
        let streak = session.dailyStreak()

        return NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CoachCard(message: CoachEngine.home(coachContext(plan: plan, stats: stats, goal: weeklyGoal, trend: trend.trend)))

                    if HomeLayout.showsTrainingCard(plan: plan, isWorkoutActive: workout.isActive) {
                        TodayHeroCard(plan: plan, stats: stats, onSetup: { isSettingUpPlan = true })
                    }

                    let openSteps = session.openFirstSteps(photos: model.photos)
                    if !openSteps.isEmpty {
                        FirstStepsCard(open: openSteps, onSelect: open)
                    }

                    NavigationLink { StrengthProfileView() } label: { StrengthSummaryCard(plan: plan) }
                        .buttonStyle(.plain)

                    WellbeingCard(sleepHours: sleepHours, steps: steps, onConnectHealth: connectHealth)
                        .id("dayCard")

                    if !isSetupDismissed, let missing = missingSetup {
                        SetupCard(missing: missing, onOpen: { setupSheet = $0 }) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { isSetupDismissed = true }
                        }
                    }

                    SyncStatusLabel(status: session.sync.status)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding()
            }
            .onAppear {
                #if DEBUG
                if model.scrollsToDayCard {
                    model.scrollsToDayCard = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo("dayCard", anchor: .top) }
                }
                #endif
            }
            }
            .background(Theme.background)
            .navigationTitle(greeting)
            .toolbar {
                if #available(iOS 26, *) {
                    // Own capsules instead of the shared glass pill, so nothing gets clipped.
                    ToolbarItem(placement: .topBarLeading) {
                        StreakBadge(streak: streak) { model.isActivityCalendarPresented = true }
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarLeading) {
                        StrengthTrendBadge(change: session.strengthTrend()) { model.selectedTab = .progress }
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        StreakBadge(streak: streak) { model.isActivityCalendarPresented = true }
                        StrengthTrendBadge(change: session.strengthTrend()) { model.selectedTab = .progress }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.isProfilePresented = true } label: {
                        ProfileAvatar(image: model.photos.image(for: session.user.id), name: session.profile.displayName, size: 34)
                            .firstStepBadge(!session.isDone(.photo, photos: model.photos))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Profil")
                }
            }
            .task { await loadHealth() }
            .refreshable {
                await session.sync.syncNow()
                await loadHealth()
            }
            .sheet(isPresented: $isSettingUpPlan) {
                PlanSetupFlow(existing: nil).environment(session).environment(workout)
            }
            .sheet(item: $setupSheet) { sheet in
                switch sheet {
                case .personal:
                    NavigationStack {
                        PersonalDataView()
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { setupSheet = nil } } }
                    }
                    .environment(session)
                case .strength:
                    StrengthEditorView().environment(session).environment(workout)
                }
            }
        }
    }

    /// A first step from the checklist: go where it happens.
    private func open(_ step: FirstStep) {
        switch step {
        case .workout: model.startTodaysWorkout()
        case .bodyMap, .article: model.selectedTab = .understand
        case .photo: model.isProfilePresented = true
        }
    }

    private var greeting: String {
        if let name = session.profile.displayName, !name.isEmpty { return "Hi \(name)" }
        return DateText.greeting()
    }

    private func coachContext(plan: TrainingPlan?, stats: WeekStats, goal: Int, trend: WeekTrend) -> CoachEngine.HomeContext {
        let today = TrainingPlan.weekday(of: .now)
        let next = plan?.days.first { $0.weekday > today } ?? plan?.days.first
        return CoachEngine.HomeContext(
            isWorkoutActive: workout.isActive,
            trainedToday: stats.completedWeekdays.contains(today),
            plannedTodayTitle: plan?.day(for: today)?.workout.title,
            nextPlanned: next.map { "\(PlanDay.longName($0.weekday)) – \($0.workout.title)" },
            sessionsThisWeek: stats.sessionsThisWeek,
            weeklyGoal: plan == nil ? 0 : goal,
            trend: trend
        )
    }

    /// Progressive disclosure: details the short onboarding skipped.
    private var missingSetup: Set<SetupSheet>? {
        let profile = session.profile
        var missing = Set<SetupSheet>()
        if profile.sex == nil || profile.birthYear == nil || session.profiles.bodyWeights().isEmpty { missing.insert(.personal) }
        if (profile.strengthBenchmarks ?? []).isEmpty && workout.history.isEmpty { missing.insert(.strength) }
        return missing.isEmpty ? nil : missing
    }

    // MARK: Apple Health (steps + sleep, only shown here)

    private func connectHealth() {
        Task {
            try? await session.health.requestAuthorization()
            session.analytics.track(.healthkitConnected)
            await loadHealth()
        }
    }

    private func loadHealth() async {
        guard session.health.hasRequestedAuthorization else { return }
        steps = await session.health.todaySteps()
        let nights = await session.health.sleep(nights: 1)
        sleepHours = nights.last.flatMap { $0.hoursAsleep > 0 ? $0.hoursAsleep : nil }
    }
}

/// "Dein Tag": the quiet regeneration picture. Header: the coach in today's feeling colour inside a
/// ring of the five signals (feeling, food, weight, steps, sleep), the feeling in big type, "x/5
/// Signale", one bar per signal and the regeneration level (tap for the why). Below: four picture
/// tiles – missing ones are dashed with "+ Eintragen". Food later fills itself from tracker apps.
struct WellbeingCard: View {
    let sleepHours: Double?
    let steps: Double?
    let onConnectHealth: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLoggingWeight = false
    @State private var isLoggingSleep = false
    @State private var showsWhy = false

    private struct Signal: Identifiable {
        let id: String
        let color: Color
        let isPresent: Bool
    }

    var body: some View {
        let checkIn = session.checkIn()
        let sleep = sleepHours ?? session.manualSleep()
        let weight = session.latestBodyWeight
        let healthConnected = session.health.hasRequestedAuthorization
        let feelingColor = checkIn?.feeling.color ?? Theme.accent
        let signals = [
            Signal(id: "Gefühl", color: feelingColor, isPresent: checkIn != nil),
            Signal(id: "Essen", color: Theme.accent, isPresent: checkIn?.food != nil),
            Signal(id: "Gewicht", color: Theme.gold, isPresent: weight != nil),
            Signal(id: "Schritte", color: Theme.training, isPresent: steps != nil),
            Signal(id: "Schlaf", color: Theme.night, isPresent: sleep != nil),
        ]
        let present = signals.filter(\.isPresent).count
        let level = Recovery.level(sleepHours: sleep, feeling: checkIn?.feeling, food: checkIn?.food,
                                   hardSetsLast48h: session.hardSetsLast48h())
        Card {
            HStack(alignment: .center, spacing: 14) {
                Button { model.isCheckInPresented = true } label: {
                    ZStack(alignment: .bottomTrailing) {
                        ProgressRing(value: Double(present), total: 5, color: feelingColor, lineWidth: 6) {
                            CoachMark(mood: checkIn?.feeling == .strong ? .proud : (checkIn == nil ? .calm : .happy),
                                      size: 50, tint: feelingColor)
                        }
                        .frame(width: 78, height: 78)
                        Image(systemName: checkIn?.feeling.symbol ?? "questionmark")
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(Color.black.opacity(0.78))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.gold))
                            .background(Circle().fill(Theme.goldEdge).offset(y: 2))
                            .offset(x: 4, y: 2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(checkIn.map { "Gefühl heute: \($0.feeling.displayName). Ändern" } ?? "Wie geht's dir heute? Check-in")

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center) {
                        SectionLabel("Dein Tag")
                        Spacer(minLength: 6)
                        Button {
                            withAnimation(reduceMotion ? nil : Theme.Motion.standard) { showsWhy.toggle() }
                        } label: {
                            HStack(spacing: 4) {
                                Text(level.shortName)
                                Image(systemName: "chevron.down").font(.caption2.weight(.black))
                                    .rotationEffect(.degrees(showsWhy ? 180 : 0))
                            }
                            .font(.caption.weight(.heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(level.color))
                            .background(Capsule().fill(level.color.edge(0.3)).offset(y: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Regeneration: \(level.displayName)")
                        .accessibilityHint("Zeigt, woraus sich das ergibt")
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(checkIn?.feeling.displayName ?? "Wie geht's dir?")
                            .font(.title2.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(present)/5 Signale").font(.subheadline.weight(.heavy)).monospacedDigit()
                            .foregroundStyle(feelingColor)
                    }
                    HStack(spacing: 5) {
                        ForEach(signals) { signal in
                            Group {
                                if signal.isPresent {
                                    Capsule().fill(signal.color)
                                } else {
                                    Capsule().strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                                }
                            }
                            .frame(height: 8)
                            .accessibilityLabel("\(signal.id): \(signal.isPresent ? "da" : "fehlt")")
                        }
                    }
                }
            }

            if showsWhy {
                Text(why(sleep: sleep, checkIn: checkIn, level: level))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Menu {
                    ForEach(FoodStatus.allCases) { status in
                        Button(status.displayName) { session.saveFood(status) }
                    }
                } label: {
                    DayTile(symbol: "carrot.fill", tint: Theme.accent, accent: Theme.positive, title: "Essen",
                            value: checkIn?.food?.displayName)
                }
                .buttonStyle(.plain)
                Button { isLoggingWeight = true } label: {
                    DayTile(symbol: "scalemass.fill", tint: Theme.gold, title: "Gewicht",
                            value: weight.map(session.weightDisplay.bodyWeight))
                }
                .buttonStyle(.plain)
                Button { if !healthConnected { onConnectHealth() } } label: {
                    DayTile(symbol: "shoeprints.fill", tint: Theme.training, title: "Schritte",
                            value: steps.map { Int($0).formatted() }, missingAction: healthConnected ? "Keine Daten" : "Verbinden")
                }
                .buttonStyle(.plain)
                Button {
                    if healthConnected || sleep != nil { isLoggingSleep = true } else { onConnectHealth() }
                } label: {
                    DayTile(symbol: "moon.stars.fill", tint: Theme.night, accent: Theme.gold, title: "Schlaf",
                            value: sleep.map(hoursText), missingAction: healthConnected ? "Eintragen" : "Verbinden")
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $isLoggingWeight) { LogBodyWeightView().environment(session) }
        .sheet(isPresented: $isLoggingSleep) { LogSleepView(initial: sleep ?? 7.5).environment(session) }
    }

    private func why(sleep: Double?, checkIn: DailyCheckIn?, level: Recovery.Level) -> String {
        var parts: [String] = []
        parts.append(sleep.map { "\(Recovery.Sleep(hours: $0).displayName) (\(hoursText($0)))" } ?? "Schlaf unbekannt")
        parts.append(checkIn.map { "Gefühl: \($0.feeling.displayName)" } ?? "noch kein Check-in")
        if let food = checkIn?.food { parts.append("Essen: \(food.displayName)") }
        parts.append("\(session.hardSetsLast48h()) Sätze in 48 h")
        return "\(level.displayName) – " + parts.joined(separator: " · ")
    }

    private func hoursText(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return "\(minutes / 60):\(String(format: "%02d", minutes % 60)) h"
    }
}

/// One signal of "Dein Tag" as a picture tile; missing ones are dashed with "+ Eintragen".
struct DayTile: View {
    let symbol: String
    let tint: Color
    var accent: Color?
    let title: String
    let value: String?
    var missingAction = "Eintragen"

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, tint: tint, accent: accent, size: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                if let value {
                    Text(value).font(.title3.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    Text("+ \(missingAction)").font(.headline.weight(.heavy)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.background))
        .overlay {
            if value == nil {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.borderEdge, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border, lineWidth: 1.5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value ?? missingAction)")
    }
}

/// Sleep typed by hand when Apple Health has none – stays on this device.
struct LogSleepView: View {
    let initial: Double
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 7.5

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                IconTile(symbol: "moon.stars.fill", tint: Theme.night, accent: Theme.gold, size: 72)
                Text(String(format: "%.1f h", hours).replacingOccurrences(of: ".", with: ","))
                    .font(.system(size: 48, weight: .heavy, design: .rounded)).monospacedDigit()
                HStack(spacing: 12) {
                    Button { hours = max(0, hours - 0.5) } label: { Image(systemName: "minus").frame(width: 56, height: 48) }
                        .buttonStyle(.tile(corner: 14))
                        .accessibilityLabel("Eine halbe Stunde weniger")
                    Button { hours = min(16, hours + 0.5) } label: { Image(systemName: "plus").frame(width: 56, height: 48) }
                        .buttonStyle(.tile(corner: 14))
                        .accessibilityLabel("Eine halbe Stunde mehr")
                }
                .font(.title3.weight(.heavy))
                Text("Bleibt auf diesem Gerät – wie deine Apple-Health-Daten.").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Theme.background)
            .navigationTitle("Schlaf letzte Nacht")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        session.setManualSleep(hours)
                        dismiss()
                    }
                }
            }
            .onAppear { hours = initial }
        }
        .presentationDetents([.medium])
    }
}

/// Today's workout with the big LOS button – one tap starts it with prefilled weights.
struct TodayHeroCard: View {
    let plan: TrainingPlan?
    let stats: WeekStats
    let onSetup: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        Card {
            HStack {
                SectionLabel("Trainingsphase")
                Spacer()
                Text(phaseText).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if let plan {
                LosButton(plan: plan, completed: stats.completedWeekdays)
                if !workout.isActive {
                    Button { model.isEntryPresented = true } label: {
                        Label("Eigenes Training eintragen oder diktieren", systemImage: "mic.fill")
                    }
                    .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                }
            } else if workout.isActive {
                Button("Training fortsetzen") { model.isWorkoutPresented = true }.buttonStyle(.primary)
            } else {
                Text("Noch kein Trainingsplan").font(.title3.weight(.semibold))
                Text("Erstelle in einer Minute deinen Plan – oder trainiere heute frei.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button { onSetup() } label: { Label("Plan erstellen", systemImage: "plus") }
                        .buttonStyle(.primary)
                    Button("Frei trainieren") { model.isStartWorkoutPresented = true }
                        .buttonStyle(.secondary)
                }
                Button { model.isEntryPresented = true } label: {
                    Label("Training eintragen oder diktieren", systemImage: "mic.fill")
                }
                .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
            }
        }
    }

    private var phaseText: String {
        let profile = session.profile
        var text = profile.goalPhase.displayName
        if let start = profile.goalPhaseStartedAt {
            let calendar = Calendar.current
            let week = max(1, (calendar.dateComponents([.weekOfYear], from: start, to: .now).weekOfYear ?? 0) + 1)
            if let end = profile.goalEndDate {
                let total = max(week, calendar.dateComponents([.weekOfYear], from: start, to: end).weekOfYear ?? week)
                text += " · Woche \(week) von \(total)"
            } else {
                text += " · Woche \(week)"
            }
        }
        return text
    }
}

/// "Mach die App genauer": the details the short onboarding skipped, one tap each, dismissable.
struct SetupCard: View {
    let missing: Set<HomeView.SetupSheet>
    let onOpen: (HomeView.SetupSheet) -> Void
    let onDismiss: () -> Void

    var body: some View {
        Card {
            HStack {
                SectionLabel("Genauere Startgewichte")
                Spacer()
                Button("Später", action: onDismiss).font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Zwei Minuten, die jede Gewichtsempfehlung genauer machen. Alles optional.")
                .font(.subheadline).foregroundStyle(.secondary)
            if missing.contains(.personal) {
                setupRow("person.fill", "Über dich", "Geschlecht, Alter, Körpergewicht") { onOpen(.personal) }
            }
            if missing.contains(.strength) {
                setupRow("bolt.heart.fill", "Kraft & Ausdauer", "2–3 Bestwerte, z. B. Bankdrücken") { onOpen(.strength) }
            }
        }
    }

    private func setupRow(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 32, height: 32)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "Deine Kraft": the profile the app uses for every exercise.
struct StrengthSummaryCard: View {
    let plan: TrainingPlan?
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let profile = workout.strengthProfile
        let display = session.weightDisplay
        Card {
            HStack {
                SectionLabel("Deine Kraft")
                Spacer()
                Text(profile.level.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            ForEach(StrengthRegion.allCases) { region in
                StrengthBar(label: region.displayName, symbol: region.symbol, index: profile.regionIndex(region))
            }
            if let cardio = profile.endurance.cardioLevel, let vo2 = profile.endurance.vo2max {
                Label("Ausdauer: \(cardio.displayName) · VO2max ≈ \(Int(vo2))", systemImage: "heart.fill")
                    .font(.subheadline)
            }
            Divider()
            Text("So wendet die App das an").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(examples) { exercise in
                HStack {
                    Text(exercise.title).font(.subheadline)
                    Spacer()
                    Text(StartText.text(workout.suggestedStart(for: exercise), exercise: exercise, display: display))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            if profile.measuredDomainCount == 0 {
                Text("Noch geschätzt aus deiner Erfahrung. Trag ein paar Bestwerte ein oder trainiere – dann wird es genauer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Exercises of the next planned workout, otherwise popular ones.
    private var examples: [ExerciseDefinition] {
        let planned = plan?.days.first?.workout.exercises.compactMap { workout.catalog.exercise(id: $0.exerciseId) } ?? []
        let fallback = ["Incline Dumbbell Press", "Lat Pulldown", "Leg Press"].compactMap(ExerciseLibrary.exercise(named:))
        return Array((planned.isEmpty ? fallback : planned).prefix(3))
    }
}

/// Formats a starting suggestion: "≈ 26 kg / hand × 10", "18 Wdh.", "45 s".
enum StartText {
    static func text(_ suggestion: StartingSuggestion, exercise: ExerciseDefinition, display: WeightDisplay) -> String {
        guard let reps = suggestion.reps else { return "–" }
        let prefix = suggestion.isEstimate ? "≈ " : ""
        if let weight = suggestion.weight, weight > 0 { return "\(prefix)\(display.load(weight, exercise: exercise)) × \(reps)" }
        return exercise.unitType == .duration ? "\(prefix)\(reps) s" : "\(prefix)\(reps) Wdh."
    }
}

struct LogBodyWeightView: View {
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    TextField("80,5", text: $text)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.trailing)
                        .focused($focused)
                        .accessibilityLabel("Körpergewicht")
                    Text(session.profile.units.symbol).font(.title2).foregroundStyle(.secondary)
                }
                Button("Speichern") {
                    if let kg = session.weightDisplay.kilograms(from: text), kg > 20 {
                        session.logBodyWeight(kg)
                        dismiss()
                    }
                }
                .buttonStyle(.primary)
                .disabled((session.weightDisplay.kilograms(from: text) ?? 0) <= 20)
            }
            .padding()
            .navigationTitle("Körpergewicht")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}

/// Which training card Home shows.
enum HomeLayout {
    /// The "Trainingsphase" card with LOS: not on a rest day of the plan (the coach bubble says
    /// "Heute ist Pause" there). Without a plan it invites to create one; a running workout always shows.
    static func showsTrainingCard(plan: TrainingPlan?, isWorkoutActive: Bool, now: Date = .now) -> Bool {
        guard let plan, !isWorkoutActive else { return true }
        return plan.day(for: TrainingPlan.weekday(of: now)) != nil
    }
}

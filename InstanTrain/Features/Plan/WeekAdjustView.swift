import SwiftUI
import InstanTrainKit

/// "Woche anpassen": say or tap what is different (holiday, only body weight, fewer days) –
/// the app rebuilds that week around it. The goals stay exactly as they are.
struct WeekAdjustView: View {
    let plan: TrainingPlan
    var startsNextWeek = false
    var initialText = ""
    /// Screenshots: jump to the preview after loading.
    var scrollsToPreview = false

    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var nextWeek = false
    @State private var text = ""
    @State private var wish = WeekWish()
    @State private var reason: WeekReason?
    @State private var availability: [DayAvailability] = []
    @State private var bars: Set<AvailableEquipment> = []
    @State private var minutes = 60
    @State private var result: WeekPlanner.Result?
    @State private var didLoad = false
    @FocusState private var isTyping: Bool

    private var weekDate: Date {
        nextWeek ? Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now : .now
    }

    private var editable: [Int] { session.editableWeekdays(weekOf: weekDate) }
    private var existing: WeekOverride? { plan.override(forWeekOf: weekDate) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    weekPicker
                    wishCard
                    daysCard
                    GoalsKeptCard(goals: session.weekGoals(for: plan), phase: session.profile.goalPhase)
                    if let result {
                        WeekPreview(result: result, catalog: workout.catalog, plan: plan)
                            .id("preview")
                            .transition(.opacity)
                    }
                }
                .padding()
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: availability)
            }
            .task {
                guard scrollsToPreview else { return }
                try? await Task.sleep(for: .milliseconds(1_500))
                proxy.scrollTo("preview", anchor: .top)
            }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationTitle("Woche anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") { isTyping = false }
                }
            }
            .onAppear(perform: load)
        }
    }

    // MARK: Sections

    private var weekPicker: some View {
        HStack(spacing: 10) {
            ForEach([false, true], id: \.self) { next in
                Button {
                    guard nextWeek != next else { return }
                    nextWeek = next
                    loadWeek()
                } label: {
                    VStack(spacing: 2) {
                        Text(next ? "Nächste Woche" : "Diese Woche").font(.subheadline.weight(.heavy))
                        Text(Self.range(of: next ? Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now : .now))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.tile(selected: nextWeek == next, corner: 14))
                .accessibilityAddTraits(nextWeek == next ? .isSelected : [])
            }
        }
    }

    private var wishCard: some View {
        Card {
            SectionLabel("Was ist anders?")
            TextField("z. B. Urlaub: nur 2× Gym, sonst Calisthenics. Im Park gibt es eine Klimmzugstange.",
                      text: $text, axis: .vertical)
                .lineLimit(2...5)
                .focused($isTyping)
                .font(.body)
                .padding(12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: text) { _, new in apply(WeekWishParser.parse(new)) }
                .accessibilityHint("Beschreibe die Woche – du kannst auch mit dem Mikrofon der Tastatur diktieren.")
            if wish.isEmpty {
                Label("Tippen oder diktieren – die Tage unten passen sich an.", systemImage: "mic.fill")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(wish.labels, id: \.self) { label in
                        Label(label, systemImage: "checkmark")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.accentSoft, in: Capsule())
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Verstanden: \(wish.labels.joined(separator: ", "))")
            }
            FlowLayout(spacing: 8) {
                ForEach(WeekReason.allCases) { item in
                    ChoiceChip(title: item.displayName, symbol: item.symbol, isSelected: reason == item) {
                        reason = reason == item ? nil : item
                    }
                }
            }
        }
    }

    private var daysCard: some View {
        Card {
            HStack {
                SectionLabel("Deine Tage")
                Spacer()
                Text("Tippen zum Wechseln").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { weekday in
                    DaySettingTile(weekday: weekday, setting: setting(for: weekday), isEditable: editable.contains(weekday),
                                   isTrained: !nextWeek && session.trainedWeekdays().contains(weekday),
                                   gymLabel: plan.location == .gym ? "Gym" : "Normal") {
                        cycle(weekday)
                    }
                }
            }
            HStack(spacing: 14) {
                legend(.gym, plan.location == .gym ? "Gym" : "Normal")
                legend(.bodyweight, "Körpergewicht")
                legend(.rest, "Pause")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            if availability.contains(where: { $0.setting == .bodyweight }) {
                Text("Was gibt es an Körpergewicht-Tagen?").font(.subheadline.weight(.semibold)).padding(.top, 4)
                FlowLayout(spacing: 8) {
                    ForEach([AvailableEquipment.pullUpBar, .dipBars]) { item in
                        ChoiceChip(title: item.displayName, isSelected: bars.contains(item)) {
                            if bars.contains(item) { bars.remove(item) } else { bars.insert(item) }
                            recompute()
                        }
                    }
                }
            }
            Text("Zeit pro Training").font(.subheadline.weight(.semibold)).padding(.top, 4)
            HStack(spacing: 6) {
                ForEach([30, 45, 60, 75, 90], id: \.self) { value in
                    Button { minutes = value; recompute() } label: {
                        Text("\(value)").font(.subheadline.weight(.heavy)).monospacedDigit().frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.tile(selected: minutes == value, corner: 12))
                    .accessibilityLabel("\(value) Minuten")
                    .accessibilityAddTraits(minutes == value ? .isSelected : [])
                }
            }
        }
    }

    private func legend(_ setting: DaySetting, _ title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: setting.symbol).foregroundStyle(setting == .rest ? Color.secondary : Theme.training)
            Text(title)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Button {
                save()
            } label: {
                Label(existing == nil ? "Woche übernehmen" : "Änderung übernehmen", systemImage: "checkmark")
            }
            .buttonStyle(.primary)
            .disabled(result == nil || editable.isEmpty)
            if existing != nil {
                Button("Normalen Plan wiederherstellen") {
                    session.resetWeek(of: plan, weekOf: weekDate)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Theme.background.opacity(0.97).ignoresSafeArea(edges: .bottom))
    }

    // MARK: State

    private func setting(for weekday: Int) -> DaySetting? {
        availability.first { $0.weekday == weekday }?.setting
    }

    private func cycle(_ weekday: Int) {
        guard let index = availability.firstIndex(where: { $0.weekday == weekday }) else { return }
        availability[index].setting = switch availability[index].setting {
        case .gym: .bodyweight
        case .bodyweight: .rest
        case .rest: .gym
        }
        recompute()
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        nextWeek = startsNextWeek
        loadWeek()
        if !initialText.isEmpty { text = initialText }
    }

    /// Defaults for the chosen week: the stored adaptation, or the normal plan days.
    private func loadWeek() {
        let days = editable
        if let existing {
            availability = days.map { DayAvailability(weekday: $0, setting: existing.setting(for: $0) ?? .rest) }
            bars = Set(existing.bodyweightEquipment)
            minutes = existing.sessionMinutes
            reason = existing.reason
        } else {
            availability = days.map { DayAvailability(weekday: $0, setting: plan.day(for: $0) != nil ? .gym : .rest) }
            minutes = plan.sessionMinutes
        }
        if !wish.isEmpty { apply(wish) } else { recompute() }
    }

    private func apply(_ parsed: WeekWish) {
        wish = parsed
        if parsed.nextWeek && !nextWeek {
            nextWeek = true
            loadWeek()
            return
        }
        if let parsedReason = parsed.reason { reason = parsedReason }
        bars.formUnion(parsed.equipment)
        if let parsedMinutes = parsed.sessionMinutes { minutes = [30, 45, 60, 75, 90].min { abs($0 - parsedMinutes) < abs($1 - parsedMinutes) } ?? parsedMinutes }
        let shapesDays = parsed.gymSessions != nil || parsed.bodyweightSessions != nil || parsed.totalSessions != nil
            || parsed.onlyBodyweight || parsed.mentionsBodyweight || !parsed.explicitDays.isEmpty
        if shapesDays {
            withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
                availability = parsed.availability(planWeekdays: plan.weekdays, editable: editable)
            }
        }
        recompute()
    }

    private func request() -> WeekPlanner.Request {
        session.weekRequest(plan: plan, weekOf: weekDate, availability: availability, bodyweightEquipment: bars, sessionMinutes: minutes)
    }

    private func recompute() {
        let next = session.adaptWeek(request())
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { result = next }
    }

    private func save() {
        let request = request()
        session.saveWeek(request, result: result ?? session.adaptWeek(request), weekOf: weekDate, reason: reason)
        dismiss()
    }

    static func range(of date: Date) -> String {
        let start = TrainingPlan.weekStart(of: date)
        let end = Calendar.current.date(byAdding: .day, value: 6, to: start) ?? start
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(DateText.locale)
        return "\(start.formatted(style)) – \(end.formatted(style))"
    }
}

/// One day: Gym / Körpergewicht / Pause as a 3D key. Training is blue.
struct DaySettingTile: View {
    let weekday: Int
    let setting: DaySetting?
    let isEditable: Bool
    let isTrained: Bool
    var gymLabel = "Gym"
    let action: () -> Void

    private var palette: ChunkyPalette {
        guard isEditable, let setting else { return .disabled }
        switch setting {
        case .gym: return .training
        case .bodyweight: return ChunkyPalette(face: Theme.cardBackground, edge: Theme.trainingEdge, label: Theme.training, outline: Theme.training)
        case .rest: return .neutral
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(PlanDay.shortName(weekday)).font(.caption.weight(.heavy))
                Image(systemName: isTrained ? "checkmark" : (setting?.symbol ?? "minus"))
                    .font(.subheadline.weight(.bold))
                    .frame(height: 20)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(.chunky(palette, size: .compact, fullWidth: true))
        .disabled(!isEditable)
        .accessibilityLabel(PlanDay.longName(weekday))
        .accessibilityValue(isTrained ? "schon trainiert" : (isEditable ? (setting == .gym ? gymLabel : setting?.displayName ?? "") : "vorbei"))
        .accessibilityHint(isEditable ? "Wechselt zwischen \(gymLabel), Körpergewicht und Pause" : "")
        .sensoryFeedback(.selection, trigger: setting)
    }
}

/// The goals of the plan, shown locked: an adapted week never changes them.
struct GoalsKeptCard: View {
    let goals: [SubGoal]
    let phase: GoalPhase

    var body: some View {
        Card {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundStyle(Theme.accent)
                Text("Deine Ziele bleiben").font(.headline)
            }
            FlowLayout(spacing: 6) {
                pill(phase.displayName, symbol: "flag.fill")
                ForEach(goals) { goal in pill(goal.displayName, symbol: goal.symbol) }
            }
            Text("Nur Tage und Übungen ändern sich – deine Schwerpunkte haben Vorrang.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func pill(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.heavy))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.track, in: Capsule())
    }
}

/// Before → after: focus coverage, volume per muscle, the new days with swaps, and why.
struct WeekPreview: View {
    let result: WeekPlanner.Result
    let catalog: ExerciseCatalog
    let plan: TrainingPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            coverageCard
            musclesCard
            ForEach(result.days) { day in dayCard(day) }
            if !result.notes.isEmpty {
                Card {
                    SectionLabel("Warum so?")
                    ForEach(result.notes, id: \.self) { note in
                        Label { Text(note).font(.subheadline).fixedSize(horizontal: false, vertical: true) } icon: {
                            Image(systemName: "lightbulb.fill").foregroundStyle(Theme.gold)
                        }
                    }
                }
            }
        }
    }

    private var focusTitle: String {
        let focus = result.focusMuscles
        if Set(focus).isSuperset(of: WeekPlanner.upperBody) { return "Oberkörper-Fokus" }
        if Set(focus).isSuperset(of: WeekPlanner.lowerBody) { return "Beine-&-Po-Fokus" }
        return focus.isEmpty ? "Wochenvolumen" : focus.map(\.displayName).joined(separator: ", ")
    }

    private var coverageCard: some View {
        let value = result.focusCoverage
        let color = value >= 0.85 ? Theme.positive : (value >= 0.6 ? Theme.gold : Theme.negative)
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Theme.track, lineWidth: 10)
                Circle().trim(from: 0, to: min(1, value))
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((value * 100).rounded())) %").font(.headline.weight(.heavy)).monospacedDigit()
                    .contentTransition(.numericText(value: value))
            }
            .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text(value >= 0.85 ? "Auf Kurs" : (value >= 0.6 ? "Fast auf Kurs" : "Leichte Woche"))
                    .font(.title3.weight(.heavy))
                Text("\(focusTitle): so viel deines üblichen Trainings bleibt diese Woche drin.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(highlighted: value >= 0.85)
        .accessibilityElement(children: .combine)
    }

    private var musclesCard: some View {
        let focus = Set(result.focusMuscles)
        let muscles = MuscleGroup.allCases
            .filter { (result.usualVolume[$0] ?? 0) > 0 || (result.newVolume[$0] ?? 0) > 0 }
            .sorted { lhs, rhs in
                focus.contains(lhs) != focus.contains(rhs) ? focus.contains(lhs) : (result.usualVolume[lhs] ?? 0) > (result.usualVolume[rhs] ?? 0)
            }
        let maximum = muscles.map { max(result.usualVolume[$0] ?? 0, result.newVolume[$0] ?? 0) }.max() ?? 1
        return Card {
            HStack {
                SectionLabel("Sätze pro Muskel")
                Spacer()
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        Rectangle().fill(Theme.ink).frame(width: 2.5, height: 11)
                        Text("üblich")
                    }
                    HStack(spacing: 4) {
                        Capsule().fill(Theme.training).frame(width: 14, height: 7)
                        Text("diese Woche")
                    }
                }
                .font(.caption2.weight(.heavy))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            ForEach(muscles, id: \.self) { muscle in
                WeekVolumeRow(name: muscle.displayName, isFocus: focus.contains(muscle),
                                usual: result.usualVolume[muscle] ?? 0, new: result.newVolume[muscle] ?? 0, maximum: maximum)
            }
        }
    }

    private func dayCard(_ day: PlanDay) -> some View {
        let isBodyweight = day.workout.title.hasPrefix("Calisthenics")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: isBodyweight ? DaySetting.bodyweight.symbol : DaySetting.gym.symbol)
                    .font(.headline).foregroundStyle(Theme.training)
                    .frame(width: 36, height: 36)
                    .background(Theme.training.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(PlanDay.longName(day.weekday)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(day.workout.title).font(.headline)
                }
                Spacer()
                Text("ca. \(day.workout.estimatedMinutes(exercise: catalog.exercise(id:))) min")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            ForEach(day.workout.exercises) { planned in
                if let exercise = catalog.exercise(id: planned.exerciseId) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(exercise.title).font(.subheadline.weight(.semibold))
                            if let from = result.swaps.first(where: { $0.weekday == day.weekday && $0.to == planned.exerciseId }),
                               let original = catalog.exercise(id: from.from) {
                                Label("statt \(original.title)", systemImage: "arrow.triangle.swap")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if result.extras.contains(where: { $0.weekday == day.weekday && $0.exerciseId == planned.exerciseId }) {
                                Label("extra für deinen Fokus", systemImage: "plus.circle.fill")
                                    .font(.caption).foregroundStyle(Theme.positive)
                            }
                        }
                        Spacer()
                        Text("\(planned.sets) × \(planned.repMin)–\(planned.repMax)")
                            .font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(14)
        .cardSurface()
    }
}

/// Usual sets (marker) vs. this week (blue bar).
struct WeekVolumeRow: View {
    let name: String
    let isFocus: Bool
    let usual: Double
    let new: Double
    let maximum: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.subheadline.weight(isFocus ? .heavy : .semibold))
                if isFocus { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.gold) }
                Spacer()
                Text("\(Self.sets(usual)) → \(Self.sets(new))").font(.caption.weight(.bold)).monospacedDigit()
                    .foregroundStyle(new + 0.5 < usual ? Color.secondary : Theme.training)
            }
            GeometryReader { proxy in
                let scale = proxy.size.width / max(1, maximum)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.training).frame(width: max(new > 0 ? 8 : 0, new * scale))
                    Rectangle().fill(Theme.ink).frame(width: 2.5, height: 14).offset(x: min(proxy.size.width - 2, usual * scale) - 1)
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name)\(isFocus ? ", Fokus" : "")")
        .accessibilityValue("üblich \(Self.sets(usual)) Sätze, diese Woche \(Self.sets(new))")
    }

    static func sets(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }
}

import SwiftUI
import InstanTrainKit

// Sports beyond the gym: the "Was willst du trainieren?" step, session blocks in the plan and the
// runner for a run / ride / Hyrox session. Strength days keep the normal workout flow.

// MARK: - Choosing the sports

/// Sports as 3D tiles. The order of taps is the priority (1 = most days).
struct SportPicker: View {
    @Binding var sports: [TrainingDiscipline]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(TrainingDiscipline.offered) { sport in
                    let rank = sports.firstIndex(of: sport)
                    Button { toggle(sport) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                Image(systemName: sport.symbol).font(.title2.weight(.bold)).foregroundStyle(Theme.accent)
                                Spacer(minLength: 4)
                                if let rank, sports.count > 1 {
                                    Text("\(rank + 1)").font(.caption.weight(.black)).monospacedDigit().foregroundStyle(.white)
                                        .frame(width: 24, height: 24)
                                        .background(Theme.accent, in: Circle())
                                }
                            }
                            Text(sport.displayName).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.8)
                            Text(sport.detail).font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    }
                    .buttonStyle(.tile(selected: rank != nil))
                    .accessibilityLabel("\(sport.displayName), \(sport.detail)")
                    .accessibilityValue(rank.map { sports.count > 1 ? "ausgewählt, Priorität \($0 + 1)" : "ausgewählt" } ?? "")
                    .accessibilityAddTraits(rank != nil ? .isSelected : [])
                    .sensoryFeedback(.selection, trigger: rank)
                }
            }
            Text(footnote).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footnote: String {
        guard let first = sports.first else { return "Wähle mindestens eine Sportart." }
        return sports.count > 1
            ? "Die Reihenfolge zählt: \(first.displayName) bekommt die meisten Tage."
            : "Beides möglich: Gym & Gewichte plus Hyrox-Tage mit Läufen und Stationen."
    }

    private func toggle(_ sport: TrainingDiscipline) {
        withAnimation(Theme.Motion.standard) {
            if let index = sports.firstIndex(of: sport) { sports.remove(at: index) } else { sports.append(sport) }
        }
    }
}

/// First step of the plan setup (and the tap onboarding): what is trained.
struct PlanSportStep: View {
    @Binding var draft: OnboardingDraft
    var eyebrow = "Trainingsplan"

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(eyebrow: eyebrow, title: "Was trainierst du?",
                       message: "Gym, Hyrox oder beides. Danach geht es darum, wo du trainierst und was du dort hast.")
            SportPicker(sports: Binding(get: { draft.disciplines ?? [] }, set: { draft.disciplines = $0 }))
        }
    }
}

extension OnboardingDraft {
    /// Weight training of any kind (gym days, calisthenics, Hyrox/team-sport strength days).
    var hasStrengthDays: Bool { sports.contains { [.strength, .calisthenics, .hyrox, .teamSport].contains($0) } }
    /// Exercise choice and favourite lifts matter.
    var hasLiftingDays: Bool { sports.contains { [.strength, .calisthenics].contains($0) } }
}

// MARK: - Sessions in the plan

/// The blocks of a run / ride / Hyrox session: "Intervalle · 6 × 3 min · hart · 2 min Pause".
struct SessionBlocksList: View {
    let blocks: [SessionBlock]
    var current: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(color(block.intensity)).frame(width: 9, height: 9)
                        .opacity(current.map { index < $0 ? 0.35 : 1 } ?? 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(block.title).font(.subheadline.weight(index == current ? .heavy : .semibold))
                            .strikethrough(current.map { index < $0 } ?? false)
                        Text(block.summary).font(.caption).foregroundStyle(.secondary)
                        if let note = block.note {
                            Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    if let current, index < current {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func color(_ intensity: SessionIntensity) -> Color {
        switch intensity {
        case .easy: Theme.positive
        case .moderate: Theme.training
        case .hard: Theme.accent
        case .max: Theme.negative
        }
    }
}

extension PlannedWorkout {
    /// "Laufen · ca. 45 min" / "6 Übungen · ca. 60 min".
    func subtitle(minutes: Int) -> String {
        isSession ? "\(sport.displayName) · ca. \(minutes) min" : "\(exercises.count) Übungen · ca. \(minutes) min"
    }

    /// Symbol for the week path and the day cards.
    var daySymbol: String {
        if discipline == .calisthenics || title.hasPrefix("Calisthenics") { return DaySetting.bodyweight.symbol }
        return isSession ? sport.symbol : "dumbbell.fill"
    }
}

/// "Letztes Mal: 5,2 km · 31 min · 5:58 min/km".
struct LastSessionLine: View {
    let activity: SportActivity

    var body: some View {
        let parts = [activity.distanceText, "\(activity.minutes) min", activity.paceText].compactMap { $0 }
        Label("Letztes Mal: \(parts.joined(separator: " · "))", systemImage: "clock.arrow.circlepath")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }
}

// MARK: - Running a session

/// Follow a session block by block: timed blocks count down (intervals switch to the recovery
/// on their own), untimed ones (stations, sprints) are ticked off. At the end the user notes
/// time, distance and effort – saved locally first, then synced.
struct SportSessionView: View {
    let planned: PlannedWorkout
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()
    @State private var blockIndex = 0
    @State private var repeatsDone = 0
    @State private var isRecovering = false
    @State private var phaseStartedAt = Date()
    @State private var phaseChanges = 0
    @State private var isFinishing = false
    @State private var confirmsDiscard = false

    private var blocks: [SessionBlock] { planned.blocks ?? [] }
    private var block: SessionBlock? { blocks.indices.contains(blockIndex) ? blocks[blockIndex] : nil }
    private var isComplete: Bool { blockIndex >= blocks.count }

    /// Length of the running phase in seconds (nil = ticked off by hand).
    private var phaseSeconds: Double? {
        guard let block else { return nil }
        if isRecovering { return block.recoveryMinutes.map { $0 * 60 } }
        return block.minutes.map { $0 * 60 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let block { currentCard(block) } else { doneCard }
                    CardSection("Ablauf") { SessionBlocksList(blocks: blocks, current: blockIndex) }
                }
                .padding()
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                Button { isFinishing = true } label: { Label("Einheit beenden", systemImage: "flag.checkered") }
                    .buttonStyle(isComplete ? .chunky(.success, size: .large, fullWidth: true) : .chunky(.neutral, size: .large, fullWidth: true))
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    .background(Theme.background)
            }
            .navigationTitle(planned.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        if Date().timeIntervalSince(startedAt) > 60 { confirmsDiscard = true } else { dismiss() }
                    }
                }
            }
            .confirmationDialog("Einheit verwerfen?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { dismiss() }
                Button("Weitermachen", role: .cancel) {}
            } message: {
                Text("Die bisherige Zeit wird nicht gespeichert.")
            }
            .sheet(isPresented: $isFinishing) {
                SportFinishSheet(planned: planned, startedAt: startedAt, blocksDone: min(blockIndex, blocks.count)) {
                    isFinishing = false
                    dismiss()
                }
                .environment(workout)
            }
            .task(id: phaseKey) { await runPhaseTimer() }
            .sensoryFeedback(.impact(weight: .heavy), trigger: phaseChanges)
            .sensoryFeedback(.success, trigger: isComplete)
            .onAppear {
                startedAt = .now
                phaseStartedAt = .now
                UIApplication.shared.isIdleTimerDisabled = true
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    // MARK: Pieces

    private var header: some View {
        Card {
            HStack(spacing: 14) {
                Image(systemName: planned.sport.symbol).font(.title.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Theme.training, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(planned.sport.displayName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(startedAt, style: .timer).font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
                        .accessibilityLabel("Dauer")
                }
                Spacer(minLength: 0)
            }
            if let last = workout.lastSportActivity(for: planned) { LastSessionLine(activity: last) }
        }
    }

    private func currentCard(_ block: SessionBlock) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Block \(blockIndex + 1) von \(blocks.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if block.repeats > 1 {
                    Text("\(min(repeatsDone + 1, block.repeats)) / \(block.repeats)").font(.caption.weight(.heavy)).monospacedDigit()
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.accentSoft, in: Capsule())
                }
            }
            Text(isRecovering ? "Pause – locker" : block.title).font(.title2.weight(.heavy))
            Text(isRecovering ? "Gleich geht es weiter: \(block.title)" : block.summary)
                .font(.subheadline).foregroundStyle(.secondary)
            if !isRecovering, let note = block.note {
                Text(note).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.training)
            }
            if let seconds = phaseSeconds {
                PhaseCountdown(start: phaseStartedAt, seconds: seconds, tint: isRecovering ? Theme.positive : Theme.accent)
                    .frame(maxWidth: .infinity)
            }
            Button { completePhase() } label: {
                Label(buttonTitle(block), systemImage: isRecovering ? "forward.fill" : "checkmark")
            }
            .buttonStyle(isRecovering ? .chunky(.neutral, size: .large, fullWidth: true) : .chunky(.success, size: .large, fullWidth: true))
            .accessibilityHint(phaseSeconds == nil ? "" : "Der Timer schaltet auch von selbst weiter.")
        }
        .padding(16)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
            .strokeBorder(isRecovering ? Theme.positive : Theme.training, lineWidth: 2))
        .animation(reduceMotion ? nil : Theme.Motion.focus, value: phaseKey)
    }

    private var doneCard: some View {
        Card {
            Label("Alle Blöcke geschafft", systemImage: "checkmark.seal.fill").font(.title3.weight(.heavy)).foregroundStyle(Theme.positive)
            Text("Trag noch kurz Zeit und Strecke ein – dann ist die Einheit gespeichert.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func buttonTitle(_ block: SessionBlock) -> String {
        if isRecovering { return "Pause überspringen" }
        if block.repeats > 1 { return "Runde \(repeatsDone + 1) geschafft" }
        return "Geschafft"
    }

    // MARK: Phases

    private var phaseKey: String { "\(blockIndex)-\(repeatsDone)-\(isRecovering)" }

    /// Timed phases end on their own (intervals → recovery → next round).
    private func runPhaseTimer() async {
        guard let seconds = phaseSeconds else { return }
        let remaining = phaseStartedAt.addingTimeInterval(seconds).timeIntervalSinceNow
        if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
        guard !Task.isCancelled else { return }
        completePhase()
    }

    private func completePhase() {
        guard let block else { return }
        withAnimation(reduceMotion ? nil : Theme.Motion.step) {
            phaseChanges += 1
            phaseStartedAt = .now
            if isRecovering {
                isRecovering = false
                return
            }
            repeatsDone += 1
            if repeatsDone < block.repeats {
                isRecovering = (block.recoveryMinutes ?? 0) > 0
            } else {
                repeatsDone = 0
                isRecovering = false
                blockIndex += 1
            }
        }
    }
}

/// Ring that empties over the phase, with the remaining time in the middle.
struct PhaseCountdown: View {
    let start: Date
    let seconds: Double
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = min(seconds, max(0, context.date.timeIntervalSince(start)))
            let remaining = Int((seconds - elapsed).rounded(.up))
            ProgressRing(value: seconds - elapsed, total: seconds, color: tint, lineWidth: 14) {
                Text("\(remaining / 60):\(String(format: "%02d", remaining % 60))")
                    .font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
            }
            .frame(width: 150, height: 150)
            .accessibilityElement()
            .accessibilityLabel("Noch \(remaining / 60) Minuten \(remaining % 60) Sekunden")
        }
    }
}

/// Time, distance and effort of the finished session.
struct SportFinishSheet: View {
    let planned: PlannedWorkout
    let startedAt: Date
    let blocksDone: Int
    let onSaved: () -> Void
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = ""
    @State private var kilometres = ""
    @State private var effort = 5

    private static let efforts: [Int] = [3, 5, 7, 9]

    private var hasDistance: Bool { [.running, .endurance, .hyrox].contains(planned.sport) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CardSection("Deine Einheit") {
                        CardRow(title: "Dauer") {
                            TextField("0", text: $minutes).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                                .font(.body.weight(.heavy)).monospacedDigit().frame(width: 80)
                            Text("min").foregroundStyle(.secondary)
                        }
                        if hasDistance {
                            CardRow(title: "Strecke", showsDivider: pace != nil) {
                                TextField("optional", text: $kilometres).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                    .font(.body.weight(.heavy)).monospacedDigit().frame(width: 100)
                                Text("km").foregroundStyle(.secondary)
                            }
                            if let pace {
                                CardRow(title: "Pace", showsDivider: false) {
                                    Text(pace).font(.body.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.training)
                                }
                            }
                        }
                    }
                    CardSection("Wie anstrengend?") {
                        SegmentTiles(options: Self.efforts, title: Self.effortName, selection: $effort)
                    }
                    Text("Wird zuerst auf dem Gerät gespeichert und zählt für deine Serie und die Woche.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Einheit speichern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Speichern", action: save).disabled(durationSeconds <= 0) }
            }
            .onAppear {
                minutes = "\(max(1, Int((Date().timeIntervalSince(startedAt) / 60).rounded())))"
            }
        }
        .presentationDetents([.medium, .large])
    }

    static func effortName(_ value: Int) -> String {
        switch value {
        case ...3: "Locker"
        case ...5: "Mittel"
        case ...7: "Hart"
        default: "Maximal"
        }
    }

    private var durationSeconds: Int { (Int(minutes) ?? 0) * 60 }

    private var meters: Int? {
        Double(kilometres.replacingOccurrences(of: ",", with: ".")).map { Int(($0 * 1_000).rounded()) }.flatMap { $0 > 0 ? $0 : nil }
    }

    private var pace: String? { activity.paceText }

    private var activity: SportActivity {
        SportActivity(userId: workout.repository.userId, discipline: planned.sport, title: planned.title, startedAt: startedAt,
                      durationSeconds: durationSeconds, distanceMeters: hasDistance ? meters : nil, effort: effort,
                      plannedWorkoutId: planned.id, blocksCompleted: blocksDone, blocksPlanned: planned.blocks?.count)
    }

    private func save() {
        workout.logSportActivity(activity)
        dismiss()
        onSaved()
    }
}

// MARK: - History

/// Runs, rides and Hyrox sessions in the history ("Verlauf"), newest first. Hidden without any.
struct SportHistoryCard: View {
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let activities = Array(workout.sportActivities().prefix(8))
        if !activities.isEmpty {
            CardSection("Ausdauer & Sport") {
                ForEach(Array(activities.enumerated()), id: \.element.id) { index, activity in
                    HStack(spacing: 12) {
                        Image(systemName: activity.discipline.symbol).font(.headline).foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Theme.training, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(activity.title).font(.subheadline.weight(.bold))
                            Text(DateText.relativeDay(activity.startedAt)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text([activity.distanceText, "\(activity.minutes) min"].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline.weight(.heavy)).monospacedDigit()
                            if let pace = activity.paceText {
                                Text(pace).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if index < activities.count - 1 { Rectangle().fill(Theme.border).frame(height: 1.5) }
                }
            }
        }
    }
}

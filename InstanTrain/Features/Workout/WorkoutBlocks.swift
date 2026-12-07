import SwiftUI
import InstanTrainKit

// MARK: 1 · Übung

/// What you train and where. Normally: name, "wo", a plain explanation of the muscle and the athlete
/// with the trained muscles. The same block takes the second job in place – alternatives
/// ("Wechseln") or a voice/photo change (listening → reading → proposal). Three keys below.
struct ExerciseFocusCard: View {
    let entry: WorkoutExerciseEntry
    let exercise: ExerciseDefinition
    let flow: ExerciseChangeFlow

    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingAlternatives = UserDefaults.standard.string(forKey: "uiPreview") == "workout-switch"
    @State private var isShowingAllAlternatives = false

    private var motion: Animation? { reduceMotion ? nil : Theme.Motion.standard }

    var body: some View {
        Card {
            Group {
                if isShowingAlternatives {
                    AlternativesGrid(current: exercise) {
                        isShowingAllAlternatives = true
                    } onSwitch: { alternative in
                        withAnimation(motion) { _ = workout.switchExercise(to: alternative) }
                        isShowingAlternatives = false
                    }
                } else {
                    switch flow.phase {
                    case .idle: explanation
                    case .listening: listening
                    case .camera:
                        MachinePhotoField { image in
                            Task { await flow.read(photo: image, library: workout.catalog.all, gemini: session.gemini) }
                        } onCancel: {
                            flow.cancel()
                        }
                    case .photoConsent: photoConsent
                    case .working(let text): working(text)
                    case .proposal(let proposal): proposalView(proposal)
                    case .notFound(let message): notFound(message)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
            .transition(.opacity)
            keys
        }
        .animation(motion, value: flow.phase)
        .animation(motion, value: isShowingAlternatives)
        .sheet(isPresented: $isShowingAllAlternatives) { SwitchExerciseView(current: exercise) }
        // No silence timer: pauses while thinking are fine – only "Fertig" ends the recording.
    }

    // MARK: Normal: explanation

    private var explanation: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.title).font(.title2.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.75)
                    if let record = workout.records[entry.id]?.last {
                        PRBadge(record: record)
                            .id(workout.latestRecordSetId)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.55), value: workout.latestRecordSetId)
                WhereRow(exercise: exercise)
                Text(exercise.plainExplanation)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                MuscleChips(exercise: exercise)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MuscleGroupGraphic(exercise: exercise)
                .frame(width: 128, height: 190)
        }
    }

    // MARK: Change: listening · working · proposal · not found

    private var listening: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Ich höre zu …", systemImage: "waveform").font(.headline).foregroundStyle(Theme.accent)
                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
            Text(flow.speech.transcript.isEmpty
                 ? "Sag z. B. „Schrägbankdrücken mit 30 Kilo“ oder „an der Maschine, Sitz 4“."
                 : flow.speech.transcript)
                .font(.title3.weight(.semibold))
                .foregroundStyle(flow.speech.transcript.isEmpty ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button("Fertig", systemImage: "checkmark") { Task { await finishListening() } }
                    .buttonStyle(.chunky(.primary, size: .compact))
                Button("Abbrechen") { flow.cancel() }
                    .buttonStyle(.chunky(.neutral, size: .compact))
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// With a photo the field stays the photo, the progress sits on it.
    @ViewBuilder private func working(_ text: String) -> some View {
        if let photo = flow.photo {
            PhotoPanel(photo: photo) {
                VStack(spacing: 8) {
                    ProgressView().tint(.white)
                    Text(text).font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 176)
        }
    }

    /// Asked once, inside the block: may the photo go to the AI?
    private var photoConsent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let photo = flow.photo {
                PhotoPanel(photo: photo, height: 150) { EmptyView() }
            }
            HStack(alignment: .top, spacing: 10) {
                IconTile(symbol: "sparkles", tint: Theme.accent, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Am Schild steht nichts, was ich kenne.").font(.headline)
                    Text("Darf die KI (Google Gemini) sich das Foto ansehen? Gesichter machen wir vorher auf deinem Gerät unkenntlich, das Foto wird verkleinert und nicht gespeichert.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Button("Erlauben", systemImage: "checkmark") {
                    Task { await flow.answerPhotoConsent(true, library: workout.catalog.all, gemini: session.gemini) }
                }
                .buttonStyle(.chunky(.primary, size: .compact))
                Button("Nur auf dem Gerät") {
                    Task { await flow.answerPhotoConsent(false, library: workout.catalog.all, gemini: session.gemini) }
                }
                .buttonStyle(.chunky(.neutral, size: .compact))
            }
            Text("Du kannst das jederzeit im Profil unter Einstellungen ändern.").font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func proposalView(_ proposal: ExerciseChangeProposal) -> some View {
        let target = proposal.exercise
        let display = workout.weightDisplay
        return VStack(alignment: .leading, spacing: 12) {
            Label(sourceText(proposal), systemImage: sourceSymbol(proposal.source))
                .font(.caption.weight(.bold)).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(target.title).font(.title2.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.75)
                    Label(target.equipment.whereText + (proposal.setup.map { " · \($0)" } ?? ""), systemImage: target.equipment.symbol)
                        .font(.subheadline.weight(.semibold))
                    Text(startText(proposal, display: display))
                        .font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let photo = flow.photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: 84, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border, lineWidth: 2))
                } else {
                    MuscleGroupGraphic(exercise: target)
                        .frame(width: 80, height: 140)
                }
            }
            HStack(spacing: 8) {
                Button("Übernehmen", systemImage: "checkmark") { accept(proposal) }
                    .buttonStyle(.chunky(.primary, size: .compact))
                Button("Abbrechen") { flow.cancel() }
                    .buttonStyle(.chunky(.neutral, size: .compact))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func notFound(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                IconTile(symbol: "questionmark", tint: Theme.gold, size: 40)
                Text(message).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button("Einsprechen", systemImage: "mic.fill") { Task { await flow.startListening() } }
                    .buttonStyle(.chunky(.primary, size: .compact))
                Button("Schließen") { flow.cancel() }
                    .buttonStyle(.chunky(.neutral, size: .compact))
            }
        }
    }

    // MARK: Keys

    private var keys: some View {
        HStack(spacing: 8) {
            Button {
                flow.cancel()
                isShowingAlternatives.toggle()
            } label: {
                ChangeKeyLabel(symbol: isShowingAlternatives ? "xmark" : "arrow.left.arrow.right",
                               title: isShowingAlternatives ? "Schließen" : "Wechseln", tint: Theme.training)
            }
            .buttonStyle(.tile(selected: isShowingAlternatives, corner: 14))
            .accessibilityHint("Zeigt Alternativen mit umgerechnetem Startgewicht")

            Button {
                isShowingAlternatives = false
                Task { await flow.startListening() }
            } label: {
                ChangeKeyLabel(symbol: "mic.fill", title: "Einsprechen", tint: Theme.accent)
            }
            .buttonStyle(.tile(selected: flow.phase == .listening, corner: 14))
            .accessibilityLabel("Änderung einsprechen")
            .accessibilityHint("Zum Beispiel: Schrägbankdrücken mit 30 Kilo")

            Button {
                isShowingAlternatives = false
                if flow.phase == .camera { flow.cancel() } else { flow.openCamera() }
            } label: {
                ChangeKeyLabel(symbol: flow.phase == .camera ? "xmark" : "camera.fill",
                               title: flow.phase == .camera ? "Schließen" : "Fotografieren", tint: Theme.positive)
            }
            .buttonStyle(.tile(selected: flow.phase == .camera, corner: 14))
            .accessibilityLabel(flow.phase == .camera ? "Kamera schließen" : "Maschine fotografieren")
            .accessibilityHint("Der Block wird zur Kamera und erkennt die Maschine. Das Foto bleibt auf deinem Gerät.")
        }
    }

    // MARK: Actions

    private func finishListening() async {
        await flow.finishListening(current: exercise, library: workout.catalog.all, gemini: session.gemini, userId: session.user.id)
    }

    private func accept(_ proposal: ExerciseChangeProposal) {
        let photo = flow.photo
        if let custom = proposal.newExercise {
            // Not in the library: becomes the user's own exercise (synced), then the switch.
            session.profiles.saveCustomExercise(custom)
            workout.reloadHistory()
        }
        withAnimation(motion) { _ = workout.applyChange(proposal) }
        if let photo { session.exercisePhotos.save(photo, for: proposal.exercise.id) }
        if let setup = proposal.setup { session.exercisePhotos.setSetup(setup, for: proposal.exercise.id) }
        flow.cancel()
    }

    private func sourceText(_ proposal: ExerciseChangeProposal) -> String {
        switch proposal.source {
        case .speech: "Aus deiner Ansage"
        case .label: "Am Schild erkannt"
        case .ai: proposal.newExercise != nil ? "Neue Übung – wird als deine eigene angelegt" : "Von der KI zugeordnet – bitte prüfen"
        }
    }

    private func sourceSymbol(_ source: ExerciseChangeProposal.Source) -> String {
        switch source {
        case .speech: "mic.fill"
        case .label: "text.viewfinder"
        case .ai: "sparkles"
        }
    }

    /// What was said wins; otherwise the converted start, labelled as an estimate.
    private func startText(_ proposal: ExerciseChangeProposal, display: WeightDisplay) -> String {
        let target = proposal.exercise
        if let weight = proposal.weight, target.usesWeight {
            return "Start: \(display.load(weight, exercise: target))" + (proposal.reps.map { " × \($0)" } ?? "")
        }
        let suggestion = workout.startingSuggestion(forSwitchTo: target)
        let text = StartText.text(suggestion, exercise: target, display: display)
        return suggestion.isEstimate ? "Start \(text) · geschätzt" : "Start \(text)"
    }
}

/// The photo of this change, filling the block's width, with something on top (progress).
struct PhotoPanel<Overlay: View>: View {
    let photo: UIImage
    var height: CGFloat = 300
    @ViewBuilder var overlay: () -> Overlay

    var body: some View {
        Color.black
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay { Image(uiImage: photo).resizable().scaledToFill() }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { overlay() }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Dein Foto der Maschine")
    }
}

/// "Gerät besetzt?" – the alternatives as tiles below and next to each other, filling the block
/// (two per row on a phone, more on wider screens); the block simply grows with them.
struct AlternativesGrid: View {
    let current: ExerciseDefinition
    let onMore: () -> Void
    let onSwitch: (ExerciseDefinition) -> Void
    @Environment(WorkoutService.self) private var workout

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 8, alignment: .top)]

    var body: some View {
        let display = workout.weightDisplay
        VStack(alignment: .leading, spacing: 10) {
            Text("Gerät besetzt? Tippe auf eine Alternative.").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(workout.alternatives(for: current).prefix(8)) { alternative in
                    let suggestion = workout.startingSuggestion(forSwitchTo: alternative)
                    let start = StartText.text(suggestion, exercise: alternative, display: display)
                    Button { onSwitch(alternative) } label: {
                        HStack(alignment: .top, spacing: 8) {
                            ExerciseThumb(exercise: alternative, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(alternative.title).font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                                    .lineLimit(2).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(start).font(.caption.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(suggestion.isEstimate ? Theme.accent : Theme.positive)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                    }
                    .buttonStyle(.tile(corner: 14))
                    .accessibilityLabel("Zu \(alternative.title) wechseln, Start \(start)")
                }
                Button(action: onMore) {
                    Label("Alle Übungen", systemImage: "list.bullet").font(.subheadline.weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.tile(corner: 14))
            }
        }
    }
}

/// "Wo": the equipment (or your own photo of the machine) and its setup.
struct WhereRow: View {
    let exercise: ExerciseDefinition
    @Environment(SessionServices.self) private var session

    var body: some View {
        HStack(spacing: 10) {
            if let photo = session.exercisePhotos.image(for: exercise.id) {
                Image(uiImage: photo).resizable().scaledToFill()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 1.5))
            } else {
                IconTile(symbol: exercise.equipment.symbol, tint: Theme.training, size: 36)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.equipment.whereText).font(.subheadline.weight(.bold))
                if let setup = session.exercisePhotos.setup(for: exercise.id) {
                    Text(setup).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Main muscles (orange) and helpers (light orange) – the same colours as on the athlete.
struct MuscleChips: View {
    let exercise: ExerciseDefinition

    var body: some View {
        let trained = exercise.trainedMuscles
        ViewThatFits(in: .horizontal) {
            chips(trained.main.prefix(2), trained.helpers.prefix(2))
            chips(trained.main.prefix(2), trained.helpers.prefix(1))
            // Main muscles before helpers when space is short (rows: mid back + lats).
            chips(trained.main.prefix(2), [])
            chips(trained.main.prefix(1), trained.helpers.prefix(1))
            chips(trained.main.prefix(1), [])
        }
    }

    private func chips(_ main: ArraySlice<DetailMuscle>, _ helpers: ArraySlice<DetailMuscle>) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(main)) { muscle in
                chip(muscle.displayName, fill: Theme.accent, label: .white)
            }
            ForEach(Array(helpers)) { muscle in
                chip(muscle.displayName, fill: Theme.accent.opacity(0.4), label: .primary)
            }
        }
    }

    private func chip(_ text: String, fill: Color, label: Color) -> some View {
        Text(text).font(.caption.weight(.heavy)).foregroundStyle(label)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(fill, in: Capsule())
    }
}

/// One of the three keys under the exercise: 3D icon + word.
struct ChangeKeyLabel: View {
    let symbol: String
    let title: String
    let tint: Color

    var body: some View {
        VStack(spacing: 5) {
            IconTile(symbol: symbol, tint: tint, size: 34)
            Text(title).font(.caption.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.vertical, 6)
    }
}

// MARK: 2 · Satz

/// Last time and today in one block: "Satz 1 von 3" with dots, the same set of the last workout,
/// today's goal (a new best or a target – tap to take it), the two values with "Vorher", one button.
struct SetCard: View {
    let entry: WorkoutExerciseEntry
    let exercise: ExerciseDefinition

    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingHistory = false
    @State private var isShowingHowTo = false
    @State private var isConfirmingRemove = false
    @State private var isShowingEstimate = false

    private var display: WeightDisplay { workout.weightDisplay }
    private var done: [SetLog] { workout.completedSets(for: entry.id) }
    private var draft: SetDraft { workout.draft(for: entry.id) ?? SetDraft(weight: 0, reps: exercise.targetReps, origin: .empty) }
    private var planned: Int { max(entry.plannedSets, 1) }
    /// The set to log next – never beyond the plan.
    private var number: Int { min(done.count + 1, planned) }
    /// All planned sets are done (normally the workout has already moved on by itself).
    private var isComplete: Bool { done.count >= planned }
    private var lastPerformance: ExercisePerformance? { workout.lastPerformance(for: exercise.id) }
    private var previous: LoggedSet? { lastPerformance.flatMap { SetGoalEngine.sameSet(number, in: $0.sets) } }
    private var isDuration: Bool { exercise.unitType == .duration }

    var body: some View {
        Card {
            if let finish = workout.lastFinish, finish.nextEntryId == entry.id, done.isEmpty {
                finishLine(finish)
            }
            header
            if isComplete {
                completeState
            } else {
                if !done.isEmpty { todayLine }
                compareChip
                if isShowingEstimate, let suggestion = workout.startingSuggestions[entry.id], suggestion.isEstimate {
                    ConversionBanner(suggestion: suggestion, exercise: exercise)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let goal = workout.setGoal(for: entry) { goalRow(goal) }
                if workout.isToFailure(exercise.id) { failureHint }
                steppers
                completeButton
                if !workout.canComplete(entryId: entry.id), exercise.usesWeight, draft.weight == 0 {
                    Text("Trag ein Gewicht ein, um den Satz zu speichern.").font(.caption).foregroundStyle(.secondary)
                }
                if workout.needsCalibration(entryId: entry.id) {
                    CalibrationKeys { reserve in
                        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { workout.calibrate(entryId: entry.id, reserve: reserve) }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
                // The rest after the latest set – also right after the switch to this exercise.
                if let rest = workout.restAnchor() {
                    RestTimerLabel(since: rest.since, target: rest.seconds, nextSet: number)
                }
            }
        }
        .sheet(isPresented: $isShowingHistory) {
            NavigationStack { ExerciseHistoryView(exercise: exercise).doneButton() }
        }
        .sheet(isPresented: $isShowingHowTo) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        MuscleGroupGraphic(exercise: exercise)
                            .frame(height: 220).frame(maxWidth: .infinity)
                        Text(exercise.instructions).font(.body)
                    }
                    .padding()
                }
                .navigationTitle(exercise.title)
                .navigationBarTitleDisplayMode(.inline)
                .doneButton()
            }
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog("\(exercise.title) entfernen?", isPresented: $isConfirmingRemove, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { workout.removeEntry(entry.id) }
        } message: {
            Text("\(done.count) eingetragene Sätze werden aus diesem Training entfernt.")
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 10) {
            Text(isComplete ? "\(done.count) von \(planned) geschafft" : "Satz \(number) von \(planned)")
                .font(.title3.weight(.heavy)).monospacedDigit()
            SetDots(done: min(done.count, planned), planned: planned)
            Spacer()
            moreMenu
        }
        .accessibilityElement(children: .contain)
    }

    /// "✓ Bankdrücken geschafft · 3 Sätze" – where the workout came from after the automatic switch.
    private func finishLine(_ finish: ExerciseFinish) -> some View {
        HStack(spacing: 6) {
            Image(systemName: finish.hadRecord ? "trophy.fill" : "checkmark.seal.fill")
                .foregroundStyle(finish.hadRecord ? Theme.gold : Theme.positive)
            Text("\(finish.title) geschafft · \(finish.sets) \(finish.sets == 1 ? "Satz" : "Sätze")")
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.caption.weight(.heavy))
        .foregroundStyle(.secondary)
        .transition(.opacity.combined(with: .move(edge: .top)))
        .accessibilityElement(children: .combine)
    }

    /// All planned sets done: what was logged and the way on – no further sets by default.
    @ViewBuilder private var completeState: some View {
        todayLine
        if let next = workout.nextOpenEntry, let nextExercise = workout.exercise(for: next) {
            Button {
                withAnimation(reduceMotion ? nil : Theme.Motion.step) { workout.select(entryId: next.id) }
            } label: {
                HStack(spacing: 6) {
                    Text("Weiter: \(nextExercise.title)")
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(.primary)
        } else {
            HStack(spacing: 10) {
                IconTile(symbol: "checkmark.seal.fill", tint: Theme.positive, size: 36)
                Text("Alle Sätze geschafft.")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What is already logged today, in one quiet line.
    private var todayLine: some View {
        let sets = done.map { display.set($0.asLoggedSet, exercise: exercise) }.joined(separator: " · ")
        return Label {
            Text("Heute: \(sets)").font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: done.count >= entry.plannedSets ? "checkmark.seal.fill" : "checkmark.circle.fill")
                .foregroundStyle(Theme.positive)
        }
        .foregroundStyle(.secondary)
        .accessibilityLabel("Heute erledigt: \(sets)")
    }

    /// "27. Nov.: 65 × 10" – the same set last time; otherwise where the start comes from.
    @ViewBuilder private var compareChip: some View {
        if let previous, let date = lastPerformance?.date {
            chip(symbol: "clock.arrow.circlepath", text: "\(DateText.day(date)): \(display.set(previous, exercise: exercise))", tint: Theme.training)
                .accessibilityLabel("Letztes Mal, Satz \(previous.setNumber): \(display.set(previous, exercise: exercise))")
        } else if let suggestion = workout.startingSuggestions[entry.id], suggestion.isEstimate, done.isEmpty {
            Button {
                withAnimation(reduceMotion ? nil : Theme.Motion.standard) { isShowingEstimate.toggle() }
            } label: {
                chip(symbol: "wand.and.stars", text: estimateText(suggestion), tint: Theme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Zeigt, woher der Startwert kommt")
        } else {
            chip(symbol: "sparkles", text: "Erstes Mal – wir merken es uns fürs nächste Mal", tint: Theme.positive)
        }
    }

    private func estimateText(_ suggestion: StartingSuggestion) -> String {
        switch suggestion.basis {
        case .conversion: "Start umgerechnet · geschätzt"
        case .strengthProfile: "Start aus deinen Angaben · geschätzt"
        case .ownHistory, .none: "Start geschätzt"
        }
    }

    private func chip(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.caption.weight(.heavy)).foregroundStyle(tint)
            Text(text).font(.subheadline.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Theme.background, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1.5))
    }

    /// "Neuer PR-Vorschlag: 65 × 11 · +1 Wdh." – one tap puts it into the set.
    /// Top set + back-off: one line on what this set is (no modal).
    private var failureHint: some View {
        let first = done.isEmpty
        let safe = exercise.movementPattern == .squat || exercise.movementPattern == .hinge
        let warmUp = draft.weight > 0 && exercise.usesWeight
            ? " Vorher 1–2 Aufwärmsätze, z. B. \(display.withUnit(WorkoutMath.roundDownToStep(draft.weight * 0.6, step: exercise.weightStep))) × 8." : ""
        let text = first
            ? "Topsatz: bis zum Versagen\(safe ? " (1 Wdh. Reserve)" : "").\(warmUp)"
            : "Back-off: etwa 10 % leichter, wieder bis zum Versagen."
        return Label(text, systemImage: first ? "flame.fill" : "arrow.down.right")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func goalRow(_ goal: SetGoal) -> some View {
        let taken = abs(draft.weight - goal.weight) < 0.001 && draft.reps == goal.reps
        let text = display.set(goal.asLoggedSet, exercise: exercise)
        let change = goal.changeText(unit: display.unit, exercise: exercise)
        return Button {
            withAnimation(reduceMotion ? nil : Theme.Motion.standard) { workout.applyGoal(goal) }
        } label: {
            HStack(spacing: 10) {
                IconTile(symbol: goal.isNewBest ? "trophy.fill" : "target", tint: goal.isNewBest ? Theme.gold : Theme.training, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(goal.isNewBest ? "Neuer PR-Vorschlag" : "Ziel heute").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text(text).font(.headline.weight(.heavy)).monospacedDigit()
                        Text("· \(change)").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                if taken {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.positive)
                } else {
                    Text("Übernehmen").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.tile(selected: taken, corner: 14))
        .accessibilityLabel("\(goal.isNewBest ? "Neuer PR-Vorschlag" : "Ziel heute"): \(text), \(change)")
        .accessibilityHint(taken ? "Ist eingetragen" : "Übernimmt das Ziel in den Satz")
    }

    private var steppers: some View {
        HStack(spacing: 10) {
            if exercise.usesWeight {
                ValueStepper(
                    unit: weightUnitLabel,
                    before: previous.map { SetFormatter.weight($0.weight, unit: display.unit) },
                    field: EditableNumber(
                        value: display.unit.fromKilograms(draft.weight),
                        format: { SetFormatter.weight(display.unit.toKilograms($0), unit: display.unit) },
                        parse: { Double($0.replacingOccurrences(of: ",", with: ".")) },
                        onCommit: { workout.setWeight(display.unit.toKilograms($0)) },
                        keyboard: .decimalPad,
                        accessibilityLabel: "Gewicht in \(display.unit.symbol)"
                    ),
                    stepLabel: display.stepLabel(for: exercise),
                    minus: { workout.adjustWeight(steps: -1) },
                    plus: { workout.adjustWeight(steps: 1) }
                )
            }
            ValueStepper(
                unit: isDuration ? "Sekunden" : "Wdh.",
                before: previous.map { "\($0.reps)" },
                field: EditableNumber(
                    value: Double(draft.reps),
                    format: { String(Int($0)) },
                    parse: { Int($0).map(Double.init) },
                    onCommit: { workout.setReps(Int($0)) },
                    keyboard: .numberPad,
                    accessibilityLabel: isDuration ? "Sekunden" : "Wiederholungen"
                ),
                stepLabel: isDuration ? "5" : "1",
                minus: { workout.adjustReps(by: isDuration ? -5 : -1) },
                plus: { workout.adjustReps(by: isDuration ? 5 : 1) }
            )
        }
    }

    /// One tap: the prepared set is exactly what the button says.
    private var completeButton: some View {
        Button {
            hideKeyboard()
            workout.completeSet()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                Text("Satz \(number) abschließen")
                Text("·").foregroundStyle(.white.opacity(0.7))
                Text(draftText).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.75)
        }
        .buttonStyle(.primary)
        .disabled(!workout.canComplete(entryId: entry.id))
        .accessibilityLabel("Satz \(number) abschließen: \(draftText)")
        .accessibilityHint("Speichert den Satz auf diesem Gerät")
    }

    private var moreMenu: some View {
        Menu {
            if !done.isEmpty {
                Button("Letzten Satz wiederholen", systemImage: "arrow.counterclockwise") { workout.repeatLastSet() }
            }
            Button("Satz dazu", systemImage: "plus") { workout.addPlannedSet() }
            Button("Satz weg", systemImage: "minus") {
                if done.count >= entry.plannedSets { workout.removeLastSet() } else { workout.removePlannedSet() }
            }
            .disabled(done.isEmpty && entry.plannedSets <= 1)
            if let last = done.last {
                Button("Letzten Satz löschen", systemImage: "trash", role: .destructive) { workout.deleteSet(last.id) }
            }
            Divider()
            Button("Verlauf", systemImage: "clock") { isShowingHistory = true }
            if session.exercisePhotos.hasPhoto(for: exercise.id) || session.exercisePhotos.setup(for: exercise.id) != nil {
                Button("Foto und Setup entfernen", systemImage: "photo.badge.minus") {
                    session.exercisePhotos.remove(for: exercise.id)
                    session.exercisePhotos.setSetup(nil, for: exercise.id)
                }
            }
            if !exercise.instructions.isEmpty {
                Button("So geht's", systemImage: "info.circle") { isShowingHowTo = true }
            }
            Divider()
            Button("Übung entfernen", systemImage: "xmark.circle", role: .destructive) {
                if done.isEmpty { workout.removeEntry(entry.id) } else { isConfirmingRemove = true }
            }
        } label: {
            Image(systemName: "ellipsis").font(.headline.weight(.heavy)).foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Mehr zu diesem Satz")
    }

    private var weightUnitLabel: String {
        switch exercise.loadType {
        case .perHand: "\(display.unit.symbol) / Hand"
        case .bodyweight: "+\(display.unit.symbol)"
        case .assistance: "\(display.unit.symbol) Hilfe"
        case .total: display.unit.symbol
        }
    }

    private var draftText: String {
        if isDuration { return "\(draft.reps) s" }
        if exercise.usesWeight, draft.weight > 0 { return "\(display.text(draft.weight)) × \(draft.reps)" }
        return "\(draft.reps) Wdh."
    }
}

/// Done sets filled, the current one as a ring, the rest grey.
struct SetDots: View {
    let done: Int
    let planned: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<min(planned, 8), id: \.self) { index in
                Circle()
                    .fill(index < done ? Theme.accent : Theme.border.opacity(index == done ? 0 : 1))
                    .overlay(Circle().strokeBorder(index == done ? Theme.accent : .clear, lineWidth: 2))
                    .frame(width: 10, height: 10)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(done) von \(planned) Sätzen erledigt")
    }
}

/// Big number with − / +, the unit and what it was last time ("Vorher 65").
struct ValueStepper: View {
    let unit: String
    let before: String?
    let field: EditableNumber
    let stepLabel: String
    let minus: () -> Void
    let plus: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                key("minus", action: minus).accessibilityLabel("\(unit) um \(stepLabel) verringern")
                field.frame(maxWidth: .infinity)
                key("plus", action: plus).accessibilityLabel("\(unit) um \(stepLabel) erhöhen")
            }
            Text(unit).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            Text(before.map { "Vorher \($0)" } ?? " ").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).monospacedDigit()
                .accessibilityHidden(before == nil)
        }
        .padding(.vertical, 8).padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func key(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 40, height: 40)
        }
        .buttonStyle(.tile(corner: 12))
    }
}

// MARK: 3 · Nächste Übung

/// The only thing under the set: what comes next (one tap), the workout overview and "+".
struct NextExerciseCard: View {
    @Environment(WorkoutService.self) private var workout
    @Environment(AppModel.self) private var model
    @State private var isPicking = false

    var body: some View {
        Card {
            if let entry = workout.nextOpenEntry, let exercise = workout.exercise(for: entry) {
                row(exercise, caption: "Nächste Übung", detail: detail(entry: entry, exercise: exercise)) {
                    workout.select(entryId: entry.id)
                }
            } else if let current = workout.currentEntry, workout.completedSets(for: current.id).count >= current.plannedSets {
                HStack(spacing: 12) {
                    IconTile(symbol: "flag.checkered", tint: Theme.positive, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alles geschafft").font(.headline)
                        Text("\(workout.totalCompletedSets) Sätze heute").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Beenden") { workout.finishWorkout() }
                        .buttonStyle(.chunky(.success, size: .compact))
                }
            } else if let suggestion = workout.nextSuggestedExercise {
                row(suggestion, caption: "Danach vielleicht", detail: suggestion.muscleGroup.displayName) {
                    workout.addExercise(suggestion)
                }
            }
            HStack(spacing: 8) {
                overview
                Spacer()
                Button {
                    isPicking = true
                } label: {
                    Label("Übung", systemImage: "plus").font(.subheadline.weight(.heavy))
                }
                .buttonStyle(.chunky(.neutral, size: .compact))
                .accessibilityLabel("Übung hinzufügen")
            }
        }
        .sheet(isPresented: $isPicking) {
            ExercisePickerView { exercise in
                workout.addExercise(exercise)
                isPicking = false
            }
        }
    }

    private func row(_ exercise: ExerciseDefinition, caption: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ExerciseThumb(exercise: exercise, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    Text(exercise.title).font(.headline).foregroundStyle(.primary).lineLimit(1)
                    Text(detail).font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(caption): \(exercise.title), \(detail)")
    }

    private func detail(entry: WorkoutExerciseEntry, exercise: ExerciseDefinition) -> String {
        let sets = "\(entry.plannedSets) Sätze"
        guard let top = workout.lastPerformance(for: exercise.id)?.topSet else { return sets }
        return "\(sets) · zuletzt \(workout.weightDisplay.set(top, exercise: exercise))"
    }

    /// All exercises of this workout (done ones ticked) – jump to any, add or dictate.
    private var overview: some View {
        let entries = workout.entries
        let index = (entries.firstIndex { $0.id == workout.currentEntryId } ?? 0) + 1
        return Menu {
            ForEach(entries) { entry in
                if let exercise = workout.exercise(for: entry) {
                    let isDone = workout.completedSets(for: entry.id).count >= entry.plannedSets
                    Button(exercise.title, systemImage: isDone ? "checkmark.circle.fill" : (entry.id == workout.currentEntryId ? "play.circle.fill" : "circle")) {
                        workout.select(entryId: entry.id)
                    }
                }
            }
            Divider()
            Button("Übungen diktieren", systemImage: "mic.fill") { model.isEntryPresented = true }
        } label: {
            Label("Übung \(index) von \(max(entries.count, 1))", systemImage: "list.bullet")
                .font(.subheadline.weight(.heavy))
        }
        .menuStyle(.button)
        .buttonStyle(.chunky(.neutral, size: .compact))
        .accessibilityLabel("Übersicht: Übung \(index) von \(entries.count)")
    }
}

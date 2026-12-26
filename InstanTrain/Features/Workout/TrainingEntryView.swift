import SwiftUI
import InstanTrainKit

/// "Eintragen": one sheet for building a training yourself – dictate it ("Bankdrücken 3 mal 10 mit
/// 80, dann Latzug 3 mal 12 mit 55") or pick exercises, adjust sets with ± and either save it as
/// done (today, yesterday, any day) or start it right now. Parsing runs on the device, no AI.
struct TrainingEntryView: View {
    struct Block: Identifiable {
        let id = UUID()
        var exercise: ExerciseDefinition
        var sets: [DictatedSet]
    }

    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var speech = SpeechOnboardingService()
    @State private var isFinishing = false
    @State private var typed = ""
    @State private var blocks: [Block] = []
    @State private var date = Date.now
    @State private var isPicking = false
    @State private var notUnderstood = false

    private var display: WeightDisplay { session.weightDisplay }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    dictationCard
                    ForEach($blocks) { $block in blockCard($block) }
                    Button { isPicking = true } label: { Label("Übung hinzufügen", systemImage: "plus") }
                        .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                    if !blocks.isEmpty { actions }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("Eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { speech.stop(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(workout.isActive ? "Hinzufügen" : "Sichern") {
                        if workout.isActive { addToWorkout() } else { save() }
                    }
                    .disabled(workout.isActive ? blocks.isEmpty : validItems.isEmpty)
                }
            }
            .sheet(isPresented: $isPicking) {
                ExercisePickerView { exercise in
                    withAnimation(Theme.Motion.standard) { blocks.append(Block(exercise: exercise, sets: [defaultSet(for: exercise)])) }
                    isPicking = false
                }
                .environment(session).environment(workout)
            }
            .onDisappear { speech.stop() }
            #if DEBUG
            .onAppear {
                if let text = model.entryPreviewText {
                    model.entryPreviewText = nil
                    add(from: text)
                }
            }
            #endif
        }
    }

    // MARK: Dictation

    private var dictationCard: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    if speech.isListening { takeOver() } else { Task { await speech.start() } }
                } label: {
                    Image(systemName: speech.isListening ? "stop.fill" : "mic.fill").font(.title3.weight(.heavy))
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(speech.isListening ? .chunky(.destructive) : .chunky(.primary))
                .accessibilityLabel(speech.isListening ? "Diktat übernehmen" : "Training diktieren")
                VStack(alignment: .leading, spacing: 4) {
                    Text(speech.isListening ? "Ich höre zu …" : "Training diktieren").font(.headline)
                    Text(speech.transcript.isEmpty
                         ? "„Bankdrücken 3 mal 10 mit 80, dann Latzug 3 mal 12 mit 55“"
                         : speech.transcript)
                        .font(.subheadline).foregroundStyle(speech.transcript.isEmpty ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if case .denied = speech.state {
                Text("Mikrofon oder Spracherkennung sind aus – du kannst unten tippen oder es in den Einstellungen erlauben.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("oder tippen: Kniebeuge 100 mal 5", text: $typed)
                    .submitLabel(.done)
                    .onSubmit(takeOverTyped)
                    .padding(10)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                if !typed.isEmpty {
                    Button("Übernehmen", action: takeOverTyped).font(.subheadline.weight(.heavy))
                }
            }
            if notUnderstood {
                Label("Keine Übung erkannt – sag zuerst den Namen, dann z. B. „3 mal 10 mit 80“.", systemImage: "questionmark.circle")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            Label("Wird auf dem Gerät erkannt – nichts wird hochgeladen.", systemImage: "lock.fill")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    private func takeOver() {
        guard !isFinishing else { return }
        isFinishing = true
        Task {
            // Waits for the last spoken words.
            let text = await speech.finish()
            speech.reset()
            isFinishing = false
            add(from: text)
        }
    }

    private func takeOverTyped() {
        add(from: typed)
        if !notUnderstood { typed = "" }
    }

    private func add(from text: String) {
        let parsed = WorkoutDictation.parse(text, library: workout.catalog.all)
        notUnderstood = !text.trimmingCharacters(in: .whitespaces).isEmpty && parsed.isEmpty
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            for item in parsed {
                let sets = item.sets.isEmpty ? [defaultSet(for: item.exercise)] : item.sets
                blocks.append(Block(exercise: item.exercise, sets: sets))
            }
        }
    }

    /// A first set for an exercise without numbers: own last time, otherwise the strength profile.
    private func defaultSet(for exercise: ExerciseDefinition) -> DictatedSet {
        let suggestion = workout.suggestedStart(for: exercise)
        return DictatedSet(weight: exercise.usesWeight ? suggestion.weight : nil, reps: suggestion.reps ?? exercise.targetReps)
    }

    // MARK: Blocks

    private func blockCard(_ block: Binding<Block>) -> some View {
        let exercise = block.wrappedValue.exercise
        return CardSection(title: exercise.title) {
            Button(role: .destructive) {
                withAnimation(Theme.Motion.standard) { blocks.removeAll { $0.id == block.wrappedValue.id } }
            } label: {
                Image(systemName: "trash").font(.caption.weight(.bold))
            }
            .accessibilityLabel("\(exercise.title) entfernen")
        } content: {
            // The row reads its own copy of the set: indexing into the array while "Letzten weg"
            // animates the last row out would read past the end and crash.
            ForEach(Array(block.wrappedValue.sets.enumerated()), id: \.offset) { index, set in
                HStack(spacing: 8) {
                    Text("Satz \(index + 1)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .leading)
                    if exercise.usesWeight {
                        stepper(text: set.weight.map { display.load($0, exercise: exercise) } ?? "–",
                                label: "Gewicht Satz \(index + 1)",
                                minus: { change(block, index) { $0.weight = max(0, ($0.weight ?? 0) - exercise.weightStep) } },
                                plus: { change(block, index) { $0.weight = ($0.weight ?? 0) + exercise.weightStep } })
                    }
                    stepper(text: "\(set.reps) \(exercise.unitType == .duration ? "s" : "Wdh.")",
                            label: "Wiederholungen Satz \(index + 1)",
                            minus: { change(block, index) { $0.reps = max(1, $0.reps - (exercise.unitType == .duration ? 5 : 1)) } },
                            plus: { change(block, index) { $0.reps += exercise.unitType == .duration ? 5 : 1 } })
                }
            }
            HStack(spacing: 8) {
                Button {
                    withAnimation(Theme.Motion.standard) {
                        let last = block.wrappedValue.sets.last ?? defaultSet(for: exercise)
                        block.wrappedValue.sets.append(last)
                    }
                } label: { Label("Satz kopieren", systemImage: "plus.square.on.square") }
                    .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                if block.wrappedValue.sets.count > 1 {
                    Button {
                        withAnimation(Theme.Motion.standard) { _ = block.wrappedValue.sets.popLast() }
                    } label: { Label("Letzten weg", systemImage: "minus") }
                        .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                }
            }
        }
    }

    private func change(_ block: Binding<Block>, _ index: Int, _ edit: (inout DictatedSet) -> Void) {
        guard block.wrappedValue.sets.indices.contains(index) else { return }
        edit(&block.wrappedValue.sets[index])
    }

    private func stepper(text: String, label: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Button(action: minus) { Image(systemName: "minus").font(.caption.weight(.heavy)).frame(width: 30, height: 34) }
                .buttonStyle(.tile(corner: 10))
                .accessibilityLabel("\(label) weniger")
            Text(text).font(.subheadline.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(label).accessibilityValue(text)
            Button(action: plus) { Image(systemName: "plus").font(.caption.weight(.heavy)).frame(width: 30, height: 34) }
                .buttonStyle(.tile(corner: 10))
                .accessibilityLabel("\(label) mehr")
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Save or start

    @ViewBuilder private var actions: some View {
        if workout.isActive {
            // During a workout: the dictated exercises join it, nothing is saved separately.
            VStack(alignment: .leading, spacing: 8) {
                Button { addToWorkout() } label: { Label("Zum Training hinzufügen", systemImage: "plus") }
                    .buttonStyle(.primary)
                Text("Die Übungen kommen in dein laufendes Training – mit genau diesen Sätzen als Vorschlag.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            entryActions
        }
    }

    private var entryActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardSection("Wann?") {
                CardRow(title: "Datum", showsDivider: false) {
                    DatePicker("Datum", selection: $date, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.locale, DateText.locale)
                }
            }
            Button { save() } label: { Label("Als Training speichern", systemImage: "checkmark") }
                .buttonStyle(.primary)
                .disabled(validItems.isEmpty)
            if Calendar.current.isDateInToday(date), !workout.isActive {
                Button { startNow() } label: { Label("Jetzt so trainieren", systemImage: "play.fill") }
                    .buttonStyle(.chunky(.training, size: .large, fullWidth: true))
                    .accessibilityHint("Startet ein Training mit genau diesen Übungen und Sätzen")
            }
            Text("Zählt für „Letztes Mal“, deine Kurven und dein Kraftprofil.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var validItems: [DictatedExercise] {
        blocks.compactMap { block in
            let sets = block.sets.filter { set in
                set.reps > 0 && (!block.exercise.usesWeight || block.exercise.loadType == .bodyweight || (set.weight ?? 0) > 0)
            }
            return sets.isEmpty ? nil : DictatedExercise(exercise: block.exercise, sets: sets)
        }
    }

    private func save() {
        speech.stop()
        workout.logManualWorkout(validItems, on: date)
        dismiss()
    }

    private func addToWorkout() {
        speech.stop()
        workout.addDictated(blocks.map { DictatedExercise(exercise: $0.exercise, sets: $0.sets) })
        dismiss()
    }

    private func startNow() {
        speech.stop()
        let items = blocks.map { DictatedExercise(exercise: $0.exercise, sets: $0.sets) }
        workout.startWorkout(dictated: items)
        dismiss()
        model.isWorkoutPresented = true
    }
}

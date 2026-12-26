import SwiftUI
import InstanTrainKit

/// Ranked suggestions first, then the full library. Search matches names and aliases.
struct ExercisePickerView: View {
    let onSelect: (ExerciseDefinition) -> Void
    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section("Vorschläge") {
                        ForEach(workout.suggestedExercises(limit: 6)) { row($0) }
                    }
                    ForEach(MuscleGroup.allCases) { group in
                        let exercises = workout.catalog.all.filter { $0.muscleGroup == group }.sorted { $0.title < $1.title }
                        if !exercises.isEmpty {
                            Section(group.displayName) { ForEach(exercises) { row($0) } }
                        }
                    }
                } else {
                    let results = workout.catalog.search(query)
                    ForEach(results) { row($0) }
                    if results.isEmpty {
                        Text("Keine Übung namens „\(query)“.").foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Eigene Übung anlegen", systemImage: "plus.circle") { isCreating = true }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übungen suchen")
            .themedList()
            .navigationTitle("Übung hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
            .sheet(isPresented: $isCreating) {
                CreateExerciseView(initialName: query) { exercise in
                    isCreating = false
                    onSelect(exercise)
                }
            }
        }
    }

    private func row(_ exercise: ExerciseDefinition) -> some View {
        Button { onSelect(exercise) } label: {
            ExerciseRow(exercise: exercise, lastText: workout.lastPerformance(for: exercise.id)?.topSet.map {
                "Zuletzt: \(workout.weightDisplay.set($0, exercise: exercise))"
            })
        }
        .buttonStyle(.plain)
    }
}

struct CreateExerciseView: View {
    let initialName: String
    let onCreate: (ExerciseDefinition) -> Void
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var muscle: MuscleGroup = .chest
    @State private var equipment: Equipment = .machine

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, z. B. Butterfly", text: $name)
                Picker("Muskelgruppe", selection: $muscle) {
                    ForEach(MuscleGroup.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Ausstattung", selection: $equipment) {
                    ForEach(Equipment.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
            .themedList()
            .navigationTitle("Neue Übung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
                        let custom = session.profiles.customExercise(
                            name: name.trimmingCharacters(in: .whitespaces), muscleGroup: muscle, equipment: equipment
                        )
                        workout.reloadHistory()
                        onCreate(custom.definition)
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).count < 2)
                }
            }
            .onAppear { name = initialName }
        }
        .presentationDetents([.medium])
    }
}

/// Switching: one sheet, one tap. Each alternative shows its suggested start.
struct SwitchExerciseView: View {
    let current: ExerciseDefinition
    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var situation = ""
    @State private var aiSuggestions: [ExerciseAlternativeSuggestion] = []
    @State private var aiMessage: String?
    @State private var isAsking = false
    @State private var isBrowsingAll = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(workout.alternatives(for: current)) { alternative in
                        switchRow(alternative)
                    }
                } header: {
                    Text("Alternativen")
                } footer: {
                    Text("Deine eigene Historie zählt zuerst. Sonst ist das Startgewicht eine Schätzung, die du ändern kannst.")
                }

                if session.gemini.isAvailable {
                    Section {
                        TextField("z. B. Maschine besetzt, Schulter zwickt", text: $situation)
                        Button {
                            Task { await askAI() }
                        } label: {
                            if isAsking { ProgressView() } else { Label("KI nach Alternativen fragen", systemImage: "sparkles") }
                        }
                        .disabled(isAsking)
                        ForEach(aiSuggestions, id: \.exercise) { suggestion in
                            if let exercise = ExerciseLibrary.exercise(named: suggestion.exercise) {
                                VStack(alignment: .leading, spacing: 2) {
                                    switchRow(exercise)
                                    Text(suggestion.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if let aiMessage {
                            Text(aiMessage).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Gibt es einen Grund?")
                    }
                }

                Section {
                    Button("Alle Übungen", systemImage: "list.bullet") { isBrowsingAll = true }
                }
            }
            .themedList()
            .navigationTitle("\(current.title) wechseln")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
            .sheet(isPresented: $isBrowsingAll) {
                ExercisePickerView { exercise in
                    workout.switchExercise(to: exercise)
                    isBrowsingAll = false
                    dismiss()
                }
            }
        }
    }

    private func switchRow(_ exercise: ExerciseDefinition) -> some View {
        let suggestion = workout.startingSuggestion(forSwitchTo: exercise)
        let display = workout.weightDisplay
        return Button {
            workout.switchExercise(to: exercise)
            dismiss()
        } label: {
            HStack {
                ExerciseRow(exercise: exercise, lastText: nil)
                VStack(alignment: .trailing, spacing: 2) {
                    switch suggestion.basis {
                    case .ownHistory:
                        Text(suggestion.weight.map { display.load($0, exercise: exercise) } ?? "–")
                            .font(.subheadline.weight(.semibold))
                        Text("aus deinem Training").font(.caption2).foregroundStyle(.secondary)
                    case .conversion:
                        Text("≈ " + (suggestion.weight.map { display.load($0, exercise: exercise) } ?? "–"))
                            .font(.subheadline.weight(.semibold))
                        Text("geschätzt").font(.caption2).foregroundStyle(.secondary)
                    case .strengthProfile:
                        Text("≈ " + (suggestion.weight.map { display.load($0, exercise: exercise) } ?? "–"))
                            .font(.subheadline.weight(.semibold))
                        Text("aus Kraftprofil").font(.caption2).foregroundStyle(.secondary)
                    case .none:
                        Text("Neu").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .monospacedDigit()
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Wechselt zu \(exercise.title)")
    }

    private func askAI() async {
        isAsking = true
        aiMessage = nil
        defer { isAsking = false }
        let candidates = workout.catalog.all.filter(\.isSystem).map(\.title)
        do {
            aiSuggestions = try await session.gemini.exerciseAlternatives(
                for: current.title,
                situation: situation.isEmpty ? "Suche eine ähnliche Übung" : situation,
                candidates: candidates
            )
            if aiSuggestions.isEmpty { aiMessage = "Keine passende Übung gefunden." }
        } catch {
            aiSuggestions = []
            aiMessage = (error as? LocalizedError)?.errorDescription ?? "Die KI ist gerade nicht verfügbar."
        }
    }
}

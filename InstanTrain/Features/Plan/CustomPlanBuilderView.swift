import SwiftUI
import InstanTrainKit

/// "Selbst bauen" or "Für mich erstellen" – the first question of the plan setup.
enum PlanBuildMode: Hashable {
    case automatic, custom
}

struct PlanModeStep: View {
    @Binding var mode: PlanBuildMode

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            StepHeader(eyebrow: "Trainingsplan", title: "Wie willst du deinen Plan?",
                       message: "Du kannst jederzeit wechseln – auch einen fertigen Plan später Übung für Übung ändern.")
            option(.automatic, symbol: "wand.and.stars", tint: Theme.accent, title: "Für mich erstellen",
                   text: "Ich stelle den Plan aus deinen Zielen, Tagen und deiner Ausstattung zusammen.")
            option(.custom, symbol: "square.stack.3d.up.fill", tint: Theme.training, title: "Selbst bauen",
                   text: "Du wählst für jeden Trainingstag die Übungen, Sätze und Wiederholungen selbst.")
        }
    }

    private func option(_ value: PlanBuildMode, symbol: String, tint: Color, title: String, text: String) -> some View {
        Button { withAnimation(Theme.Motion.standard) { mode = value } } label: {
            HStack(alignment: .top, spacing: 14) {
                IconTile(symbol: symbol, tint: tint, size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.tile(selected: mode == value))
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
}

/// The self-built plan: every training day, its exercises, sets and reps – exactly as chosen.
struct CustomPlanBuildStep: View {
    @Binding var days: [CustomPlanDay]
    @Binding var name: String
    /// The library (+ the user's own exercises). Works without an account (onboarding).
    let catalog: ExerciseCatalog
    /// "Eigene Übung anlegen": an exercise the library does not have.
    let onCreate: (String, MuscleGroup, Equipment) -> ExerciseDefinition
    @State private var pickingFor: PickTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            StepHeader(eyebrow: "Selbst bauen", title: "Deine Trainingstage",
                       message: "Füge jedem Tag seine Übungen hinzu. Startgewichte kommen später aus deinem Training und Kraftprofil.")
            VStack(alignment: .leading, spacing: 6) {
                Text("Name des Plans").font(.subheadline.weight(.semibold))
                TextField("Mein Plan", text: $name)
                    .padding(12)
                    .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border, lineWidth: 2))
            }
            ForEach($days) { $day in
                dayCard($day)
            }
        }
        .sheet(item: $pickingFor) { target in
            PlanExercisePicker(catalog: catalog, onCreate: onCreate) { exercise in
                if let index = days.firstIndex(where: { $0.weekday == target.weekday }) {
                    days[index].exercises.append(CustomPlanBuilder.entry(for: exercise))
                }
            }
        }
    }

    private func dayCard(_ day: Binding<CustomPlanDay>) -> some View {
        let value = day.wrappedValue
        let placeholder = CustomPlanBuilder.suggestedTitle(for: value.exercises, library: catalog.all)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(PlanDay.shortName(value.weekday))
                    .font(.headline.weight(.heavy)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Theme.training, in: Circle())
                    .accessibilityLabel(PlanDay.longName(value.weekday))
                TextField(value.exercises.isEmpty ? "z. B. Push, Beine, Oberkörper" : placeholder, text: day.title)
                    .font(.headline)
                Spacer(minLength: 0)
                if !value.exercises.isEmpty {
                    copyMenu(into: day)
                }
            }
            if value.exercises.isEmpty {
                Text("Noch keine Übungen").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(value.exercises.enumerated()), id: \.offset) { index, planned in
                if let exercise = catalog.exercise(id: planned.exerciseId) {
                    exerciseRow(exercise, entry: day.exercises[index], day: day, index: index)
                }
            }
            HStack(spacing: 8) {
                Button("Übung hinzufügen", systemImage: "plus") { pickingFor = PickTarget(weekday: value.weekday) }
                    .buttonStyle(.chunky(.primary, size: .compact))
                if value.exercises.isEmpty, let source = days.first(where: { $0.weekday != value.weekday && !$0.exercises.isEmpty }) {
                    Button("Wie \(PlanDay.shortName(source.weekday))") {
                        day.wrappedValue.exercises = source.exercises
                        if day.wrappedValue.title.isEmpty { day.wrappedValue.title = source.title }
                    }
                    .buttonStyle(.chunky(.neutral, size: .compact))
                }
            }
        }
        .padding(16)
        .cardSurface()
    }

    private func copyMenu(into day: Binding<CustomPlanDay>) -> some View {
        Menu {
            Button("Alle Übungen entfernen", systemImage: "trash", role: .destructive) { day.wrappedValue.exercises = [] }
        } label: {
            Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Mehr für \(PlanDay.longName(day.wrappedValue.weekday))")
    }

    private func exerciseRow(_ exercise: ExerciseDefinition, entry: Binding<PlannedExercise>, day: Binding<CustomPlanDay>,
                             index: Int) -> some View {
        let planned = entry.wrappedValue
        let count = day.wrappedValue.exercises.count
        return HStack(spacing: 10) {
            ExerciseIcon(exercise: exercise, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.title).font(.subheadline.weight(.bold)).lineLimit(2)
                HStack(spacing: 6) {
                    Stepper(value: entry.sets, in: 1...10) {
                        Text("\(planned.sets) Sätze").font(.caption.weight(.semibold)).monospacedDigit()
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel("Sätze")
                    .accessibilityValue("\(planned.sets)")
                    Text("\(planned.sets) ×").font(.caption.weight(.heavy)).monospacedDigit()
                    repsMenu(entry, exercise: exercise)
                }
            }
            Spacer(minLength: 0)
            Menu {
                if index > 0 {
                    Button("Nach oben", systemImage: "arrow.up") { day.wrappedValue.exercises.swapAt(index, index - 1) }
                }
                if index < count - 1 {
                    Button("Nach unten", systemImage: "arrow.down") { day.wrappedValue.exercises.swapAt(index, index + 1) }
                }
                Button("Entfernen", systemImage: "trash", role: .destructive) { day.wrappedValue.exercises.remove(at: index) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Optionen für \(exercise.title)")
        }
        .accessibilityElement(children: .contain)
    }

    private func repsMenu(_ entry: Binding<PlannedExercise>, exercise: ExerciseDefinition) -> some View {
        let planned = entry.wrappedValue
        let options: [ClosedRange<Int>] = exercise.unitType == .duration
            ? [20...30, 30...45, 45...60, 60...90]
            : [3...5, 4...6, 6...8, 6...10, 8...12, 10...15, 12...15, 15...20]
        let unit = exercise.unitType == .duration ? "s" : "Wdh."
        return Menu {
            ForEach(options, id: \.self) { range in
                Button("\(range.lowerBound)–\(range.upperBound) \(unit)") {
                    entry.wrappedValue.repMin = range.lowerBound
                    entry.wrappedValue.repMax = range.upperBound
                }
            }
        } label: {
            Text(planned.repMin == planned.repMax ? "\(planned.repMin) \(unit)" : "\(planned.repMin)–\(planned.repMax) \(unit)")
                .font(.caption.weight(.heavy)).monospacedDigit()
                .padding(.horizontal, 10).frame(minHeight: 32)
                .background(Theme.track, in: Capsule())
        }
        .accessibilityLabel("Wiederholungen")
    }
}

/// Picking exercises for a self-built day – several in a row, searchable, with the user's own exercise as
/// a way out. Needs no account, so it also runs in the onboarding.
struct PlanExercisePicker: View {
    let catalog: ExerciseCatalog
    let onCreate: (String, MuscleGroup, Equipment) -> ExerciseDefinition
    let onSelect: (ExerciseDefinition) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var group: MuscleGroup?
    @State private var added: [UUID] = []
    @State private var isCreating = false

    private var results: [ExerciseDefinition] {
        let base = query.trimmingCharacters(in: .whitespaces).isEmpty
            ? catalog.all.filter(\.isSelectable).sorted { $0.title < $1.title }
            : catalog.search(query)
        guard let group else { return base }
        return base.filter { $0.muscleGroup == group }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            chip(nil, "Alle")
                            ForEach(MuscleGroup.allCases) { chip($0, $0.displayName) }
                        }
                    }
                    LazyVStack(spacing: 8) {
                        ForEach(results) { exercise in row(exercise) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(results.isEmpty ? "„\(query)“ kenne ich noch nicht." : "Deine Übung fehlt?")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Button("Eigene Übung anlegen", systemImage: "plus.circle") { isCreating = true }
                            .buttonStyle(.chunky(.neutral, size: .compact))
                    }
                    .padding(.top, 6)
                }
                .padding()
            }
            .background(Theme.background)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übung suchen – auch Englisch")
            .navigationTitle(added.isEmpty ? "Übung hinzufügen" : "\(added.count) hinzugefügt")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
            .sheet(isPresented: $isCreating) {
                NewExerciseForm(initialName: query) { name, muscle, equipment in
                    let exercise = onCreate(name, muscle, equipment)
                    add(exercise)
                    isCreating = false
                }
            }
        }
    }

    private func chip(_ value: MuscleGroup?, _ title: String) -> some View {
        Button(title) { withAnimation(Theme.Motion.standard) { group = value } }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.chunky(group == value ? .primary : .neutral, size: .compact))
    }

    private func row(_ exercise: ExerciseDefinition) -> some View {
        let count = added.filter { $0 == exercise.id }.count
        return Button { add(exercise) } label: {
            HStack(spacing: 12) {
                ExerciseIcon(exercise: exercise, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.title).font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                    Text("\(exercise.muscleGroup.displayName) · \(exercise.equipment.displayName)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: count > 0 ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3).foregroundStyle(count > 0 ? Theme.positive : Theme.accent)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.tile(selected: count > 0))
        .accessibilityLabel(exercise.title)
        .accessibilityHint(count > 0 ? "Hinzugefügt – noch einmal tippen fügt sie erneut hinzu" : "Zum Tag hinzufügen")
    }

    private func add(_ exercise: ExerciseDefinition) {
        onSelect(exercise)
        withAnimation(Theme.Motion.standard) { added.append(exercise.id) }
    }
}

/// Name, muscle group and equipment of an exercise the library does not have.
struct NewExerciseForm: View {
    let initialName: String
    let onSave: (String, MuscleGroup, Equipment) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var muscle: MuscleGroup = .chest
    @State private var equipment: Equipment = .machine

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, z. B. Pendulum Squat", text: $name)
                Picker("Muskelgruppe", selection: $muscle) {
                    ForEach(MuscleGroup.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Ausstattung", selection: $equipment) {
                    ForEach(Equipment.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
            .themedList()
            .navigationTitle("Eigene Übung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") { onSave(name.trimmingCharacters(in: .whitespaces), muscle, equipment) }
                        .disabled(name.trimmingCharacters(in: .whitespaces).count < 2)
                }
            }
            .onAppear { name = initialName }
        }
        .presentationDetents([.medium])
    }
}

/// The day the exercise picker adds to.
private struct PickTarget: Identifiable {
    let weekday: Int
    var id: Int { weekday }
}

import SwiftUI
import InstanTrainKit

/// "So kennt dich die App": regions, sources, endurance, and the estimate for any exercise.
struct StrengthProfileView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var query = ""
    @State private var isEditing = false

    var body: some View {
        let profile = workout.strengthProfile
        let display = session.weightDisplay
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(profile.level.displayName).font(.largeTitle.bold()).foregroundStyle(Theme.accent)
                    Text("Kraftniveau im Vergleich zu Trainierenden mit deinem Körpergewicht\(profile.bodyWeightIsKnown ? "" : " (geschätzt)").")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(sourceSummary(profile)).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("Kraft nach Bereich") {
                ForEach(StrengthRegion.allCases) { region in
                    StrengthBar(label: region.displayName, symbol: region.symbol, index: profile.regionIndex(region),
                                caption: profile.regionSource(region).displayName.capitalizedFirst)
                }
            }

            Section {
                if let vo2 = profile.endurance.vo2max, let level = profile.endurance.cardioLevel {
                    LabeledContent("VO2max (geschätzt)", value: "\(vo2.formatted(.number.precision(.fractionLength(0)))) · \(level.displayName)")
                }
                if let pace = profile.endurance.easyPaceSecondsPerKm {
                    LabeledContent("Lockeres Lauftempo", value: "\(WeightDisplay.minutesSeconds(pace)) min/km")
                }
                ForEach(["Push-Up", "Pull-Up", "Plank"].compactMap(ExerciseLibrary.exercise(named:))) { exercise in
                    if let reps = profile.targetReps(for: exercise) {
                        LabeledContent("\(exercise.title) – Arbeitssatz", value: exercise.unitType == .duration ? "\(reps) s" : "\(reps) Wdh.")
                    }
                }
                if !profile.endurance.hasData {
                    Text("Trag deine 5-km-Zeit oder Liegestütze ein, damit die App deine Ausdauer kennt.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Ausdauer")
            }

            Section {
                ForEach(filtered) { exercise in
                    NavigationLink { ExerciseHistoryView(exercise: exercise) } label: {
                        ExerciseEstimateRow(exercise: exercise)
                    }
                }
            } header: {
                Text("Auf jede Übung angewendet")
            } footer: {
                Text("Startgewichte mit ca. 2 Wiederholungen Reserve. Immer eine Schätzung – du entscheidest im Training.")
            }
        }
        .searchable(text: $query, prompt: "Übung suchen")
        .themedList()
        .navigationTitle("Deine Kraft")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Werte bearbeiten") { isEditing = true } }
        }
        .sheet(isPresented: $isEditing) { StrengthEditorView().environment(session).environment(workout) }
    }

    private var filtered: [ExerciseDefinition] {
        let all = workout.catalog.all.filter { $0.conversionGroup != nil || workout.strengthProfile.targetReps(for: $0) != nil }
        let matches = query.isEmpty ? all : all.filter { $0.matches(query) }
        return matches.sorted { $0.title < $1.title }
    }

    private func sourceSummary(_ profile: StrengthProfile) -> String {
        if profile.measuredDomainCount == 0 {
            return "Bisher geschätzt aus deiner Erfahrung. Mit Bestwerten oder ein paar Trainings wird es genauer."
        }
        return "Basiert auf \(profile.measuredDomainCount) gemessenen Bewegungsmustern – der Rest wird daraus abgeleitet."
    }
}

/// One exercise with its estimate: own history first, otherwise the profile (5/10/15 reps).
struct ExerciseEstimateRow: View {
    let exercise: ExerciseDefinition
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let profile = workout.strengthProfile
        let metrics = ExerciseStrength(exercise: exercise, profile: profile, best: workout.bestRecentSet(for: exercise.id))
        VStack(alignment: .leading, spacing: 4) {
            Text(exercise.title).font(.body.weight(.medium))
            if let line = metrics.line(exercise: exercise, display: display) {
                HStack(spacing: 8) {
                    Text(line.value).font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(Theme.accent)
                    if let oneRepMax = line.oneRepMax { Text(oneRepMax).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary) }
                }
                Text(line.source).font(.caption2).foregroundStyle(.tertiary)
            } else if workout.lastPerformance(for: exercise.id) != nil {
                Text("Aus deinem Training: \(StartText.text(workout.suggestedStart(for: exercise), exercise: exercise, display: display))")
                    .font(.caption).foregroundStyle(.secondary)
            } else if profile.workingWeight(for: exercise, reps: 10) != nil {
                HStack(spacing: 12) {
                    ForEach([5, 10, 15], id: \.self) { reps in
                        if let weight = profile.workingWeight(for: exercise, reps: reps) {
                            Text("\(display.withUnit(weight)) × \(reps)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    if exercise.loadType == .perHand { Text("pro Hand").font(.caption2).foregroundStyle(.tertiary) }
                }
            } else {
                Text(StartText.text(workout.suggestedStart(for: exercise), exercise: exercise, display: display))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Edit benchmarks and endurance values; recalculates the profile instantly.
struct StrengthEditorView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OnboardingDraft()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    StrengthPreview(profile: draft.strengthProfile(history: workout.history))
                }
                BenchmarksSection(draft: $draft)
                EnduranceSection(draft: $draft)
            }
            .themedList()
            .navigationTitle("Kraft & Ausdauer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        session.updateProfile { profile in
                            profile.strengthBenchmarks = draft.benchmarks
                            profile.endurance = draft.endurance.isEmpty ? nil : draft.endurance
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                draft.benchmarks = session.profile.strengthBenchmarks ?? []
                draft.endurance = session.profile.endurance ?? EnduranceBenchmarks()
                draft.weightKg = session.latestBodyWeight
                draft.sex = session.profile.sex
                draft.experience = session.profile.experience ?? .underOneYear
                draft.birthYear = session.profile.birthYear
            }
        }
    }
}

/// Compact live preview of the strength profile (used in onboarding and the editor).
struct StrengthPreview: View {
    let profile: StrengthProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dein Kraftprofil").font(.headline)
                Spacer()
                Text(profile.level.displayName).font(.headline).foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
            }
            ForEach(StrengthRegion.allCases) { region in
                StrengthBar(label: region.displayName, symbol: region.symbol, index: profile.regionIndex(region))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: profile.strengthIndex)
    }
}

/// Key lifts. Every value is optional – one is already enough to estimate the rest.
struct BenchmarksSection: View {
    @Binding var draft: OnboardingDraft
    static let keyLifts = ["Bench Press", "Squat", "Deadlift", "Overhead Press", "Lat Pulldown", "Dumbbell Bench Press", "Leg Press"]

    var body: some View {
        Section {
            ForEach(Self.keyLifts.compactMap(ExerciseLibrary.exercise(named:))) { exercise in
                BenchmarkRow(exercise: exercise, benchmark: binding(for: exercise))
            }
        } header: {
            Text("Bestwerte (optional)")
        } footer: {
            Text("Ein Satz, den du zuletzt sauber geschafft hast, z. B. 80 kg × 8. Schon ein Wert reicht – die App leitet den Rest ab.")
        }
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

struct BenchmarkRow: View {
    let exercise: ExerciseDefinition
    @Binding var benchmark: StrengthBenchmark?
    @State private var weight = ""
    @State private var reps = ""

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.title)
                if exercise.loadType == .perHand { Text("pro Hand").font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer()
            TextField("kg", text: $weight)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 60)
                .accessibilityLabel("\(exercise.title) Gewicht in Kilogramm")
            Text("×").foregroundStyle(.secondary)
            TextField("Wdh.", text: $reps)
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 46)
                .accessibilityLabel("\(exercise.title) Wiederholungen")
        }
        .onAppear {
            if let benchmark {
                weight = SetFormatter.weight(benchmark.weight)
                reps = "\(benchmark.reps)"
            }
        }
        .onChange(of: weight) { _, _ in commit() }
        .onChange(of: reps) { _, _ in commit() }
    }

    private func commit() {
        guard let kg = Double(weight.replacingOccurrences(of: ",", with: ".")), kg > 0, kg < 600,
              let count = Int(reps), count > 0, count <= 30 else {
            if weight.isEmpty && reps.isEmpty { benchmark = nil }
            return
        }
        benchmark = StrengthBenchmark(exerciseId: exercise.id, weight: kg, reps: count)
    }
}

struct EnduranceSection: View {
    @Binding var draft: OnboardingDraft
    @State private var runMinutes = ""
    @State private var runSeconds = ""

    var body: some View {
        Section {
            HStack {
                Text("5 km Laufzeit")
                Spacer()
                TextField("min", text: $runMinutes).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 44)
                Text(":").foregroundStyle(.secondary)
                TextField("sek", text: $runSeconds).keyboardType(.numberPad).frame(width: 44)
            }
            .accessibilityElement(children: .contain)
            .onChange(of: runMinutes) { _, _ in commitRun() }
            .onChange(of: runSeconds) { _, _ in commitRun() }
            numberRow("Liegestütze am Stück", value: $draft.endurance.maxPushUps, unit: "Wdh.")
            numberRow("Klimmzüge am Stück", value: $draft.endurance.maxPullUps, unit: "Wdh.")
            numberRow("Unterarmstütz (Plank)", value: $draft.endurance.plankSeconds, unit: "s")
        } header: {
            Text("Ausdauer (optional)")
        } footer: {
            if let vo2 = draft.endurance.fiveKSeconds.flatMap(StrengthProfileBuilder.vo2max(fiveKSeconds:)) {
                Text("Geschätzte VO2max: \(Int(vo2)) – eine Schätzung aus deiner Laufzeit.")
            } else {
                Text("Daraus schätzt die App deine Ausdauer und passende Wiederholungen für Körpergewichtsübungen.")
            }
        }
        .onAppear {
            if let seconds = draft.endurance.fiveKSeconds {
                runMinutes = "\(seconds / 60)"
                runSeconds = String(format: "%02d", seconds % 60)
            }
        }
    }

    private func commitRun() {
        let minutes = Int(runMinutes) ?? 0
        let seconds = Int(runSeconds) ?? 0
        let total = minutes * 60 + seconds
        draft.endurance.fiveKSeconds = (600...4_800).contains(total) ? total : nil
    }

    private func numberRow(_ label: String, value: Binding<Int?>, unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: Binding(
                get: { value.wrappedValue.map(String.init) ?? "" },
                set: { value.wrappedValue = Int($0.filter(\.isNumber)).flatMap { $0 > 0 && $0 < 2_000 ? $0 : nil } }
            ))
            .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 60)
            Text(unit).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

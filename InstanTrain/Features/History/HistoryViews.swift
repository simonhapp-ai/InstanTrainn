import SwiftUI
import InstanTrainKit

/// List of finished workouts (Fortschritt → Verlauf).
struct WorkoutHistoryList: View {
    @Environment(SessionServices.self) private var session

    var body: some View {
        let workouts = session.workoutRepository.completedWorkouts()
        VStack(spacing: 0) {
            if workouts.isEmpty {
                EmptyHint(symbol: "clock", title: "Noch kein Verlauf",
                          message: "Abgeschlossene Trainings erscheinen hier automatisch.")
            }
            ForEach(workouts) { item in
                NavigationLink(value: item) {
                    HStack {
                        WorkoutRow(workoutSession: item)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .padding(.horizontal, 14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

struct WorkoutRow: View {
    let workoutSession: WorkoutSession
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let items = session.workoutRepository.performances(for: workoutSession).filter { !$0.sets.isEmpty }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(workoutSession.focus.displayName).font(.headline)
                Spacer()
                Text(DateText.dayWithWeekday(workoutSession.startedAt)).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(items.compactMap { workout.catalog.exercise(id: $0.entry.resolvedExerciseId)?.title }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text("\(DateText.duration(workoutSession.elapsed())) · \(items.reduce(0) { $0 + $1.sets.count }) Sätze\(workoutSession.notes == "Nachgetragen" ? " · nachgetragen" : "")")
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct WorkoutDetailView: View {
    let workoutSession: WorkoutSession
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let summary = WorkoutInsights.summary(for: workoutSession, repository: session.workoutRepository,
                                              catalog: workout.catalog, history: workout.history, unit: display.unit)
        let items = session.workoutRepository.performances(for: workoutSession).filter { !$0.sets.isEmpty }
        List {
            Section {
                HStack {
                    StatTile(value: DateText.duration(summary.duration), label: "Dauer")
                    StatTile(value: "\(summary.setCount)", label: "Sätze")
                    StatTile(value: "\(Int(display.unit.fromKilograms(summary.volume)).formatted())", label: "Volume \(display.unit.symbol)")
                }
            }
            ForEach(items, id: \.entry.id) { item in
                if let exercise = workout.catalog.exercise(id: item.entry.resolvedExerciseId) {
                    Section {
                        ForEach(item.sets) { set in
                            HStack {
                                Text("Satz \(set.setNumber)").foregroundStyle(.secondary)
                                Spacer()
                                Text(display.set(set.asLoggedSet, exercise: exercise)).monospacedDigit()
                            }
                        }
                        if item.entry.conversionUsed, let source = item.entry.sourceExerciseId.flatMap(workout.catalog.exercise(id:)) {
                            Text("Gewechselt von \(source.title) – Startgewicht war geschätzt.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        NavigationLink("Verlauf \(exercise.title)") { ExerciseHistoryView(exercise: exercise) }
                            .font(.subheadline)
                    } header: {
                        Text(exercise.title)
                    }
                }
            }
        }
        .themedList()
        .navigationTitle("\(workoutSession.focus.displayName) · \(DateText.day(workoutSession.startedAt))")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExerciseHistoryView: View {
    let exercise: ExerciseDefinition
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let history = HistoryEngine.history(for: exercise.id, in: workout.history)
            .filter { $0.workoutId != workout.session?.id }
        let bests = HistoryEngine.personalBests(for: exercise.id, in: history)
        List {
            if history.isEmpty {
                EmptyHint(symbol: "clock", title: "Noch kein Verlauf", message: "Wir merken uns diese Übung fürs nächste Mal.")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    HStack {
                        StatTile(value: "\(history.count)", label: "Trainings")
                        StatTile(value: history.first?.topSet.map { display.set($0, exercise: exercise) } ?? "–", label: "Zuletzt")
                    }
                    HStack {
                        StatTile(value: bests.heaviestSet.map { display.set($0, exercise: exercise) } ?? "–", label: "Schwerster Satz")
                        StatTile(value: bests.estimatedOneRepMax.map { display.withUnit($0) } ?? "–", label: "Gesch. 1RM")
                    }
                } footer: {
                    Text("Das 1RM wird mit der Epley-Formel geschätzt – nur eine Schätzung.")
                }
                ForEach(history) { performance in
                    Section(DateText.dayWithWeekday(performance.date)) {
                        FlowSets(sets: performance.sets, exercise: exercise, display: display)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }
            }
        }
        .themedList()
        .navigationTitle(exercise.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

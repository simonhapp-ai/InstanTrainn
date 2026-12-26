import SwiftUI
import InstanTrainKit

/// The workout screen – shown by the Heute tab while a workout runs (no full-screen cover; the tabs
/// stay). Three blocks: exercise → set (last time + today) → next exercise.
struct ActiveWorkoutView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var isPickingExercise = false
    @State private var isConfirmingFinish = false

    var body: some View {
        Group {
            if let summary = workout.lastSummary, !workout.isActive {
                WorkoutSummaryView(summary: summary, celebration: workout.lastCelebration) {
                    workout.dismissSummary()
                    model.selectedTab = .home
                }
            } else if workout.isActive {
                NavigationStack {
                    content
                        .background(Theme.background)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { toolbar }
                }
            }
        }
        .sheet(isPresented: $isPickingExercise) {
            ExercisePickerView { exercise in
                workout.addExercise(exercise)
                isPickingExercise = false
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let entry = workout.currentEntry, let exercise = workout.exercise(for: entry) {
            ExerciseLogView(entry: entry, exercise: exercise)
        } else {
            SuggestedExercisesList { workout.addExercise($0) } onMore: { isPickingExercise = true }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        StreakToolbarItem(streak: session.dailyStreak()) { model.isActivityCalendarPresented = true }
        ToolbarItem(placement: .principal) {
            WorkoutTimerView()
        }
        ToolbarItem(placement: .topBarTrailing) {
            // One clear finish: saves locally and shows the summary – no extra questions.
            if workout.totalCompletedSets > 0 {
                Button("Fertig") { workout.finishWorkout() }
                    .fontWeight(.semibold)
                    .accessibilityHint("Speichert \(workout.totalCompletedSets) Sätze und zeigt die Zusammenfassung")
            } else {
                Button("Abbrechen") { workout.discardWorkout() }
                    .accessibilityHint("Noch keine Sätze – das Training wird verworfen")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Training verwerfen", systemImage: "trash", role: .destructive) { isConfirmingFinish = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Weitere Optionen")
            .confirmationDialog("Training verwerfen?", isPresented: $isConfirmingFinish, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { workout.discardWorkout() }
            } message: {
                Text("\(workout.totalCompletedSets) Sätze werden gelöscht.")
            }
        }
    }
}

struct WorkoutTimerView: View {
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        if let session = workout.session {
            Button {
                workout.isPaused ? workout.resume() : workout.pause()
            } label: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 6) {
                        Image(systemName: workout.isPaused ? "play.fill" : "pause.fill").font(.caption)
                        Text(DateText.clock(session.elapsed(at: context.date)))
                            .font(.headline.monospacedDigit())
                    }
                    .foregroundStyle(workout.isPaused ? Color.secondary : Color.primary)
                }
            }
            .accessibilityLabel(workout.isPaused ? "Training pausiert. Fortsetzen" : "Trainingszeit. Pausieren")
        }
    }
}

/// Shown before the first exercise: personalised suggestions, one tap each.
struct SuggestedExercisesList: View {
    @Environment(WorkoutService.self) private var workout
    let onSelect: (ExerciseDefinition) -> Void
    let onMore: () -> Void

    var body: some View {
        List {
            Section {
                ForEach(workout.suggestedExercises(limit: 10)) { exercise in
                    Button { onSelect(exercise) } label: {
                        ExerciseRow(exercise: exercise, lastText: lastText(exercise))
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Vorschläge für \(workout.session?.focus.displayName ?? "heute")")
            } footer: {
                Text("Basierend auf dem, was du sonst trainierst.")
            }
            Section {
                Button("Alle Übungen", systemImage: "list.bullet", action: onMore)
            }
        }
        .themedList()
        .navigationTitle(workout.session?.focus.displayName ?? "Training")
    }

    private func lastText(_ exercise: ExerciseDefinition) -> String? {
        guard let top = workout.lastPerformance(for: exercise.id)?.topSet else { return nil }
        return "Zuletzt: \(workout.weightDisplay.set(top, exercise: exercise))"
    }
}

struct ExerciseRow: View {
    let exercise: ExerciseDefinition
    var lastText: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: exercise.symbol)
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                Text(lastText ?? "\(exercise.muscleGroup.displayName) · \(exercise.equipment.displayName)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

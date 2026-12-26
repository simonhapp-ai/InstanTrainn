import Foundation
import InstanTrainKit

/// Training data access. The workout logic depends on this protocol only.
@MainActor
protocol WorkoutRepository: AnyObject {
    var userId: UUID { get }
    func sessions() -> [WorkoutSession]
    func entries(workoutIds: [UUID]) -> [WorkoutExerciseEntry]
    func sets(entryIds: [UUID]) -> [SetLog]
    func allEntries() -> [WorkoutExerciseEntry]
    func allSets() -> [SetLog]
    func customExercises() -> [CustomExercise]
    func conversionPreferences() -> [ConversionPreference]
    /// Finished runs, rides, Hyrox and mobility sessions (not soft-deleted).
    func sportActivities() -> [SportActivity]
    @discardableResult func save<T: SyncableValue>(_ value: T) -> T
    func delete<T: SyncableValue>(_ value: T)
}

extension WorkoutRepository {
    func activeWorkout() -> WorkoutSession? {
        sessions().filter(\.isActive).max { $0.startedAt < $1.startedAt }
    }

    /// Finished workouts, newest first.
    func completedWorkouts() -> [WorkoutSession] {
        sessions().filter { $0.endedAt != nil && $0.deletedAt == nil }.sorted { $0.startedAt > $1.startedAt }
    }

    func entries(for workoutId: UUID) -> [WorkoutExerciseEntry] {
        entries(workoutIds: [workoutId]).sorted { $0.position < $1.position }
    }

    /// Every exercise performance with at least one completed set, across all workouts.
    func allPerformances() -> [ExercisePerformance] {
        let sessionsById = Dictionary(sessions().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let setsByEntry = Dictionary(grouping: allSets().filter(\.completed), by: \.workoutExerciseId)
        return allEntries().compactMap { entry in
            guard let session = sessionsById[entry.workoutId],
                  let sets = setsByEntry[entry.id], !sets.isEmpty else { return nil }
            return ExercisePerformance(
                workoutId: session.id,
                workoutExerciseId: entry.id,
                exerciseId: entry.resolvedExerciseId,
                date: session.startedAt,
                sets: sets.map(\.asLoggedSet)
            )
        }
    }

    /// Exercise performances of one workout, in workout order.
    func performances(for session: WorkoutSession) -> [(entry: WorkoutExerciseEntry, sets: [SetLog])] {
        let entries = entries(for: session.id)
        let setsByEntry = Dictionary(grouping: sets(entryIds: entries.map(\.id)), by: \.workoutExerciseId)
        return entries.map { entry in
            (entry, (setsByEntry[entry.id] ?? []).filter(\.completed).sorted { $0.setNumber < $1.setNumber })
        }
    }
}

/// SwiftData-backed repository (local-first; uploads happen via the outbox).
@MainActor
final class LocalWorkoutRepository: WorkoutRepository {
    let store: LocalStore
    var userId: UUID { store.userId }

    init(store: LocalStore) {
        self.store = store
    }

    func sessions() -> [WorkoutSession] { store.all(WorkoutSession.self) }
    func entries(workoutIds: [UUID]) -> [WorkoutExerciseEntry] { store.children(WorkoutExerciseEntry.self, of: workoutIds) }
    func sets(entryIds: [UUID]) -> [SetLog] { store.children(SetLog.self, of: entryIds) }
    func allEntries() -> [WorkoutExerciseEntry] { store.all(WorkoutExerciseEntry.self) }
    func allSets() -> [SetLog] { store.all(SetLog.self) }
    func customExercises() -> [CustomExercise] { store.all(CustomExercise.self) }
    func conversionPreferences() -> [ConversionPreference] { store.all(ConversionPreference.self) }
    func sportActivities() -> [SportActivity] { store.all(SportActivity.self) }

    @discardableResult
    func save<T: SyncableValue>(_ value: T) -> T { store.save(value) }

    func delete<T: SyncableValue>(_ value: T) { store.softDelete(value) }
}

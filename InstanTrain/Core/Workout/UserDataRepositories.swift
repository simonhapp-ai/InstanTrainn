import Foundation
import InstanTrainKit

/// Profile, body weight and custom exercises.
@MainActor
final class ProfileRepository {
    let store: LocalStore

    init(store: LocalStore) {
        self.store = store
    }

    func profile() -> UserProfile {
        store.value(UserProfile.self, id: store.userId) ?? UserProfile(id: store.userId, createdAt: .now, updatedAt: .distantPast)
    }

    /// Ensures a local profile exists without overwriting a newer server one.
    func ensureProfile(email: String?) {
        guard store.value(UserProfile.self, id: store.userId) == nil else { return }
        store.save(UserProfile(id: store.userId, email: email))
    }

    @discardableResult
    func save(_ profile: UserProfile) -> UserProfile { store.save(profile) }

    func bodyWeights() -> [BodyWeightEntry] { store.all(BodyWeightEntry.self) }

    @discardableResult
    func logBodyWeight(_ kg: Double, at date: Date = .now) -> BodyWeightEntry {
        store.save(BodyWeightEntry(userId: store.userId, weightKg: kg, measuredAt: date))
    }

    func deleteBodyWeight(_ entry: BodyWeightEntry) { store.softDelete(entry) }

    func customExercise(name: String, muscleGroup: MuscleGroup, equipment: Equipment) -> CustomExercise {
        store.save(CustomExercise(userId: store.userId, name: name, muscleGroup: muscleGroup, equipment: equipment))
    }

    /// Saves an exercise proposed elsewhere (e.g. recognised by voice) with its own id.
    @discardableResult
    func saveCustomExercise(_ exercise: CustomExercise) -> CustomExercise {
        var exercise = exercise
        exercise.userId = store.userId
        return store.save(exercise)
    }
}

/// Training plans (one per location; the most recently used active plan is "current").
@MainActor
final class PlanRepository {
    let store: LocalStore

    init(store: LocalStore) {
        self.store = store
    }

    func plans() -> [TrainingPlan] {
        store.all(TrainingPlan.self).sorted { $0.updatedAt > $1.updatedAt }
    }

    func currentPlan(location: TrainingLocation? = nil) -> TrainingPlan? {
        let candidates = plans().filter(\.isActive)
        if let location { return candidates.first { $0.location == location } }
        return candidates.first
    }

    /// Saves a plan; an active plan replaces the previous active plan of the same location.
    @discardableResult
    func save(_ plan: TrainingPlan) -> TrainingPlan {
        if plan.isActive {
            for var other in plans() where other.id != plan.id && other.isActive && other.location == plan.location {
                other.isActive = false
                store.save(other)
            }
        }
        return store.save(plan)
    }

    func delete(_ plan: TrainingPlan) { store.softDelete(plan) }

    /// Marks a plan as used (it becomes the current plan shown first).
    func touch(_ plan: TrainingPlan) { store.save(plan) }
}

/// Bio-age answers stay on this device only (lifestyle/health information).
@MainActor
struct BioAgeStore {
    let userId: UUID
    var defaults: UserDefaults = .standard

    private var key: String { "bioage.answers.\(userId)" }

    func load() -> BioAgeAnswers? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(BioAgeAnswers.self, from: $0) }
    }

    func save(_ answers: BioAgeAnswers) {
        if let data = try? JSONEncoder().encode(answers) { defaults.set(data, forKey: key) }
    }
}

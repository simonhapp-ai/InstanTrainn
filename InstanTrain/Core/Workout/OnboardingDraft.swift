import Foundation
import InstanTrainKit

/// Everything the onboarding collects. Kept on the device until an account exists,
/// then applied once to the profile (and turned into the first training plan).
struct OnboardingDraft: Codable, Equatable {
    var name = ""
    var birthYear: Int?
    var sex: Sex?
    var heightCm: Double?
    var weightKg: Double?
    /// Desired body weight – calories and macros are derived from it.
    var targetWeightKg: Double?
    var units: WeightUnit = .kg
    var goal: GoalPhase = .maintenance
    /// Plan style – set in the plan setup, the onboarding keeps the default.
    var style: TrainingStyle = .volume
    var programWeeks = 12
    var experience: ExperienceLevel = .underOneYear
    var benchmarks: [StrengthBenchmark] = []
    var endurance = EnduranceBenchmarks()
    var injuries: [Injury] = []
    // Plan
    /// What the user trains, most important first (nil = not asked → weight training).
    var disciplines: [TrainingDiscipline]?
    var location: TrainingLocation = .gym
    var equipment: Set<AvailableEquipment> = TrainingLocation.gym.defaultEquipment
    var weekdays: [Int] = [1, 3, 5]
    var sessionMinutes = 60
    var subGoals: [SubGoal] = [.muscle]
    var preferredExerciseIds: [UUID] = []
    /// Split choice (nil = automatic, the recommendation for the number of days).
    var split: PlanSplit?
    /// Rest between sets (nil = fitting the exercise).
    var restSeconds: Int?
    /// "Selbst bauen": the days exactly as the user put them together (nil = the plan is generated).
    var customPlanDays: [CustomPlanDay]?
    var customPlanName: String?
    /// Exercises the user created during the onboarding (saved with the account).
    var customExercises: [CustomExercise]?

    /// The library plus the exercises created in the onboarding.
    var catalog: ExerciseCatalog { ExerciseCatalog(custom: (customExercises ?? []).map(\.definition)) }
    // Optional extras
    var bioAge: BioAgeAnswers?
    var wantsHealth = false

    var age: Int? { birthYear.map { Calendar.current.component(.year, from: .now) - $0 } }

    var sports: [TrainingDiscipline] {
        // Only what is offered (voice answers may name running etc.): gym and/or Hyrox.
        get {
            let offered = (disciplines ?? []).filter(TrainingDiscipline.offered.contains)
            return offered.isEmpty ? [.strength] : offered
        }
        set { disciplines = newValue.isEmpty ? nil : newValue }
    }

    var planRequest: PlanRequest {
        PlanRequest(location: location, equipment: equipment, weekdays: weekdays, sessionMinutes: sessionMinutes,
                    experience: experience, goal: goal, subGoals: subGoals, injuries: injuries,
                    preferredExerciseIds: preferredExerciseIds, split: split ?? .automatic, restSeconds: restSeconds,
                    disciplines: sports, easyPaceSecondsPerKm: endurance.easyPaceSecondsPerKm)
            .with(style: style)
    }

    /// Profile preview while the user is still typing.
    func strengthProfile(history: [ExercisePerformance] = []) -> StrengthProfile {
        StrengthProfileBuilder.build(performances: history, benchmarks: benchmarks, endurance: endurance,
                                     bodyWeight: weightKg, sex: sex, experience: experience, age: age)
    }

    // MARK: Persistence

    private static let key = "onboarding.draft.v2"

    static func load(from defaults: UserDefaults = .standard) -> OnboardingDraft? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(OnboardingDraft.self, from: $0) }
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Inputs the strength profile needs from the user profile.
struct StrengthProfileInputs {
    var benchmarks: [StrengthBenchmark] = []
    var endurance: EnduranceBenchmarks?
    var bodyWeight: Double?
    var sex: Sex?
    var experience: ExperienceLevel?
    var age: Int?
}

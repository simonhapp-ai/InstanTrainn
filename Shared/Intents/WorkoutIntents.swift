import AppIntents
import InstanTrainKit

// Compiled into the app *and* the widget extension (the widget needs the types
// for its buttons). `LiveActivityIntent`s always run in the app process, where
// `WorkoutIntentBridge` forwards them to the single WorkoutService – no
// duplicated workout logic in the extension.

nonisolated struct CompleteSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Complete Set"
    static let description = IntentDescription("Logs the prepared set of the current exercise.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.completeSet)
        return .result()
    }
}

nonisolated struct IncreaseWeightIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Increase Weight"
    static let description = IntentDescription("Adds one weight step to the prepared set.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.adjustWeight(steps: 1))
        return .result()
    }
}

nonisolated struct DecreaseWeightIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Decrease Weight"
    static let description = IntentDescription("Removes one weight step from the prepared set.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.adjustWeight(steps: -1))
        return .result()
    }
}

nonisolated struct IncreaseRepsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Increase Reps"
    static let description = IntentDescription("Adds one repetition to the prepared set.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.adjustReps(by: 1))
        return .result()
    }
}

nonisolated struct DecreaseRepsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Decrease Reps"
    static let description = IntentDescription("Removes one repetition from the prepared set.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.adjustReps(by: -1))
        return .result()
    }
}

nonisolated struct RepeatSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Repeat Last Set"
    static let description = IntentDescription("Prepares the same weight and reps as the previous set.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.repeatLastSet)
        return .result()
    }
}

nonisolated struct NextExerciseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Next Exercise"
    static let description = IntentDescription("Moves to the next exercise of the workout.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.nextExercise)
        return .result()
    }
}

nonisolated struct StartRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Rest"
    static let description = IntentDescription("Starts the planned rest timer.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.startRest)
        return .result()
    }
}

nonisolated struct SkipSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skip Set"
    static let description = IntentDescription("Skips the current set without logging it.")

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.skipSet)
        return .result()
    }
}

nonisolated struct OpenWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Workout"
    static let description = IntentDescription("Opens the current workout, or starts a new one.")
    static let openAppWhenRun = true

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkoutIntentBridge.perform(.openWorkout)
        return .result()
    }
}

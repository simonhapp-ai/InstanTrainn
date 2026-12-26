import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif

/// Small, deterministic state shared by the Live Activity and the widget.
/// Built locally by the app's WorkoutService – no network involved.
public struct WorkoutActivityState: Codable, Hashable, Sendable {
    public var exerciseName: String
    public var setNumber: Int
    public var plannedSets: Int
    /// e.g. "80 × 10", empty if there is no history.
    public var lastPerformance: String
    /// e.g. "82.5" in the user's unit.
    public var weightText: String
    public var unitSymbol: String
    public var reps: Int
    public var repsLabel: String
    /// Effective start for the running timer (start date shifted by paused time).
    public var timerStart: Date
    public var isPaused: Bool
    public var pausedElapsed: TimeInterval
    public var completedSets: Int
    /// Short label for the weight step quick action, e.g. "2.5".
    public var stepText: String
    /// Rest after the last set: when it started and how long it should be (nil = not resting).
    /// Optional so older widget snapshots still decode.
    public var restStartedAt: Date?
    public var restSeconds: Int?
    /// What to do better than last time: "+2,5 kg", "+1 Wdh." (nil without history).
    public var hint: String?
    /// The rest the plan sets for this exercise (for the "Pause" button), in seconds.
    public var plannedRestSeconds: Int?
    /// Left column: "Letztes Mal" (the same set of the last workout), "Satz 1 heute" or "Start".
    public var compareLabel: String?
    /// "80 kg × 8", or "geschätzt" / "umgerechnet" for a first time.
    public var compareText: String?

    public init(
        exerciseName: String, setNumber: Int, plannedSets: Int, lastPerformance: String,
        weightText: String, unitSymbol: String, reps: Int, repsLabel: String = "Wdh.",
        timerStart: Date, isPaused: Bool = false, pausedElapsed: TimeInterval = 0,
        completedSets: Int = 0, stepText: String = "2.5", restStartedAt: Date? = nil, restSeconds: Int? = nil,
        hint: String? = nil, plannedRestSeconds: Int? = nil, compareLabel: String? = nil, compareText: String? = nil
    ) {
        self.exerciseName = exerciseName
        self.setNumber = setNumber
        self.plannedSets = plannedSets
        self.lastPerformance = lastPerformance
        self.weightText = weightText
        self.unitSymbol = unitSymbol
        self.reps = reps
        self.repsLabel = repsLabel
        self.timerStart = timerStart
        self.isPaused = isPaused
        self.pausedElapsed = pausedElapsed
        self.completedSets = completedSets
        self.stepText = stepText
        self.restStartedAt = restStartedAt
        self.restSeconds = restSeconds
        self.hint = hint
        self.plannedRestSeconds = plannedRestSeconds
        self.compareLabel = compareLabel
        self.compareText = compareText
    }

    /// "2:00" for the rest button.
    public var plannedRestText: String {
        let seconds = plannedRestSeconds ?? 120
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    /// End of the recommended rest, if a rest is running.
    public var restEndsAt: Date? {
        guard let restStartedAt, let restSeconds, restSeconds > 0 else { return nil }
        return restStartedAt.addingTimeInterval(TimeInterval(restSeconds))
    }

    public func isResting(at date: Date = .now) -> Bool { restEndsAt.map { $0 > date } ?? false }

    public var setProgressText: String { "Satz \(setNumber) / \(max(plannedSets, setNumber))" }
    public var todayText: String { weightText.isEmpty ? "\(reps) \(repsLabel)" : "\(weightText) × \(reps)" }

    public static let placeholder = WorkoutActivityState(
        exerciseName: "Bankdrücken", setNumber: 2, plannedSets: 3, lastPerformance: "80 × 10",
        weightText: "82.5", unitSymbol: "kg", reps: 10, timerStart: .now.addingTimeInterval(-1_260),
        restStartedAt: .now.addingTimeInterval(-48), restSeconds: 120, hint: "+2,5 kg", plannedRestSeconds: 120,
        compareLabel: "Letztes Mal", compareText: "80 × 10"
    )
}

#if os(iOS) && canImport(ActivityKit)
public struct WorkoutActivityAttributes: ActivityAttributes {
    public typealias ContentState = WorkoutActivityState
    public var workoutId: UUID
    public var focusName: String

    public init(workoutId: UUID, focusName: String) {
        self.workoutId = workoutId
        self.focusName = focusName
    }
}
#endif

/// Snapshot written to the shared App Group for the home-screen widget.
public struct WidgetWorkoutSnapshot: Codable, Hashable, Sendable {
    public var isActive: Bool
    public var state: WorkoutActivityState?
    public var updatedAt: Date

    public init(isActive: Bool, state: WorkoutActivityState?, updatedAt: Date = .now) {
        self.isActive = isActive
        self.state = state
        self.updatedAt = updatedAt
    }

    public static let storageKey = "widget.workoutSnapshot"
    public static let inactive = WidgetWorkoutSnapshot(isActive: false, state: nil)

    public static func load(from defaults: UserDefaults?) -> WidgetWorkoutSnapshot {
        guard let data = defaults?.data(forKey: storageKey),
              let snapshot = try? JSONDecoder().decode(WidgetWorkoutSnapshot.self, from: data)
        else { return .inactive }
        return snapshot
    }

    public func save(to defaults: UserDefaults?) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults?.set(data, forKey: Self.storageKey)
    }
}

/// Quick actions available from the Live Activity, widget and App Intents.
public enum WorkoutQuickAction: Hashable, Sendable {
    case completeSet
    case adjustWeight(steps: Int)
    case adjustReps(by: Int)
    case repeatLastSet
    case nextExercise
    /// Starts the planned rest right away (without logging a set).
    case startRest
    /// Skips the current set without logging it (moves on after the last one).
    case skipSet
    /// Bring the workout screen to the front (UI-level, ignored by the workout logic).
    case openWorkout
}

/// Routes App Intent executions into the app's single WorkoutService.
/// The app registers the handler at launch; the widget extension never does,
/// because `LiveActivityIntent`s run in the app process.
@MainActor
public enum WorkoutIntentBridge {
    public static var handler: (@MainActor (WorkoutQuickAction) async -> Void)?

    public static func perform(_ action: WorkoutQuickAction) async {
        await handler?(action)
    }
}

/// Values shared between the app and its extensions.
public enum SharedConfiguration {
    /// Read from the `AppGroupIdentifier` Info.plist key (set from the xcconfig).
    public static var appGroupIdentifier: String? {
        Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String
    }

    public static var sharedDefaults: UserDefaults? {
        appGroupIdentifier.flatMap { UserDefaults(suiteName: $0) }
    }

    /// Read from the `AppURLScheme` Info.plist key (set from the xcconfig).
    public static var urlScheme: String {
        (Bundle.main.object(forInfoDictionaryKey: "AppURLScheme") as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? "instantrain"
    }

    public static var workoutURL: URL { URL(string: "\(urlScheme)://workout")! }
    /// Opens the running workout at the current set to type or change values.
    public static var editSetURL: URL { URL(string: "\(urlScheme)://workout/edit")! }
    public static var startWorkoutURL: URL { URL(string: "\(urlScheme)://start")! }
}

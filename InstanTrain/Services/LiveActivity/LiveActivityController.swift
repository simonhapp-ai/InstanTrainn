import Foundation
import InstanTrainKit
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Shows the active workout outside the app (Live Activity / Dynamic Island).
@MainActor
protocol LiveActivityControlling: AnyObject {
    /// Starts the activity if needed, otherwise updates it.
    func show(workoutId: UUID, focusName: String, state: WorkoutActivityState)
    func end(finalState: WorkoutActivityState?)
}

@MainActor
final class LiveActivityController: LiveActivityControlling {
    /// Off until the user says yes on the first "LOS" (or in Einstellungen).
    static let enabledKey = "liveActivity.enabled"
    private let analytics: ProductAnalytics?
    /// Only ids are kept on the main actor; `Activity` objects are looked up where they are used.
    private var activityId: String?
    private var activityWorkoutId: UUID?
    private var updateTask: Task<Void, Never>?

    init(analytics: ProductAnalytics?) {
        self.analytics = analytics
        #if canImport(ActivityKit)
        // Re-attach to an activity that survived an app relaunch.
        if let existing = Activity<WorkoutActivityAttributes>.activities.first {
            activityId = existing.id
            activityWorkoutId = existing.attributes.workoutId
        }
        #endif
    }

    func show(workoutId: UUID, focusName: String, state: WorkoutActivityState) {
        #if canImport(ActivityKit)
        // Stale at the end of the rest: the lock screen then shows "Bereit für Satz N" without the app.
        let content = ActivityContent(state: state, staleDate: state.restEndsAt.flatMap { $0 > .now ? $0 : nil })
        if let activityId, activityWorkoutId == workoutId {
            updateTask?.cancel()
            updateTask = Task.detached { await Self.update(id: activityId, content: content) }
            return
        }
        // A different workout's activity is still around: end it first.
        if activityId != nil {
            Task.detached { await Self.endAll(content: nil) }
            activityId = nil
            activityWorkoutId = nil
        }
        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            AppLog.workout.info("Live Activities are disabled by the user")
            return
        }
        do {
            let activity = try Activity.request(
                attributes: WorkoutActivityAttributes(workoutId: workoutId, focusName: focusName),
                content: content,
                pushType: nil
            )
            activityId = activity.id
            activityWorkoutId = workoutId
            analytics?.track(.liveActivityStarted)
        } catch {
            AppLog.workout.error("Live Activity request failed: \(error.localizedDescription, privacy: .public)")
        }
        #endif
    }

    func end(finalState: WorkoutActivityState?) {
        #if canImport(ActivityKit)
        updateTask?.cancel()
        activityId = nil
        activityWorkoutId = nil
        let content = finalState.map { ActivityContent(state: $0, staleDate: nil) }
        Task.detached { await Self.endAll(content: content) }
        #endif
    }

    #if canImport(ActivityKit)
    nonisolated private static func update(id: String, content: ActivityContent<WorkoutActivityState>) async {
        for activity in Activity<WorkoutActivityAttributes>.activities where activity.id == id {
            await activity.update(content)
        }
    }

    nonisolated private static func endAll(content: ActivityContent<WorkoutActivityState>?) async {
        for activity in Activity<WorkoutActivityAttributes>.activities {
            await activity.end(content, dismissalPolicy: .immediate)
        }
    }
    #endif
}

/// Writes the small widget snapshot into the shared App Group and reloads the widget.
@MainActor
protocol WidgetSnapshotPublishing: AnyObject {
    func publish(_ snapshot: WidgetWorkoutSnapshot)
}

@MainActor
final class WidgetSnapshotPublisher: WidgetSnapshotPublishing {
    private var lastPublished: WidgetWorkoutSnapshot?

    private var pending: Task<Void, Never>?

    /// Coalesced: tapping weight ± five times writes and reloads the widget once, ~0.6 s later – never
    /// on the tap itself. Start/end of a workout go out at once.
    func publish(_ snapshot: WidgetWorkoutSnapshot) {
        var comparable = snapshot
        comparable.updatedAt = lastPublished?.updatedAt ?? snapshot.updatedAt
        guard comparable != lastPublished else { return }
        let changesActivity = snapshot.isActive != (lastPublished?.isActive ?? false)
        lastPublished = snapshot
        pending?.cancel()
        pending = Task { @MainActor in
            if !changesActivity {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            snapshot.save(to: SharedConfiguration.sharedDefaults)
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }
}

/// No-op implementations for tests and previews.
@MainActor
final class NoopLiveActivityController: LiveActivityControlling {
    private(set) var lastState: WorkoutActivityState?
    private(set) var isShowing = false
    func show(workoutId: UUID, focusName: String, state: WorkoutActivityState) {
        lastState = state
        isShowing = true
    }
    func end(finalState: WorkoutActivityState?) { isShowing = false }
}

@MainActor
final class NoopWidgetSnapshotPublisher: WidgetSnapshotPublishing {
    private(set) var last: WidgetWorkoutSnapshot?
    func publish(_ snapshot: WidgetWorkoutSnapshot) { last = snapshot }
}

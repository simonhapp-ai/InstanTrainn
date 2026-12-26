import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import InstanTrainKit

@main
struct InstanTrainWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutStatusWidget()
        WorkoutLiveActivityWidget()
    }
}

// MARK: - Home screen widget (one small use case)

struct WorkoutStatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetWorkoutSnapshot
}

struct WorkoutStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkoutStatusEntry {
        WorkoutStatusEntry(date: .now, snapshot: WidgetWorkoutSnapshot(isActive: true, state: .placeholder))
    }

    func getSnapshot(in context: Context, completion: @escaping (WorkoutStatusEntry) -> Void) {
        completion(WorkoutStatusEntry(date: .now, snapshot: context.isPreview
            ? WidgetWorkoutSnapshot(isActive: true, state: .placeholder)
            : WidgetWorkoutSnapshot.load(from: SharedConfiguration.sharedDefaults)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WorkoutStatusEntry>) -> Void) {
        let entry = WorkoutStatusEntry(date: .now, snapshot: WidgetWorkoutSnapshot.load(from: SharedConfiguration.sharedDefaults))
        // The app reloads timelines on every change; this is only a safety refresh.
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct WorkoutStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WorkoutStatusWidget", provider: WorkoutStatusProvider()) { entry in
            WorkoutStatusWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Training")
        .description("Training starten oder aktuellen Satz sehen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WorkoutStatusWidgetView: View {
    let entry: WorkoutStatusEntry

    var body: some View {
        if entry.snapshot.isActive, let state = entry.snapshot.state, state.setNumber > 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.exerciseName.uppercased())
                    .font(.caption.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
                Text(state.todayText).font(.title2.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6)
                Text(state.setProgressText).font(.subheadline)
                Spacer(minLength: 0)
                if !state.lastPerformance.isEmpty {
                    Text("Zuletzt \(state.lastPerformance)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SharedConfiguration.workoutURL)
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "figure.strengthtraining.traditional").font(.title2).foregroundStyle(.tint)
                Spacer(minLength: 0)
                Text("TRAINING\nSTARTEN").font(.headline.weight(.bold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SharedConfiguration.startWorkoutURL)
            .accessibilityLabel("Training starten")
        }
    }
}

// MARK: - Live Activity (Lock Screen + Dynamic Island)

/// Brand colours of the app (the widget has no access to the app's Theme).
enum WidgetColors {
    static let accent = Color(red: 1.0, green: 0.45, blue: 0.1)
    static let accentEdge = Color(red: 0.78, green: 0.31, blue: 0.0)
    static let training = Color(red: 0.25, green: 0.75, blue: 1.0)
    static let ready = Color(red: 0.40, green: 0.82, blue: 0.12)
    static let key = Color.white.opacity(0.14)
}

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenWorkoutView(state: context.state, isStale: context.isStale)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(SharedConfiguration.workoutURL)
        } dynamicIsland: { context in
            let state = context.state
            let resting = state.isResting() && !context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.exerciseName).font(.headline).lineLimit(1)
                        Text(state.setProgressText).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        WorkoutTimerText(state: state).font(.headline.monospacedDigit())
                        Text("Training").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if state.setNumber > 0 {
                            SetHeadline(state: state)
                            RestRow(state: state, isStale: context.isStale)
                            SetActions(state: state)
                        }
                    }
                }
            } compactLeading: {
                Text(state.setNumber > 0 ? "\(state.setNumber)/\(state.plannedSets)" : "–")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(WidgetColors.accent)
            } compactTrailing: {
                if resting, let start = state.restStartedAt, let end = state.restEndsAt {
                    Text(timerInterval: start...end, countsDown: true)
                        .font(.caption.monospacedDigit()).foregroundStyle(WidgetColors.training)
                        .frame(maxWidth: 44)
                } else {
                    Text(state.todayText).font(.caption.monospacedDigit()).lineLimit(1)
                }
            } minimal: {
                if resting, let start = state.restStartedAt, let end = state.restEndsAt {
                    ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular).tint(WidgetColors.training)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional")
                }
            }
            .widgetURL(SharedConfiguration.workoutURL)
            .keylineTint(WidgetColors.accent)
        }
    }
}

/// Lock screen (Apple allows ~160 pt; fits under Spotify – iOS stacks both): the set big,
/// last time + what to beat, the rest timer, and three keys: ✓ done · skip · change.
struct LockScreenWorkoutView: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(state.exerciseName).font(.headline.weight(.heavy)).lineLimit(1)
                Spacer(minLength: 4)
                if state.setNumber > 0 {
                    Text(state.setProgressText).font(.subheadline.weight(.heavy)).monospacedDigit()
                        .foregroundStyle(WidgetColors.accent)
                }
            }
            if state.setNumber > 0 {
                SetHeadline(state: state)
                RestRow(state: state, isStale: isStale)
                SetActions(state: state)
            } else {
                HStack {
                    Label { WorkoutTimerText(state: state) } icon: { Image(systemName: "stopwatch") }
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                }
                Link(destination: SharedConfiguration.workoutURL) {
                    Label("Erste Übung wählen", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(WidgetColors.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
        }
        .foregroundStyle(.white)
    }
}

/// Two columns: what you did last time in this set → what to do today (plus the step to beat it).
struct SetHeadline: View {
    let state: WorkoutActivityState

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text((state.compareLabel ?? "Letztes Mal").uppercased())
                    .font(.caption2.weight(.heavy)).foregroundStyle(.secondary).lineLimit(1)
                Text(state.compareText ?? (state.lastPerformance.isEmpty ? "–" : state.lastPerformance))
                    .font(.system(size: 20, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75)).minimumScaleFactor(0.6).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.right").font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                .padding(.bottom, 5)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("HEUTE").font(.caption2.weight(.heavy)).foregroundStyle(WidgetColors.accent)
                    if let hint = state.hint {
                        Label(hint, systemImage: "arrow.up.right").font(.caption2.weight(.heavy)).lineLimit(1)
                            .foregroundStyle(WidgetColors.ready)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(state.todayText).font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                    if !state.weightText.isEmpty {
                        Text(state.unitSymbol).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.compareLabel ?? "Letztes Mal") \(state.compareText ?? state.lastPerformance), heute \(state.todayText)\(state.hint.map { ", \($0)" } ?? "")")
    }
}

/// Rest countdown with a bar while resting; otherwise the workout time and a "Pause" key.
struct RestRow: View {
    let state: WorkoutActivityState
    let isStale: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let start = state.restStartedAt, let end = state.restEndsAt, end > .now, !isStale {
                Image(systemName: "timer").font(.caption.weight(.bold)).foregroundStyle(WidgetColors.training)
                ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(WidgetColors.training)
                Text(timerInterval: start...end, countsDown: true)
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundStyle(WidgetColors.training)
                    .frame(width: 44, alignment: .trailing)
            } else {
                if state.restSeconds != nil || isStale {
                    Label("Bereit für Satz \(state.setNumber)", systemImage: "bolt.fill")
                        .font(.caption.weight(.heavy)).foregroundStyle(WidgetColors.ready)
                } else {
                    Label { WorkoutTimerText(state: state) } icon: { Image(systemName: "stopwatch") }
                        .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button(intent: StartRestIntent()) {
                    Label("Pause \(state.plannedRestText)", systemImage: "timer")
                        .font(.caption.weight(.heavy))
                        .padding(.horizontal, 10).frame(minHeight: 26)
                        .background(WidgetColors.training.opacity(0.3), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause \(state.plannedRestText) starten")
            }
        }
    }
}

/// ✓ logs the prepared set (rest starts, next exercise after the last set) · skip · change.
struct SetActions: View {
    let state: WorkoutActivityState

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: CompleteSetIntent()) {
                Label("Satz geschafft", systemImage: "checkmark")
                    .font(.subheadline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(WidgetColors.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WidgetColors.accentEdge)
                            .frame(height: 3).mask(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Satz \(state.setNumber) geschafft: \(state.todayText)")
            Button(intent: SkipSetIntent()) {
                Image(systemName: "forward.fill").font(.subheadline.weight(.bold)).frame(width: 44, height: 38)
                    .background(WidgetColors.key, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Satz überspringen")
            Link(destination: SharedConfiguration.editSetURL) {
                Image(systemName: "square.and.pencil").font(.subheadline.weight(.bold)).frame(width: 44, height: 38)
                    .background(WidgetColors.key, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .accessibilityLabel("Ändern – öffnet die App beim Satz")
        }
    }
}

struct WorkoutTimerText: View {
    let state: WorkoutActivityState

    var body: some View {
        if state.isPaused {
            Text(Self.clock(state.pausedElapsed)).accessibilityLabel("Pausiert")
        } else {
            Text(timerInterval: state.timerStart...Date.distantFuture, countsDown: false)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 64, alignment: .leading)
        }
    }

    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

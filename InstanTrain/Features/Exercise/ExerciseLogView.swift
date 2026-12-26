import SwiftUI
import InstanTrainKit

/// The most important screen – three blocks, nothing else:
/// 1. **Übung**: what you train and where, the trained muscles on the athlete; below it three keys
///    (Wechseln · Einsprechen · Fotografieren). The same block shows a voice/photo change in place.
/// 2. **Satz**: last time and today in one – the same set of the last workout, today's goal and one
///    big "abschließen" button.
/// 3. **Nächste Übung**.
struct ExerciseLogView: View {
    let entry: WorkoutExerciseEntry
    let exercise: ExerciseDefinition

    @Environment(WorkoutService.self) private var workout
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow = ExerciseChangeFlow()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ExerciseFocusCard(entry: entry, exercise: exercise, flow: flow).id("top")
                    SetCard(entry: entry, exercise: exercise)
                    NextExerciseCard().id("next")
                }
                .padding()
                .animation(reduceMotion ? nil : Theme.Motion.step, value: entry.id)
            }
            // After the last planned set the workout moves on by itself – show the new exercise from the top.
            .onChange(of: entry.id) { _, _ in
                withAnimation(reduceMotion ? nil : Theme.Motion.step) { proxy.scrollTo("top", anchor: .top) }
            }
            .onAppear {
                #if DEBUG
                if UserDefaults.standard.string(forKey: "uiPreview") == "workout-next" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { proxy.scrollTo("next", anchor: .bottom) }
                }
                #endif
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.success, trigger: workout.totalCompletedSets) { old, new in new > old }
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: workout.latestRecordSetId) { _, new in new != nil }
        .onChange(of: entry.id) { _, _ in flow.cancel() }
        .onDisappear { flow.cancel() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { hideKeyboard() }
            }
        }
        .onAppear {
            #if DEBUG
            if let phase = AppModel.previewChangePhase(for: exercise) { flow.preview(phase) }
            #endif
        }
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// Small gold/orange "PR" capsule – appears inline, never blocks.
struct PRBadge: View {
    let record: PersonalRecord
    var compact = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "trophy.fill")
            Text(compact ? "PR" : "PR · \(record.kind == .weight ? "Bestgewicht" : "Bestleistung")")
        }
        .font(.caption.weight(.heavy))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .chunky(.gold, shape: Capsule(), lip: 2)
        .accessibilityLabel(record.title)
    }
}

/// Large inline number field: tap to type, no extra screen.
struct EditableNumber: View {
    let value: Double
    let format: (Double) -> String
    let parse: (String) -> Double?
    let onCommit: (Double) -> Void
    let keyboard: UIKeyboardType
    let accessibilityLabel: String

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .font(.system(size: 36, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .focused($focused)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(format(value))
            .onAppear { text = format(value) }
            .onChange(of: value) { _, newValue in
                if !focused { text = format(newValue) }
            }
            .onChange(of: focused) { _, isFocused in
                if isFocused {
                    text = format(value)
                } else if let parsed = parse(text), parsed.isFinite, parsed >= 0, parsed < 10_000 {
                    onCommit(parsed)
                } else {
                    text = format(value)
                }
            }
    }
}

/// Counts the rest since the last set against the recommended rest. Never blocks:
/// you can log the next set at any time; at the target it turns green with one soft haptic.
struct RestTimerLabel: View {
    let since: Date
    var target: Int = 120
    var nextSet: Int = 2

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(since))
            let ready = elapsed >= Double(target)
            VStack(spacing: 6) {
                HStack {
                    Label(ready ? "Bereit für Satz \(nextSet)" : "Pause \(DateText.clock(elapsed))",
                          systemImage: ready ? "bolt.fill" : "timer")
                        .font(.footnote.weight(ready ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(ready ? Theme.positive : .secondary)
                    Spacer()
                    Text("Ziel \(DateText.clock(Double(target)))").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                }
                ProgressView(value: min(elapsed, Double(target)), total: Double(target))
                    .tint(ready ? Theme.positive : Theme.accent.opacity(0.7))
            }
            .sensoryFeedback(.success, trigger: ready) { _, new in new }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pause seit dem letzten Satz")
    }
}

/// Shows that a starting weight is an estimate – never a fact.
struct ConversionBanner: View {
    let suggestion: StartingSuggestion
    let exercise: ExerciseDefinition
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = workout.weightDisplay
        if let text = explanation(display: display) {
            VStack(alignment: .leading, spacing: 6) {
                Label(headline(display: display), systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.5), lineWidth: 2))
            .accessibilityElement(children: .combine)
        }
    }

    private func headline(display: WeightDisplay) -> String {
        if let weight = suggestion.weight, weight > 0 {
            return "Vorgeschlagener Start: \(display.load(weight, exercise: exercise))"
        }
        return "Vorgeschlagen: \(suggestion.reps ?? exercise.targetReps)\(exercise.unitType == .duration ? " s" : " Wdh.")"
    }

    private func explanation(display: WeightDisplay) -> String? {
        switch suggestion.basis {
        case .conversion(let sourceId, let sourceSet, let factor):
            guard let source = workout.catalog.exercise(id: sourceId) else { return nil }
            let factorText = factor.value.formatted(.number.precision(.fractionLength(2)))
            return "Geschätzt aus \(source.title) \(display.set(sourceSet, exercise: source)) (≈ ×\(factorText)). Ein Startpunkt – tippe aufs Gewicht, um es zu ändern."
        case .strengthProfile(let oneRepMax, let source):
            guard let oneRepMax else {
                return "Aus deiner Ausdauer abgeleitet. Ein Startpunkt – passe die Wiederholungen an."
            }
            let reference = ExerciseLibrary.exercises.first { $0.conversionGroup == exercise.conversionGroup && $0.relativeLoad == 1.0 }
            let level = display.withUnit(WorkoutMath.roundNearest(oneRepMax, step: 0.5))
            return "Noch kein Verlauf für diese Übung – geschätzt aus deinem Kraftprofil (\(reference?.title ?? "Referenz")-Niveau ≈ \(level), \(source.displayName)). Tippe aufs Gewicht, um es zu ändern."
        case .ownHistory, .none:
            return nil
        }
    }
}

struct FlowSets: View {
    let sets: [LoggedSet]
    let exercise: ExerciseDefinition
    var highlight: Int?
    let display: WeightDisplay

    var body: some View {
        HStack(spacing: 8) {
            ForEach(sets, id: \.setNumber) { set in
                let isHighlighted = set.setNumber == highlight
                Text(display.set(set, exercise: exercise))
                    .font(.title3.weight(isHighlighted ? .bold : .medium))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(isHighlighted ? Theme.accentSoft : Theme.background,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isHighlighted ? Theme.accent : Theme.border, lineWidth: 2))
                    .accessibilityLabel("Satz \(set.setNumber): \(display.set(set, exercise: exercise))")
            }
        }
    }
}

/// "Wie viele hättest du noch geschafft?" – three keys under the first set of a new exercise.
/// Optional: ignoring it keeps the estimate, tapping turns it into a measurement.
struct CalibrationKeys: View {
    let onPick: (WorkoutService.Reserve) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Neue Übung: Wie viele hättest du noch geschafft?")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(WorkoutService.Reserve.allCases, id: \.self) { reserve in
                    Button { onPick(reserve) } label: {
                        Text(reserve.title).font(.headline.weight(.heavy)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.tile(corner: 12))
                    .accessibilityLabel(reserve == .none ? "Keine mehr" : "\(reserve.title) mehr")
                }
            }
            Text("Damit stimmt das Gewicht ab dem nächsten Satz – und für ähnliche Übungen.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

import SwiftUI
import InstanTrainKit

/// What the in-map bubble shows for a muscle: strength as % of the biological limit,
/// the three main exercises with estimated start weights, and (in "Verstehen") the week.
struct MuscleInsight: Equatable {
    struct Line: Hashable {
        var title: String
        /// "8–12 Wdh. ≈ 60 kg", or the own best set "80 kg × 8".
        var value: String
        /// "1RM ≈ 95 kg" (weighted exercises).
        var oneRepMax: String? = nil
        var source: String
    }

    var muscle: MuscleGroup
    var percent: Int
    var level: StrengthLevel
    var lines: [Line]
    var limitText: String?
    var weekText: String?

    /// - Parameter start: start text + source for an exercise (own history first); nil = profile estimate.
    static func make(_ muscle: MuscleGroup, profile: StrengthProfile, unit: WeightUnit,
                     library: [ExerciseDefinition] = ExerciseLibrary.exercises, usage: [UUID: ExerciseUsage] = [:],
                     start: ((ExerciseDefinition) -> (String, StrengthSource)?)? = nil,
                     weekText: String? = nil) -> MuscleInsight {
        let display = WeightDisplay(unit: unit)
        let lines = StrengthMap.mainExercises(for: muscle, library: library, usage: usage).map { exercise -> Line in
            if let (text, source) = start?(exercise) { return Line(title: exercise.title, value: text, source: source.displayName) }
            let metrics = ExerciseStrength(exercise: exercise, profile: profile, best: nil)
            if let line = metrics.line(exercise: exercise, display: display) { return line }
            let source = (profile.strength(for: exercise)?.source ?? .estimated).displayName
            if let reps = profile.targetReps(for: exercise) {
                return Line(title: exercise.title, value: exercise.unitType == .duration ? "≈ \(reps) s" : "≈ \(reps) Wdh.", source: source)
            }
            return Line(title: exercise.title, value: "\(exercise.repRange.lowerBound)–\(exercise.repRange.upperBound) Wdh.", source: "geschätzt")
        }
        let limit = StrengthMap.limitOneRepMax(for: muscle, profile: profile).map {
            "100 % = biologische Grenze deiner Gewichtsklasse (≈ \(display.withUnit($0.kg)) \($0.exercise.title), 1RM)"
        }
        return MuscleInsight(muscle: muscle, percent: StrengthMap.percent(for: muscle, profile: profile),
                             level: StrengthMap.level(for: muscle, profile: profile), lines: lines, limitText: limit, weekText: weekText)
    }
}

/// 0–100 % of the biological limit with a tick at 70 % ("gut trainiert").
struct LimitBar: View {
    let percent: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ChunkyProgressBar(value: percent / 100, height: 10)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Rectangle().fill(Theme.ink.opacity(0.55)).frame(width: 2, height: 14)
                            .offset(x: proxy.size.width * 0.7 - 1, y: -2)
                    }
                }
            GeometryReader { proxy in
                Text("gut trainiert").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(x: proxy.size.width * 0.7 - 26)
            }
            .frame(height: 11)
        }
        .accessibilityElement()
        .accessibilityLabel("\(Int(percent)) Prozent der biologischen Grenze, 70 Prozent entspricht gut trainiert")
    }
}

/// "Genauere Daten": the reference lifts of a muscle and the body weight (= weight class),
/// with a live preview of the muscle's share of the limit.
struct MuscleStrengthEditor: View {
    let muscle: MuscleGroup
    let unit: WeightUnit
    let profileFor: ([StrengthBenchmark], Double?) -> StrengthProfile
    let onSave: ([StrengthBenchmark], Double?) -> Void
    @State private var benchmarks: [StrengthBenchmark]
    @State private var bodyWeight: Double?
    @Environment(\.dismiss) private var dismiss

    init(muscle: MuscleGroup, unit: WeightUnit, benchmarks: [StrengthBenchmark], bodyWeight: Double?,
         profileFor: @escaping ([StrengthBenchmark], Double?) -> StrengthProfile,
         onSave: @escaping ([StrengthBenchmark], Double?) -> Void) {
        self.muscle = muscle
        self.unit = unit
        self.profileFor = profileFor
        self.onSave = onSave
        _benchmarks = State(initialValue: benchmarks)
        _bodyWeight = State(initialValue: bodyWeight)
    }

    var body: some View {
        let profile = profileFor(benchmarks, bodyWeight)
        let percent = StrengthMap.percent(for: muscle, profile: profile)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    StepHeader(eyebrow: "Genauere Daten", title: muscle.displayName,
                               message: "Ein Satz, den du sauber schaffst, reicht. Die App rechnet ihn auf alle Übungen für diesen Muskel um.")
                    Card {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(percent) %").font(.largeTitle.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                                .contentTransition(.numericText())
                            Text(StrengthTier(level: StrengthMap.level(for: muscle, profile: profile)).label).font(.headline).foregroundStyle(.secondary)
                        }
                        LimitBar(percent: Double(percent))
                        Text("100 % ist die biologische Grenze deiner Gewichtsklasse – praktisch unerreichbar. Gut trainiert liegt bei etwa 70 %.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .animation(Theme.Motion.standard, value: percent)
                    ForEach(StrengthMap.anchorExercises(for: muscle)) { exercise in
                        AnchorRow(exercise: exercise, unit: unit, benchmark: Binding(
                            get: { benchmarks.first { $0.exerciseId == exercise.id } },
                            set: { value in
                                benchmarks.removeAll { $0.exerciseId == exercise.id }
                                if let value { benchmarks.append(value) }
                            }
                        ))
                    }
                    Card {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Körpergewicht").font(.headline)
                                Text("Bestimmt deine Gewichtsklasse.").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { bodyWeight = max(35, (bodyWeight ?? 75) - 1) } label: {
                                Image(systemName: "minus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38)
                            }
                            .buttonStyle(.tile(corner: 12)).accessibilityLabel("Körpergewicht verringern")
                            Text(bodyWeight.map { "\(SetFormatter.weight($0, unit: unit)) \(unit.symbol)" } ?? "–")
                                .font(.headline.weight(.heavy)).monospacedDigit().frame(minWidth: 64)
                            Button { bodyWeight = min(200, (bodyWeight ?? 75) + 1) } label: {
                                Image(systemName: "plus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38)
                            }
                            .buttonStyle(.tile(corner: 12)).accessibilityLabel("Körpergewicht erhöhen")
                        }
                    }
                    Button("Übernehmen") {
                        onSave(benchmarks, bodyWeight)
                        dismiss()
                    }
                    .buttonStyle(.primary)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
    }
}

/// The editor wired to the signed-in profile (Verstehen, profile): saves benchmarks + body weight.
struct SessionMuscleEditor: View {
    let muscle: MuscleGroup
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let profile = session.profile
        MuscleStrengthEditor(
            muscle: muscle, unit: profile.units, benchmarks: profile.strengthBenchmarks ?? [], bodyWeight: session.latestBodyWeight,
            profileFor: { benchmarks, weight in
                StrengthProfileBuilder.build(library: workout.catalog.all, performances: workout.history, benchmarks: benchmarks,
                                             endurance: profile.endurance, bodyWeight: weight, sex: profile.sex,
                                             experience: profile.experience, age: profile.age())
            },
            onSave: { benchmarks, weight in
                session.updateProfile { $0.strengthBenchmarks = benchmarks }
                if let weight, abs(weight - (session.latestBodyWeight ?? 0)) > 0.05 { session.logBodyWeight(weight) }
            }
        )
    }
}

extension MuscleInsight {
    /// Signed-in variant: own history first (via `WorkoutService.suggestedStart`), plus the week.
    @MainActor
    static func make(_ muscle: MuscleGroup, workout: WorkoutService, session: SessionServices, stats: WeekStats?) -> MuscleInsight {
        let display = session.weightDisplay
        let week = stats.map { "\($0.sets(for: muscle)) Sätze diese Woche · \(RecoveryStatus(lastTrained: $0.lastTrained[muscle]).label)" }
        var insight = make(muscle, profile: workout.strengthProfile, unit: session.profile.units, library: workout.catalog.all,
                           usage: workout.usage, weekText: week)
        // Own best sets are shown as they are (+ their 1RM); everything else is derived from the profile.
        insight.lines = StrengthMap.mainExercises(for: muscle, library: workout.catalog.all, usage: workout.usage).compactMap { exercise in
            let metrics = ExerciseStrength(exercise: exercise, profile: workout.strengthProfile, best: workout.bestRecentSet(for: exercise.id))
            return metrics.line(exercise: exercise, display: display)
                ?? insight.lines.first { $0.title == exercise.title }
        }
        return insight
    }
}

/// The two numbers every weighted exercise shows: the 1RM (one number) and the weight you manage for
/// 8–12 reps for sure (a valid working set; at 12 the weight goes up). A known best set (own
/// training) is shown as it is – its 1RM and 8–12 weight are added.
struct ExerciseStrength {
    var rangeWeight: Double?
    var oneRepMax: Double?
    var best: LoggedSet?
    var source: StrengthSource
    /// The lightest real load is already above the estimate (empty bar, smallest dumbbell).
    var startsAtMinimum = false

    init(exercise: ExerciseDefinition, profile: StrengthProfile, best: LoggedSet?) {
        if let best, best.weight > 0, exercise.usesWeight, exercise.loadType != .bodyweight {
            let oneRepMax = WorkoutMath.estimatedOneRepMax(weight: best.weight, reps: min(15, best.reps + (best.rir ?? 0)))
            self.init(rangeWeight: StrengthProfile.rangeWeight(oneRepMax: oneRepMax, exercise: exercise), oneRepMax: oneRepMax,
                      best: best, source: .history)
        } else if exercise.unitType == .weightReps, let oneRepMax = profile.estimatedOneRepMax(for: exercise), oneRepMax > 0 {
            self.init(rangeWeight: profile.rangeWeight(for: exercise), oneRepMax: oneRepMax, best: nil,
                      source: profile.strength(for: exercise)?.source ?? .estimated)
            startsAtMinimum = profile.startsAtMinimum(exercise)
        } else {
            self.init(rangeWeight: nil, oneRepMax: nil, best: nil, source: profile.strength(for: exercise)?.source ?? .estimated)
        }
    }

    init(rangeWeight: Double?, oneRepMax: Double?, best: LoggedSet?, source: StrengthSource) {
        self.rangeWeight = rangeWeight
        self.oneRepMax = oneRepMax
        self.best = best
        self.source = source
    }

    /// "8–12 Wdh. ≈ 60 kg" (or "Start mit 20 kg"), "1RM ≈ 86 kg".
    func rangeText(exercise: ExerciseDefinition, display: WeightDisplay) -> String? {
        guard let rangeWeight else { return nil }
        let load = display.load(rangeWeight, exercise: exercise)
        return startsAtMinimum ? "Start mit \(load)" : "8–12 Wdh. ≈ \(load)"
    }

    func oneRepMaxText(exercise: ExerciseDefinition, display: WeightDisplay) -> String? {
        guard let oneRepMax, oneRepMax > 0 else { return nil }
        return "1RM ≈ \(display.load(WorkoutMath.roundNearest(oneRepMax, step: exercise.weightStep), exercise: exercise))"
    }

    /// nil for exercises without a weight (body weight, duration) – they show reps instead.
    func line(exercise: ExerciseDefinition, display: WeightDisplay) -> MuscleInsight.Line? {
        guard let max = oneRepMaxText(exercise: exercise, display: display), let range = rangeText(exercise: exercise, display: display) else { return nil }
        if let best {
            return MuscleInsight.Line(title: exercise.title, value: "\(display.load(best.weight, exercise: exercise)) × \(best.reps)",
                                      oneRepMax: "\(max) · \(range)", source: source.displayName)
        }
        return MuscleInsight.Line(title: exercise.title, value: range, oneRepMax: max, source: source.displayName)
    }
}

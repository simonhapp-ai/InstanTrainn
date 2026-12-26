import Charts
import SwiftUI
import InstanTrainKit

/// "Fortschritt": exercise curves, history entry, body weight, workout history.
struct ProgressTabView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case exercises = "Übungen"
        case body = "Körper"
        case history = "Verlauf"
        var id: String { rawValue }
    }

    enum Metric: String, CaseIterable, Identifiable {
        case weight = "Top-Gewicht"
        case oneRepMax = "Gesch. 1RM"
        case volume = "Volumen"
        var id: String { rawValue }
    }

    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var segment: Segment = .exercises
    @State private var metric: Metric = .weight
    @State private var selected: Set<UUID> = []
    @State private var isAddingHistory = false
    @State private var isLoggingWeight = false

    var body: some View {
        let _ = session.store.revision
        let trained = WorkoutInsights.trainedExercises(history: workout.history, catalog: workout.catalog)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SegmentTiles(options: Segment.allCases, title: \.rawValue, selection: $segment)

                    switch segment {
                    case .exercises: exercisesSection(trained: trained)
                    case .body: bodyWeightSection
                    case .history:
                        SportHistoryCard()
                        WorkoutHistoryList()
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Fortschritt")
            .navigationDestination(for: WorkoutSession.self) { WorkoutDetailView(workoutSession: $0) }
            .navigationDestination(for: ExerciseDefinition.self) { ExerciseHistoryView(exercise: $0) }
            .sheet(isPresented: $isAddingHistory) { TrainingEntryView().environment(session).environment(workout) }
            .sheet(isPresented: $isLoggingWeight) { LogBodyWeightView().presentationDetents([.height(280)]) }
            .onAppear {
                if selected.isEmpty { selected = Set(trained.prefix(3).map(\.id)) }
            }
        }
    }

    // MARK: Exercises

    @ViewBuilder
    private func exercisesSection(trained: [ExerciseDefinition]) -> some View {
        Card {
            if trained.isEmpty {
                EmptyHint(symbol: "chart.line.uptrend.xyaxis", title: "Noch keine Kurven",
                          message: "Nach deinem ersten Training – oder wenn du alte Werte einträgst – siehst du hier deinen Verlauf.")
            } else {
                SegmentTiles(options: Metric.allCases, title: \.rawValue, selection: $metric)
                let series = trained.filter { selected.contains($0.id) }.flatMap { exercise in
                    points(for: exercise).map { (exercise.title, $0) }
                }
                if series.count < 2 {
                    Text("Wähle unten Übungen aus, die du mindestens zweimal trainiert hast.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Chart(series, id: \.1.id) { name, point in
                        LineMark(x: .value("Datum", point.date, unit: .day), y: .value(metric.rawValue, point.value))
                            .foregroundStyle(by: .value("Übung", name))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Datum", point.date, unit: .day), y: .value(metric.rawValue, point.value))
                            .foregroundStyle(by: .value("Übung", name))
                            .symbolSize(24)
                    }
                    .chartYAxisLabel(metric == .volume ? "kg × Wdh." : session.profile.units.symbol)
                    .chartLegend(position: .bottom, alignment: .leading)
                    .frame(height: 240)
                    .accessibilityLabel("Verlauf \(metric.rawValue)")
                }
                if metric == .oneRepMax {
                    Text("Geschätzt mit der Epley-Formel – kein getestetes Maximum.").font(.caption).foregroundStyle(.secondary)
                }
                FlowLayout {
                    ForEach(trained.prefix(12)) { exercise in
                        ChoiceChip(title: exercise.title, isSelected: selected.contains(exercise.id)) {
                            if selected.contains(exercise.id) { selected.remove(exercise.id) } else { selected.insert(exercise.id) }
                        }
                    }
                }
            }
        }

        Button { isAddingHistory = true } label: {
            Label("Training eintragen oder diktieren", systemImage: "mic.fill").font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.secondary)
        .accessibilityHint("Trage Trainings nach – getippt oder diktiert")

        if !trained.isEmpty {
            Text("Übungen").font(.title3.weight(.semibold))
            VStack(spacing: 0) {
                ForEach(trained) { exercise in
                    NavigationLink(value: exercise) {
                        HStack {
                            Text(exercise.title)
                            Spacer()
                            if let top = workout.lastPerformance(for: exercise.id)?.topSet {
                                Text(session.weightDisplay.set(top, exercise: exercise)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .padding(.horizontal, 14)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
    }

    private func points(for exercise: ExerciseDefinition) -> [WeightPoint] {
        let unit = session.profile.units
        return HistoryEngine.history(for: exercise.id, in: workout.history)
            .filter { $0.workoutId != workout.session?.id }
            .reversed()
            .compactMap { performance in
                switch metric {
                case .weight:
                    return performance.topSet.map { WeightPoint(date: performance.date, value: unit.fromKilograms($0.weight)) }
                case .oneRepMax:
                    let best = performance.sets.map(\.estimatedOneRepMax).max() ?? 0
                    return best > 0 ? WeightPoint(date: performance.date, value: unit.fromKilograms(best)) : nil
                case .volume:
                    return WeightPoint(date: performance.date, value: WorkoutMath.calculateVolume(performance.sets, loadType: exercise.loadType))
                }
            }
    }

    // MARK: Body weight

    private var bodyWeightSection: some View {
        let display = session.weightDisplay
        let entries = session.profiles.bodyWeights()
        let points = entries.map { WeightPoint(date: $0.measuredAt, value: $0.weightKg) }
        let daily = RollingAverage.dailyValues(points)
        let averages = RollingAverage.calculateRollingAverage(points)
        let summary = RollingAverage.summary(points)
        return VStack(alignment: .leading, spacing: 16) {
            Card {
                HStack {
                    SectionLabel("Körpergewicht")
                    Spacer()
                    Button { isLoggingWeight = true } label: { Label("Eintragen", systemImage: "plus") }.font(.subheadline.weight(.semibold))
                }
                if let summary {
                    HStack {
                        StatTile(value: display.bodyWeight(summary.current), label: "Aktuell")
                        StatTile(value: summary.sevenDayAverage.map(display.bodyWeight) ?? "–", label: "Ø 7 Tage")
                        StatTile(value: summary.weeklyTrend.map { ($0 >= 0 ? "+" : "−") + display.bodyWeight(abs($0)) } ?? "–",
                                 label: "Trend/Woche")
                    }
                }
                if daily.count >= 2 {
                    Chart {
                        ForEach(daily) { point in
                            PointMark(x: .value("Tag", point.date, unit: .day), y: .value("Gewicht", display.unit.fromKilograms(point.value)))
                                .foregroundStyle(.secondary).symbolSize(28)
                        }
                        ForEach(averages) { point in
                            LineMark(x: .value("Tag", point.date, unit: .day), y: .value("Ø 7 Tage", display.unit.fromKilograms(point.value)))
                                .foregroundStyle(Theme.accent).interpolationMethod(.monotone)
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 200)
                    .accessibilityLabel("Körpergewicht mit 7-Tage-Durchschnitt")
                    HStack(spacing: 12) {
                        Label("Tageswert", systemImage: "circle.fill").foregroundStyle(.secondary)
                        Label("Ø 7 Tage", systemImage: "line.diagonal").foregroundStyle(Theme.accent)
                    }
                    .font(.caption)
                } else {
                    Text("Trag dein Gewicht an ein paar Tagen ein, um den Trend und den 7-Tage-Durchschnitt zu sehen.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Seven-day view from the Home toolbar.
struct WeekProgressView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)
        let recent = session.workoutRepository.completedWorkouts().filter { $0.startedAt > .now.addingTimeInterval(-7 * 86_400) }
        let plan = session.plans.currentPlan()?.forWeek(of: .now)
        let trend = stats.trend(history: workout.history, plannedPerWeek: plan?.days.count)
        let streak = stats.trainingStreak(weeklyGoal: max(1, plan?.days.count ?? 3))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: trend.trend.symbol)
                                .font(.title2.weight(.heavy))
                                .foregroundStyle(trend.trend == .up ? Theme.positive : (trend.trend == .down ? Theme.negative : .secondary))
                                .frame(width: 44, height: 44)
                                .background(Color(.tertiarySystemFill), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(trend.reason).font(.headline)
                                Text("Letzte 7 Tage im Vergleich zu den 7 Tagen davor").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        if streak.count > 0 {
                            Label("\(streak.count) \(streak.count == 1 ? "Woche" : "Wochen") in Folge dein Wochenziel geschafft",
                                  systemImage: "flame.fill")
                                .font(.subheadline).foregroundStyle(Theme.accent)
                        }
                    }
                    Card {
                        HStack {
                            StatTile(value: "\(recent.count)", label: "Trainings")
                            StatTile(value: "\(stats.days.reduce(0) { $0 + $1.sets })", label: "Sätze")
                            StatTile(value: "\(Int(stats.volumeLast7).formatted())", label: "Volumen kg")
                        }
                        Chart(stats.days) { day in
                            BarMark(x: .value("Tag", day.date, unit: .day), y: .value("Volumen", day.volume))
                                .foregroundStyle(Theme.accent).cornerRadius(6)
                        }
                        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                        .frame(height: 160)
                        if let trend = stats.volumeTrend {
                            Text("\(trend >= 0 ? "+" : "")\(Int((trend * 100).rounded())) % Volumen gegenüber der Vorwoche")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Card {
                        SectionLabel("Sätze pro Muskelgruppe")
                        if stats.setsByMuscle.isEmpty {
                            Text("Diese Woche noch kein Training.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        let target = MuscleVolume.weeklyTarget(for: session.profile.experience ?? .underOneYear)
                        ForEach(stats.setsByMuscle.sorted { $0.value > $1.value }, id: \.key) { muscle, sets in
                            MuscleVolumeRow(muscle: muscle, sets: sets, target: target)
                        }
                        Text("Dein Zielbereich: \(Int(target.lowerBound))–\(Int(target.upperBound)) harte Sätze pro Muskel und Woche. Mithelfende Muskeln zählen halb.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let improvement = WorkoutInsights.latestImprovement(repository: session.workoutRepository, catalog: workout.catalog,
                                                                           history: workout.history, unit: session.profile.units) {
                        Card {
                            SectionLabel("Fortschritt")
                            HStack {
                                Text(improvement.exerciseName).font(.headline)
                                Spacer()
                                Text(improvement.delta?.text(unit: session.profile.units) ?? "").font(.headline).foregroundStyle(Theme.positive)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Letzte 7 Tage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }
}

/// Add past training (e.g. from notes) so the app knows your history from day one.
/// Sets of one muscle against the personal weekly target band.
struct MuscleVolumeRow: View {
    let muscle: MuscleGroup
    let sets: Double
    let target: ClosedRange<Double>

    var body: some View {
        let scale = max(target.upperBound + 4, sets)
        let inRange = target.contains(sets)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(muscle.displayName).font(.subheadline)
                Spacer()
                Text("\(Int(sets.rounded()))").font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(inRange ? Theme.positive : .secondary)
            }
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.positive.opacity(0.22))
                        .frame(width: width * (target.upperBound - target.lowerBound) / scale)
                        .offset(x: width * target.lowerBound / scale)
                    Capsule().fill(inRange ? Theme.positive : Theme.accent)
                        .frame(width: max(6, width * min(sets, scale) / scale))
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(muscle.displayName): \(Int(sets.rounded())) Sätze, Ziel \(Int(target.lowerBound)) bis \(Int(target.upperBound))")
    }
}

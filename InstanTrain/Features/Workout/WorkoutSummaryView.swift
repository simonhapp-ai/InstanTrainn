import SwiftUI
import InstanTrainKit

/// Rewarding but calm: the progress itself is the hero – PRs, the week, the streak and the
/// volume made tangible. One tap back to Home.
struct WorkoutSummaryView: View {
    let summary: WorkoutSummary
    var celebration: WorkoutCelebration?
    let onDone: () -> Void
    @Environment(SessionServices.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let display = session.weightDisplay
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero(display: display)
                    if let celebration { rewards(celebration, display: display) }
                    progressCard(display: display)
                    SyncStatusLabel(status: session.sync.status).frame(maxWidth: .infinity)
                }
                .padding()
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                Button("Zurück zu Home", action: onDone)
                    .buttonStyle(.primary)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
            .onAppear { appeared = true }
            .sensoryFeedback(.success, trigger: appeared)
        }
    }

    // MARK: Hero

    private func hero(display: WeightDisplay) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(celebration?.milestone.map(Milestones.workoutText) ?? "Training geschafft")
                        .font(.largeTitle.weight(.heavy))
                    Text(summary.focus.displayName).font(.title3).foregroundStyle(.secondary)
                }
                Spacer()
                CoachMark(mood: .proud, size: 64)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                    .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.55), value: appeared)
            }
            HStack(spacing: 0) {
                StatTile(value: DateText.duration(summary.duration), label: "Dauer")
                StatTile(value: "\(summary.setCount)", label: "Sätze")
                StatTile(value: "\(Int(display.unit.fromKilograms(summary.volume)).formatted()) \(display.unit.symbol)", label: "Volumen")
            }
            if let comparison = celebration?.volumeComparison {
                Label(comparison + " bewegt", systemImage: "scalemass.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(16)
        .cardSurface(highlighted: true)
    }

    // MARK: Rewards

    @ViewBuilder
    private func rewards(_ celebration: WorkoutCelebration, display: WeightDisplay) -> some View {
        if !celebration.records.isEmpty {
            Card {
                HStack {
                    SectionLabel("Neue Bestleistungen")
                    Spacer()
                    Image(systemName: "trophy.fill").foregroundStyle(Theme.gold)
                }
                ForEach(Array(celebration.records.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.exerciseName).font(.headline)
                        Spacer()
                        Text(recordText(item.record, display: display))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.accent)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        HStack(spacing: 12) {
            Card {
                SectionLabel("Diese Woche")
                HStack(spacing: 12) {
                    ProgressRing(value: Double(celebration.sessionsThisWeek), total: Double(max(1, celebration.weeklyGoal)),
                                 color: Theme.accent, lineWidth: 8) {
                        Text("\(celebration.sessionsThisWeek)/\(celebration.weeklyGoal)").font(.caption.weight(.bold)).monospacedDigit()
                    }
                    .frame(width: 56, height: 56)
                    Text(celebration.sessionsThisWeek >= celebration.weeklyGoal ? "Wochenziel erreicht" : "Einheiten geschafft")
                        .font(.subheadline)
                }
            }
            Card {
                SectionLabel("Serie")
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill").font(.title).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading) {
                        Text("\(celebration.weeklyStreak.count)").font(.title2.bold()).monospacedDigit()
                        Text(celebration.weeklyStreak.count == 1 ? "Woche in Folge" : "Wochen in Folge")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func recordText(_ record: PersonalRecord, display: WeightDisplay) -> String {
        switch record.kind {
        case .weight: "\(display.withUnit(record.value)) (+\(display.withUnit(record.value - record.previous)))"
        case .estimatedOneRepMax: "1RM ≈ \(display.withUnit(WorkoutMath.roundNearest(record.value, step: 0.5)))"
        }
    }

    // MARK: Per exercise

    private func progressCard(display: WeightDisplay) -> some View {
        Card {
            SectionLabel("Fortschritt")
            ForEach(summary.lines) { line in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(line.exerciseName).font(.headline)
                        Spacer()
                        if let delta = line.delta {
                            Text(delta.text(unit: display.unit))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(delta.isImprovement ? Theme.positive : .secondary)
                        } else {
                            Text("Zum ersten Mal").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text("Bester Satz \(line.topSet)").font(.subheadline).monospacedDigit()
                        Spacer()
                        if let next = line.nextTime {
                            Text("Nächstes Mal: \(next)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                if line.id != summary.lines.last?.id { Divider() }
            }
        }
    }
}

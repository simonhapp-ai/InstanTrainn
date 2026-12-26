import SwiftUI
import InstanTrainKit

/// "Warum sieht dein Plan so aus?" – behind the "?" next to "Deine Woche".
struct PlanExplanationView: View {
    let explanation: PlanExplanation

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Jede Regel hier folgt der aktuellen Studienlage. Gewichte kommen aus deinem Kraftprofil und sind immer änderbar.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    ForEach(explanation.sections) { section in
                        Card {
                            HStack(spacing: 12) {
                                IconTile(symbol: section.symbol, tint: Theme.training, size: 36)
                                Text(section.title).font(.headline)
                            }
                            ForEach(section.points, id: \.self) { point in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Circle().fill(Theme.training).frame(width: 6, height: 6).accessibilityHidden(true)
                                    Text(LocalizedStringKey(point)).font(.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if section.title == "Wochenvolumen" { volumeChart }
                        }
                    }
                    Card {
                        SectionLabel("Quellen")
                        ForEach(explanation.sources, id: \.self) { source in
                            Text(source).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Warum dieser Plan?")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
        }
    }

    /// One bar per muscle against the target band (shaded).
    private var volumeChart: some View {
        let scale = max(explanation.target.upperBound + 4, explanation.muscles.map(\.sets).max() ?? 0)
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(explanation.muscles) { row in
                HStack(spacing: 10) {
                    Text(row.muscle.displayName).font(.caption.weight(.semibold)).frame(width: 82, alignment: .leading)
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.12))
                            Rectangle().fill(Theme.positive.opacity(0.18))
                                .frame(width: width * (explanation.target.upperBound - explanation.target.lowerBound) / scale)
                                .offset(x: width * explanation.target.lowerBound / scale)
                            Capsule().fill(color(row.status))
                                .frame(width: max(4, width * min(row.sets, scale) / scale))
                        }
                    }
                    .frame(height: 12)
                    Text(Self.format(row.sets)).font(.caption.weight(.bold)).monospacedDigit().frame(width: 32, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.muscle.displayName): \(Self.format(row.sets)) Sätze pro Woche")
            }
            Text("Grünes Feld = Richtwert \(Int(explanation.target.lowerBound))–\(Int(explanation.target.upperBound)) Sätze")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func color(_ status: PlanExplanation.MuscleRow.Status) -> Color {
        switch status {
        case .below: Theme.accent
        case .inRange: Theme.positive
        case .above: Theme.training
        }
    }

    static func format(_ sets: Double) -> String {
        sets.rounded() == sets ? "\(Int(sets))" : String(format: "%.1f", sets).replacingOccurrences(of: ".", with: ",")
    }
}

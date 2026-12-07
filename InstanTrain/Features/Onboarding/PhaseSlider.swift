import SwiftUI
import InstanTrainKit

/// Bulk · Maingain · Cut on one slider – the only setting that shapes weights, reps and sets.
/// Every position says in one line what it means for the plan.
struct PhaseSlider: View {
    @Binding var phase: GoalPhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var order: [GoalPhase] { GoalPhase.sliderOrder }
    private var index: Int { order.firstIndex(of: phase) ?? 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(order, id: \.self) { option in
                    Button {
                        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { phase = option }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: option.symbol).font(.headline.weight(.heavy))
                            Text(option.displayName).font(.subheadline.weight(.heavy))
                        }
                        .foregroundStyle(option == phase ? Theme.accent : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 58)
                    }
                    .buttonStyle(.tile(selected: option == phase, corner: 14))
                    .accessibilityAddTraits(option == phase ? .isSelected : [])
                    .accessibilityHint(option.detail)
                }
            }
            .sensoryFeedback(.selection, trigger: phase)
            Slider(value: Binding(get: { Double(index) }, set: { phase = order[Int($0.rounded())] }), in: 0...2, step: 1)
                .tint(Theme.accent)
                .accessibilityLabel("Phase")
                .accessibilityValue(phase.displayName)
            VStack(alignment: .leading, spacing: 4) {
                Text(phase.detail).font(.subheadline.weight(.bold))
                Text("Das heißt für dich: \(phase.planText)").font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .animation(reduceMotion ? nil : Theme.Motion.standard, value: phase)
        }
    }
}

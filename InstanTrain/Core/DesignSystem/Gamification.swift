import SwiftUI
import InstanTrainKit

// Tasteful, non-blocking gamification: rings, the coach, streak and trend badges.
// Nothing here is shown inside the set logger except the inline PR badge.

/// A Yazio-style progress ring that fills smoothly when the value changes.
struct ProgressRing<Label: View>: View {
    let value: Double
    let total: Double
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 10
    @ViewBuilder var label: () -> Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double { total > 0 ? min(1, max(0, value / total)) : 0 }

    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8), value: fraction)
            label()
        }
        .accessibilityElement(children: .combine)
    }
}

extension ProgressRing where Label == EmptyView {
    init(value: Double, total: Double, color: Color = Theme.accent, lineWidth: CGFloat = 10) {
        self.init(value: value, total: total, color: color, lineWidth: lineWidth) { EmptyView() }
    }
}

// MARK: - Coach

/// The InstanTrain coach: a small, friendly orange character in the brand colours.
/// Only on resting/overview screens (Home, Nutrition, summary) – never in the set logger.
struct CoachMark: View {
    enum Mood { case happy, proud, calm }
    var mood: Mood = .happy
    var size: CGFloat = 48
    /// Body colour – the brand orange, or the colour of today's feeling in "Dein Tag".
    var tint: Color = Theme.accent

    var body: some View {
        ZStack {
            // Body: flat brand orange on a darker edge – the same 3D language as the buttons.
            RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
                .fill(tint == Theme.accent ? Theme.accentEdge : tint.edge(0.3))
                .frame(width: size, height: size * 0.92)
                .offset(y: size * 0.06)
            RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
                .fill(tint)
                .frame(width: size, height: size * 0.92)
            // Headband – a hint of sport.
            Capsule().fill(.white.opacity(0.92))
                .frame(width: size * 0.86, height: size * 0.11)
                .offset(y: -size * 0.24)
            // Eyes
            HStack(spacing: size * 0.2) {
                eye
                eye
            }
            .offset(y: -size * 0.02)
            // Mouth
            Mouth(open: mood == .proud)
                .stroke(.white, style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round))
                .frame(width: size * 0.3, height: size * 0.12)
                .offset(y: size * 0.18)
            // Cheeks
            HStack(spacing: size * 0.46) {
                Circle().fill(.white.opacity(0.25)).frame(width: size * 0.12)
                Circle().fill(.white.opacity(0.25)).frame(width: size * 0.12)
            }
            .offset(y: size * 0.1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var eye: some View {
        if mood == .calm {
            Capsule().fill(.white).frame(width: size * 0.13, height: size * 0.05)
        } else {
            Capsule().fill(.white).frame(width: size * 0.1, height: size * 0.16)
        }
    }

    nonisolated private struct Mouth: Shape {
        var open: Bool
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                              control: CGPoint(x: rect.midX, y: rect.maxY * (open ? 2.2 : 1.6)))
            return path
        }
    }
}

/// Coach + a speech bubble with one short, context-based line. Tap-through is optional; never modal.
struct CoachCard: View {
    let message: CoachMessage
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            CoachMark(mood: message.mood == .celebrate ? .proud : (message.mood == .rest ? .calm : .happy), size: 50)
            HStack(spacing: 0) {
                BubbleTail()
                    .fill(Theme.cardBackground)
                    .overlay(BubbleTail().stroke(Theme.border, lineWidth: 2))
                    .frame(width: 10, height: 16)
                    .offset(x: 2)
                    .zIndex(1)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.title).font(.subheadline.weight(.heavy))
                        Text(message.text).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if action != nil {
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                }
                .padding(12)
                .cardSurface(corner: 16)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { action?() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(action != nil ? .isButton : [])
    }

    /// Small triangle pointing at the coach; the inner edge is covered by the bubble.
    nonisolated private struct BubbleTail: Shape {
        nonisolated func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            return path
        }
    }
}

// MARK: - Toolbar badges

/// 🔥 daily streak: lit once today counts (training fully logged or the check-in), outlined while open.
struct StreakBadge: View {
    let streak: Streak
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                // The flame "extruded" like the 3D icons: a darker copy just below. Grey while today is open.
                ZStack {
                    Image(systemName: "flame.fill").foregroundStyle(flameEdge).offset(y: 1.5)
                    Image(systemName: "flame.fill").foregroundStyle(flame)
                }
                .font(.system(size: 17, weight: .black))
                .symbolEffect(.bounce, value: reduceMotion ? false : streak.isCurrentDone)
                Text("\(streak.count)")
                    .font(.system(.headline, design: .rounded).weight(.black)).monospacedDigit()
                    .foregroundStyle(streak.isCurrentDone ? Theme.accent : Color.primary)
            }
            .fixedSize()
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel("Serie: \(streak.count) \(streak.count == 1 ? "Tag" : "Tage")")
        .accessibilityValue(streak.isCurrentDone ? "Heute gezählt" : "Heute noch offen")
        .accessibilityHint("Öffnet deinen Monat")
    }

    private var flame: Color { streak.isCurrentDone ? Theme.accent : Theme.border }
    private var flameEdge: Color { streak.isCurrentDone ? Theme.accentEdge : Theme.borderEdge }
}

/// The streak key top left as its own capsule – inside the shared glass pill of the iOS 26 toolbar the
/// 3D key gets clipped and tinted.
struct StreakToolbarItem: ToolbarContent {
    let streak: Streak
    let action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { StreakBadge(streak: streak, action: action) }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { StreakBadge(streak: streak, action: action) }
        }
    }
}

/// Small capsule key for the top bar (streak, strength trend): neutral face, outline, darker edge.
struct ToolbarKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 34)
            .contentShape(Capsule())
            .chunky(.neutral, shape: Capsule(), pressed: configuration.isPressed, lip: 3)
            // The toolbar proposes less width than the content needs – the key keeps its own size.
            .fixedSize()
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { _, new in new }
    }
}

extension ButtonStyle where Self == ToolbarKeyStyle {
    static var toolbarKey: ToolbarKeyStyle { ToolbarKeyStyle() }
}

/// "Kraftentwicklung": how much stronger the trained families got in the last 4 weeks.
struct StrengthTrendBadge: View {
    let change: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.subheadline.weight(.black)).foregroundStyle(tint)
                Text(text).font(.system(.subheadline, design: .rounded).weight(.heavy)).monospacedDigit()
                    .foregroundStyle(change == nil ? Color.primary : tint)
            }
            .fixedSize()
        }
        .buttonStyle(.toolbarKey)
        .accessibilityLabel("Kraftentwicklung")
        .accessibilityValue(change.map { "\($0 >= 0 ? "plus" : "minus") \(Int((abs($0) * 100).rounded())) Prozent in 4 Wochen" } ?? "noch keine Daten")
        .accessibilityHint("Öffnet deinen Fortschritt")
    }

    private var symbol: String {
        guard let change else { return "chart.line.uptrend.xyaxis" }
        return change > 0.005 ? "arrow.up.right" : (change < -0.005 ? "arrow.down.right" : "arrow.right")
    }

    private var text: String {
        guard let change else { return "Kraft" }
        let percent = Int((change * 100).rounded())
        return percent == 0 ? "±0 %" : "\(percent > 0 ? "+" : "")\(percent) %"
    }

    private var tint: Color {
        guard let change else { return Theme.training }
        return change > 0.005 ? Theme.positive.edge(0.12) : (change < -0.03 ? Theme.negative : Color.secondary)
    }
}


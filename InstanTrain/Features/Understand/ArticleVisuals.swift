import Charts
import SwiftUI
import InstanTrainKit

// Article visuals – 100 % local SwiftUI, offline, rendered instantly.
// Header illustrations per category + small interactive diagrams from `::: visual` blocks.

// MARK: - Header illustrations

/// Layered vector illustration in the InstanTrain style (orange, white, anthracite, warm tints).
struct ArticleHeaderArt: View {
    let category: ArticleCategory
    var height: CGFloat = 150

    var body: some View {
        ZStack {
            Theme.accentSoft
            Canvas { context, size in
                draw(&context, size)
            }
            HStack {
                Label(category.displayName, systemImage: category.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.75), in: Capsule())
                Spacer()
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(10)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.border, lineWidth: 2))
        .accessibilityHidden(true)
    }

    private var orange: Color { Theme.accent }
    private var ink: Color { Theme.ink }

    private func draw(_ c: inout GraphicsContext, _ s: CGSize) {
        let w = s.width, h = s.height
        // Soft background blobs.
        c.fill(Path(ellipseIn: CGRect(x: w * 0.62, y: -h * 0.25, width: h * 1.1, height: h * 1.1)), with: .color(.white.opacity(0.35)))
        c.fill(Path(ellipseIn: CGRect(x: -h * 0.3, y: h * 0.55, width: h * 0.9, height: h * 0.9)), with: .color(orange.opacity(0.12)))

        switch category {
        case .hypertrophie:
            // Muscle fibres growing: rounded capsules of increasing thickness + up arrow.
            for i in 0..<5 {
                let thickness = h * (0.08 + 0.025 * CGFloat(i))
                let rect = CGRect(x: w * 0.2 + CGFloat(i) * w * 0.11, y: h * 0.72 - thickness * 3.2, width: thickness, height: thickness * 3.2)
                c.fill(Path(roundedRect: rect, cornerRadius: thickness / 2), with: .color(i == 4 ? orange : orange.opacity(0.35 + 0.12 * Double(i))))
            }
            arrow(&c, from: CGPoint(x: w * 0.78, y: h * 0.74), to: CGPoint(x: w * 0.86, y: h * 0.22), color: ink)
        case .progression:
            // Stairs with a rising line.
            var stairs = Path()
            stairs.move(to: CGPoint(x: w * 0.12, y: h * 0.82))
            for i in 0..<5 {
                let x = w * 0.12 + CGFloat(i) * w * 0.15, y = h * (0.82 - 0.13 * CGFloat(i))
                stairs.addLine(to: CGPoint(x: x, y: y - h * 0.13))
                stairs.addLine(to: CGPoint(x: x + w * 0.15, y: y - h * 0.13))
            }
            stairs.addLine(to: CGPoint(x: w * 0.87, y: h * 0.82))
            stairs.closeSubpath()
            c.fill(stairs, with: .color(orange.opacity(0.85)))
            arrow(&c, from: CGPoint(x: w * 0.14, y: h * 0.55), to: CGPoint(x: w * 0.84, y: h * 0.1), color: ink)
        case .regeneration:
            // Moon, stars and calm waves.
            let moon = CGRect(x: w * 0.62, y: h * 0.12, width: h * 0.42, height: h * 0.42)
            c.fill(Path(ellipseIn: moon), with: .color(orange))
            c.fill(Path(ellipseIn: moon.offsetBy(dx: h * 0.12, dy: -h * 0.06)), with: .color(Theme.warmTint))
            for (x, y) in [(0.25, 0.2), (0.4, 0.32), (0.18, 0.42)] {
                c.fill(Path(ellipseIn: CGRect(x: w * x, y: h * y, width: 5, height: 5)), with: .color(ink.opacity(0.6)))
            }
            for i in 0..<3 {
                var wave = Path()
                let y = h * (0.66 + 0.1 * CGFloat(i))
                wave.move(to: CGPoint(x: 0, y: y))
                for x in stride(from: 0, through: w, by: 8) {
                    wave.addLine(to: CGPoint(x: x, y: y + sin(x / 26 + CGFloat(i)) * 5))
                }
                c.stroke(wave, with: .color(orange.opacity(0.7 - 0.2 * Double(i))), lineWidth: 3)
            }
        case .ernaehrung:
            // A plate with protein / carbs / fat segments.
            let plate = CGRect(x: w * 0.5 - h * 0.36, y: h * 0.1, width: h * 0.72, height: h * 0.72)
            c.fill(Path(ellipseIn: plate.insetBy(dx: -8, dy: -8)), with: .color(.white.opacity(0.9)))
            let center = CGPoint(x: plate.midX, y: plate.midY)
            let parts: [(Double, Color)] = [(0.35, orange), (0.45, Theme.gold), (0.2, ink.opacity(0.75))]
            var start = Angle.degrees(-90)
            for (share, color) in parts {
                let end = start + .degrees(360 * share)
                var slice = Path()
                slice.move(to: center)
                slice.addArc(center: center, radius: plate.width / 2, startAngle: start, endAngle: end, clockwise: false)
                slice.closeSubpath()
                c.fill(slice, with: .color(color))
                start = end
            }
            c.fill(Path(ellipseIn: plate.insetBy(dx: plate.width * 0.3, dy: plate.width * 0.3)), with: .color(.white.opacity(0.9)))
        case .technik:
            // A target with a clean bar path through the centre.
            let center = CGPoint(x: w * 0.68, y: h * 0.45)
            for (i, radius) in [h * 0.36, h * 0.25, h * 0.14].enumerated() {
                c.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(i == 2 ? orange : ink.opacity(0.4)), lineWidth: i == 2 ? 6 : 3)
            }
            var path = Path()
            path.move(to: CGPoint(x: center.x, y: h * 0.02))
            path.addLine(to: CGPoint(x: center.x, y: h * 0.92))
            c.stroke(path, with: .color(orange), style: StrokeStyle(lineWidth: 3, dash: [6, 5]))
            let bar = CGRect(x: w * 0.12, y: h * 0.42, width: w * 0.34, height: 8)
            c.fill(Path(roundedRect: bar, cornerRadius: 4), with: .color(ink))
            for x in [bar.minX, bar.maxX - 14] {
                c.fill(Path(roundedRect: CGRect(x: x, y: bar.midY - 18, width: 14, height: 36), cornerRadius: 4), with: .color(orange))
            }
        case .ausdauer:
            // Pulse line across a running track.
            for i in 0..<3 {
                let inset = CGFloat(i) * 14
                c.stroke(Path(roundedRect: CGRect(x: w * 0.08 + inset, y: h * 0.18 + inset, width: w * 0.84 - inset * 2,
                                                  height: h * 0.64 - inset * 2), cornerRadius: h * 0.3),
                         with: .color(orange.opacity(0.25 + 0.2 * Double(i))), lineWidth: 3)
            }
            var pulse = Path()
            let mid = h * 0.5
            pulse.move(to: CGPoint(x: w * 0.12, y: mid))
            for (x, y) in [(0.35, 0.0), (0.42, -0.28), (0.48, 0.22), (0.54, -0.12), (0.6, 0.0), (0.88, 0.0)] {
                pulse.addLine(to: CGPoint(x: w * x, y: mid + h * y))
            }
            c.stroke(pulse, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
    }

    private func arrow(_ c: inout GraphicsContext, from: CGPoint, to: CGPoint, color: Color) {
        var line = Path()
        line.move(to: from)
        line.addLine(to: to)
        c.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        let angle = atan2(to.y - from.y, to.x - from.x)
        var head = Path()
        head.move(to: to)
        head.addLine(to: CGPoint(x: to.x - 16 * cos(angle - 0.5), y: to.y - 16 * sin(angle - 0.5)))
        head.addLine(to: CGPoint(x: to.x - 16 * cos(angle + 0.5), y: to.y - 16 * sin(angle + 0.5)))
        head.closeSubpath()
        c.fill(head, with: .color(color))
    }
}

// MARK: - Inline diagrams

/// Renders a `::: visual <name>` block – understood in about three seconds, explorable with a tap.
struct ArticleVisualView: View {
    let visual: ArticleVisual

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    @ViewBuilder private var content: some View {
        switch visual {
        case .doubleProgression: DoubleProgressionChart()
        case .repRange: RepRangeScale()
        case .rir: RIRMeter()
        case .weeklyVolume: WeeklyVolumeScale()
        case .supercompensation: SupercompensationCurve()
        case .proteinTiming: ProteinTimingBars()
        case .energyBalance: EnergyBalanceBars()
        case .cardioZones: CardioZonesBar()
        case .failureCurve: FailureCurve()
        case .repsPercent: RepsPercentChart()
        case .goalDose: GoalDoseTiles()
        }
    }
}

private struct DiagramTitle: View {
    let title: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Reps climb 6 → 10, then the weight steps up and reps start again at 6.
private struct DoubleProgressionChart: View {
    struct Session: Identifiable {
        let id: Int
        let reps: Int
        let weight: Double
    }

    private let sessions: [Session] = {
        let reps = [6, 7, 8, 9, 10, 6, 7, 8, 9, 10, 6]
        var weight = 60.0
        return reps.enumerated().map { index, rep in
            if index > 0, reps[index - 1] == 10 { weight += 2.5 }
            return Session(id: index + 1, reps: rep, weight: weight)
        }
    }()
    @State private var selected: Int?

    var body: some View {
        let current = sessions.first { $0.id == selected } ?? sessions[4]
        DiagramTitle(title: "Doppelte Progression", caption: "Tippe auf ein Training: erst Wiederholungen, dann Gewicht.")
        Chart(sessions) { session in
            BarMark(x: .value("Training", session.id), y: .value("Wdh.", session.reps))
                .foregroundStyle(session.reps == 10 ? Theme.accent : Theme.accent.opacity(0.35))
                .cornerRadius(3)
            if session.reps == 6, session.id > 1 {
                PointMark(x: .value("Training", session.id), y: .value("Wdh.", 11.2))
                    .symbol { Image(systemName: "arrow.up.circle.fill").foregroundStyle(Theme.positive) }
            }
        }
        .chartYScale(domain: 0...12)
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(values: [6, 10]) { AxisGridLine(); AxisValueLabel() } }
        .chartXSelection(value: $selected)
        .frame(height: 130)
        Text("Training \(current.id): \(SetFormatter.weight(current.weight)) kg × \(current.reps)\(current.reps == 10 ? " – nächstes Mal +2,5 kg" : "")")
            .font(.footnote.weight(.semibold)).monospacedDigit()
    }
}

/// 1–30 reps: strength, muscle growth (sweet spot), endurance – drag to explore.
private struct RepRangeScale: View {
    @State private var reps = 8.0

    private var zone: (String, String) {
        switch Int(reps) {
        case ...5: ("Maximalkraft", "Schwer und kurz – vor allem Kraft, weniger Wachstum pro Satz.")
        case 6...10: ("Muskelaufbau · Grundübungen", "Der praktische Bereich für Kniebeuge, Bankdrücken & Co.")
        case 11...15: ("Muskelaufbau · Isolation", "Ideal für Curls, Seitheben, Beinstrecker.")
        default: ("Kraftausdauer", "Wächst auch – wenn du nah ans Versagen gehst, aber es dauert lange.")
        }
    }

    var body: some View {
        DiagramTitle(title: "Wiederholungsbereiche", caption: "Zieh den Regler – zwischen 6 und 15 ist der praktische Sweet Spot.")
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    Rectangle().fill(Theme.ink.opacity(0.35)).frame(width: width * 5 / 30)
                    Rectangle().fill(Theme.accent).frame(width: width * 10 / 30)
                    Rectangle().fill(Theme.accent.opacity(0.35))
                }
                .clipShape(Capsule())
                Circle().fill(.white).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Theme.border, lineWidth: 2))
                    .offset(x: max(0, min(width - 22, width * (reps - 1) / 29 - 11)))
            }
        }
        .frame(height: 22)
        Slider(value: $reps, in: 1...30, step: 1).tint(Theme.accent).accessibilityLabel("Wiederholungen")
        HStack(alignment: .firstTextBaseline) {
            Text("\(Int(reps)) Wdh.").font(.headline.monospacedDigit())
            Text(zone.0).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
        }
        Text(zone.1).font(.footnote).foregroundStyle(.secondary)
    }
}

/// Reps in reserve 0–5 with the recommended windows.
private struct RIRMeter: View {
    @State private var rir = 2

    var body: some View {
        DiagramTitle(title: "Reps in Reserve", caption: "Tippe auf einen Wert: Wie viele Wiederholungen wären noch gegangen?")
        HStack(spacing: 6) {
            ForEach(0...5, id: \.self) { value in
                Button { rir = value } label: {
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(color(value).opacity(value == rir ? 1 : 0.45))
                            .frame(height: 34 + CGFloat(5 - value) * 6)
                            .overlay(Text("\(value)").font(.headline).foregroundStyle(.white))
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("RIR \(value)")
            }
        }
        .frame(height: 70, alignment: .bottom)
        Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func color(_ value: Int) -> Color {
        switch value {
        case 0: Theme.negative
        case 1...3: Theme.accent
        default: Theme.ink.opacity(0.5)
        }
    }

    private var text: String {
        switch rir {
        case 0: "Muskelversagen – okay bei Isolationsübungen, bei schweren Grundübungen lieber vermeiden."
        case 1...2: "Der beste Bereich für Muskelaufbau: hart, aber sauber."
        case 3: "Gut für schwere Grundübungen und Technikphasen."
        default: "Zu leicht für Wachstum – die App erhöht das Gewicht."
        }
    }
}

/// Weekly sets per muscle 0–24 with the target windows.
private struct WeeklyVolumeScale: View {
    @State private var sets = 12.0

    var body: some View {
        DiagramTitle(title: "Sätze pro Muskel und Woche", caption: "Zieh den Regler: Wo liegt deine Woche?")
        Chart {
            ForEach(Array(stride(from: 0.0, through: 24, by: 0.5)), id: \.self) { x in
                LineMark(x: .value("Sätze", x), y: .value("Wachstum", Self.gain(x)))
                    .foregroundStyle(Theme.accent).interpolationMethod(.monotone)
            }
            RectangleMark(xStart: .value("von", 10), xEnd: .value("bis", 20), yStart: .value("", 0), yEnd: .value("", 1))
                .foregroundStyle(Theme.positive.opacity(0.12))
            PointMark(x: .value("Sätze", sets), y: .value("Wachstum", Self.gain(sets)))
                .foregroundStyle(Theme.ink).symbolSize(120)
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...1)
        .chartYAxis(.hidden)
        .chartXAxis { AxisMarks(values: [0, 6, 10, 16, 20, 24]) { AxisValueLabel() } }
        .frame(height: 130)
        .accessibilityLabel("Kurve: Wachstum steigt mit den Sätzen und flacht ab etwa 18 bis 20 Sätzen ab")
        Slider(value: $sets, in: 0...24, step: 1).tint(Theme.accent).accessibilityLabel("Sätze pro Woche")
        Text(text).font(.footnote).foregroundStyle(.secondary)
    }

    /// Diminishing returns (shape after Pelland et al.; illustrative, not a fitted value).
    static func gain(_ sets: Double) -> Double { 1 - exp(-sets / 8) }

    private var text: String {
        let share = Int((Self.gain(sets) / Self.gain(24) * 100).rounded())
        switch Int(sets) {
        case ..<6: return "\(Int(sets)) Sätze: eher Erhalt als Aufbau."
        case 6..<10: return "\(Int(sets)) Sätze: genug für Einsteiger (≈ \(share) % des Möglichen)."
        case 10...20: return "\(Int(sets)) Sätze: der empfohlene Bereich (≈ \(share) %)."
        default: return "\(Int(sets)) Sätze: kaum mehr Wachstum (≈ \(share) %) – aber deutlich mehr Erholung nötig."
        }
    }
}

/// Robinson et al. 2024: hypertrophy improves closer to failure, strength is flat.
private struct FailureCurve: View {
    var body: some View {
        DiagramTitle(title: "Nähe zum Muskelversagen", caption: "Je weniger im Tank, desto mehr Muskelwachstum – Kraft bleibt fast gleich.")
        Chart {
            ForEach(0...8, id: \.self) { rir in
                LineMark(x: .value("RIR", rir), y: .value("Effekt", 1 - Double(rir) * 0.085), series: .value("Ziel", "Muskelaufbau"))
                    .foregroundStyle(by: .value("Ziel", "Muskelaufbau"))
                LineMark(x: .value("RIR", rir), y: .value("Effekt", 0.82 - Double(rir) * 0.012), series: .value("Ziel", "Kraft"))
                    .foregroundStyle(by: .value("Ziel", "Kraft"))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
            }
        }
        .chartForegroundStyleScale(["Muskelaufbau": Theme.accent, "Kraft": Theme.training])
        .chartXScale(domain: .automatic(includesZero: true, reversed: true))
        .chartYAxis(.hidden)
        .chartXAxisLabel("Wiederholungen im Tank (RIR)")
        .frame(height: 150)
        .accessibilityLabel("Muskelaufbau steigt, je näher am Versagen. Kraft bleibt über alle RIR-Werte etwa gleich.")
        Text("Vereinfachte Darstellung der Meta-Regression – die Richtung ist belegt, die genaue Steigung noch nicht.")
            .font(.caption2).foregroundStyle(.secondary)
    }
}

/// Nuzzo et al. 2024: reps at %1RM – bench press vs. leg press.
private struct RepsPercentChart: View {
    @State private var percent = 80.0

    var body: some View {
        DiagramTitle(title: "Wiederholungen bei % vom Maximum", caption: "Dieselbe Last, andere Übung – andere Wiederholungen.")
        Chart {
            ForEach(Array(stride(from: 60, through: 100, by: 2)), id: \.self) { p in
                LineMark(x: .value("%", p), y: .value("Wdh.", Self.reps(percent: Double(p), scale: 1)), series: .value("Übung", "Bankdrücken"))
                    .foregroundStyle(by: .value("Übung", "Bankdrücken"))
                LineMark(x: .value("%", p), y: .value("Wdh.", Self.reps(percent: Double(p), scale: 1.6)), series: .value("Übung", "Beinpresse"))
                    .foregroundStyle(by: .value("Übung", "Beinpresse"))
            }
            RuleMark(x: .value("%", percent)).foregroundStyle(Theme.ink.opacity(0.5))
        }
        .chartForegroundStyleScale(["Bankdrücken": Theme.training, "Beinpresse": Theme.accent])
        .chartXScale(domain: 60...100)
        .chartXAxisLabel("% vom 1RM")
        .frame(height: 150)
        Slider(value: $percent, in: 60...100, step: 5).tint(Theme.accent).accessibilityLabel("Prozent vom Maximum")
        Text("Bei \(Int(percent)) %: Bankdrücken ≈ \(Int(Self.reps(percent: percent, scale: 1).rounded())) Wdh., Beinpresse ≈ \(Int(Self.reps(percent: percent, scale: 1.6).rounded())) Wdh.")
            .font(.footnote).foregroundStyle(.secondary)
    }

    /// Inverse Brzycki/Epley (the app's formula), scaled per exercise.
    static func reps(percent: Double, scale: Double) -> Double {
        let f = percent / 100
        guard f < 1 else { return 1 }
        let brzycki = 37 - 36 * f
        let reps = brzycki <= 10 ? brzycki : 30 * (1 / f - 1)
        return max(1, reps * scale)
    }
}

/// ACSM 2026 in three tiles: load, sets, reps per goal.
private struct GoalDoseTiles: View {
    private let goals: [(String, String, String, String, Color)] = [
        ("Kraft", "≥ 80 %", "2–3 Sätze / Übung", "4–8 Wdh.", Theme.training),
        ("Muskelaufbau", "30–85 %", "≈ 10+ Sätze / Muskel / Woche", "6–30 Wdh., nah am Versagen", Theme.accent),
        ("Power", "30–70 %", "explosiv hochdrücken", "wenige, schnelle Wdh.", Theme.positive),
    ]

    var body: some View {
        DiagramTitle(title: "Das Ziel bestimmt die Dosis", caption: "Basis für alle: jeder große Muskel 2× pro Woche.")
        VStack(spacing: 8) {
            ForEach(goals, id: \.0) { goal in
                HStack(spacing: 12) {
                    Text(goal.1).font(.headline.weight(.heavy)).monospacedDigit().foregroundStyle(goal.4)
                        .frame(width: 76, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(goal.0).font(.subheadline.weight(.bold))
                        Text("\(goal.2) · \(goal.3)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(goal.4.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Simplified supercompensation curve; choose when the next workout comes.
private struct SupercompensationCurve: View {
    enum Timing: String, CaseIterable, Identifiable {
        case early = "Zu früh", right = "Passend", late = "Zu spät"
        var id: String { rawValue }
        var position: CGFloat {
            switch self {
            case .early: 0.34
            case .right: 0.6
            case .late: 0.92
            }
        }
    }

    @State private var timing: Timing = .right

    var body: some View {
        DiagramTitle(title: "Superkompensation (vereinfacht)", caption: "Wann kommt das nächste Training?")
        Canvas { context, size in
            let w = size.width, h = size.height, base = h * 0.55
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: base))
            baseline.addLine(to: CGPoint(x: w, y: base))
            context.stroke(baseline, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            var curve = Path()
            curve.move(to: CGPoint(x: 0, y: base))
            for x in stride(from: 0, through: w, by: 2) {
                let t = x / w
                // Fatigue dip, then rebound above the baseline, then slow decay.
                let y = -0.35 * sin(.pi * min(1, t / 0.4)) * (t < 0.4 ? 1 : 0)
                    + 0.25 * sin(.pi * max(0, min(1, (t - 0.4) / 0.45))) * (t >= 0.4 ? 1 : 0)
                curve.addLine(to: CGPoint(x: x, y: base - y * h))
            }
            context.stroke(curve, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            let marker = CGPoint(x: w * timing.position, y: 0)
            var line = Path()
            line.move(to: CGPoint(x: marker.x, y: h * 0.05))
            line.addLine(to: CGPoint(x: marker.x, y: h * 0.95))
            context.stroke(line, with: .color(Theme.ink), lineWidth: 2)
            context.draw(Text("Training").font(.caption2.weight(.semibold)), at: CGPoint(x: 28, y: h * 0.92))
        }
        .frame(height: 120)
        .accessibilityLabel("Kurve: Leistung sinkt nach dem Training, steigt in der Erholung über das Ausgangsniveau")
        SegmentTiles(options: Timing.allCases, title: \.rawValue, selection: $timing)
        Text(text).font(.footnote).foregroundStyle(.secondary)
    }

    private var text: String {
        switch timing {
        case .early: "Noch erschöpft – die Leistung sinkt weiter ab."
        case .right: "Erholt und etwas stärker – ideal für den nächsten Reiz (meist 48–72 h)."
        case .late: "Der Effekt ist wieder verpufft – Fortschritt wird langsamer."
        }
    }
}

/// Protein per meal for a body weight – slide to your weight.
private struct ProteinTimingBars: View {
    @State private var bodyWeight = 75.0

    var body: some View {
        let perMeal = bodyWeight * 0.4
        let daily = bodyWeight * 1.6
        DiagramTitle(title: "Eiweiß über den Tag", caption: "Zieh auf dein Körpergewicht.")
        Chart {
            ForEach(["Frühstück", "Mittag", "Snack", "Abend"], id: \.self) { meal in
                BarMark(x: .value("Mahlzeit", meal), y: .value("Eiweiß", perMeal))
                    .foregroundStyle(Theme.positive).cornerRadius(6)
            }
            RuleMark(y: .value("pro Mahlzeit", perMeal))
                .foregroundStyle(Theme.ink.opacity(0.4))
                .lineStyle(StrokeStyle(dash: [4, 4]))
        }
        .chartYAxis { AxisMarks { AxisValueLabel() } }
        .frame(height: 120)
        Slider(value: $bodyWeight, in: 45...130, step: 1).tint(Theme.accent).accessibilityLabel("Körpergewicht")
        Text("\(Int(bodyWeight)) kg: etwa \(Int(perMeal.rounded())) g pro Mahlzeit · \(Int(daily.rounded()))–\(Int((bodyWeight * 2.2).rounded())) g am Tag")
            .font(.footnote.weight(.semibold)).monospacedDigit()
    }
}

/// Deficit, maintenance and a lean surplus.
private struct EnergyBalanceBars: View {
    struct Phase: Identifiable {
        let id: String
        let kcal: Double
        let color: Color
    }

    private let phases = [Phase(id: "Diät", kcal: -400, color: Theme.ink.opacity(0.6)),
                          Phase(id: "Erhalt", kcal: 0, color: .secondary),
                          Phase(id: "Aufbau", kcal: 250, color: Theme.accent)]

    var body: some View {
        DiagramTitle(title: "Kalorien pro Tag gegenüber dem Bedarf", caption: "Kleine Schritte – große Sprünge bringen vor allem Fett oder Muskelverlust.")
        Chart(phases) { phase in
            BarMark(x: .value("kcal", phase.kcal), y: .value("Phase", phase.id))
                .foregroundStyle(phase.color).cornerRadius(4)
                .annotation(position: phase.kcal < 0 ? .leading : .trailing) {
                    Text(phase.kcal == 0 ? "±0" : "\(phase.kcal > 0 ? "+" : "")\(Int(phase.kcal))").font(.caption.monospacedDigit())
                }
        }
        .chartXScale(domain: -600...500)
        .chartXAxis(.hidden)
        .frame(height: 110)
    }
}

/// 80 % easy, 20 % hard.
private struct CardioZonesBar: View {
    @State private var showsHard = false

    var body: some View {
        DiagramTitle(title: "Ausdauer: 80/20", caption: "Tippe auf einen Teil.")
        GeometryReader { proxy in
            HStack(spacing: 3) {
                Button { showsHard = false } label: {
                    Rectangle().fill(Theme.positive.opacity(showsHard ? 0.45 : 1))
                        .overlay(Text("80 % locker").font(.caption.weight(.bold)).foregroundStyle(.white))
                }
                .frame(width: proxy.size.width * 0.8)
                Button { showsHard = true } label: {
                    Rectangle().fill(Theme.accent.opacity(showsHard ? 1 : 0.45))
                        .overlay(Text("20 %").font(.caption.weight(.bold)).foregroundStyle(.white))
                }
            }
            .buttonStyle(.plain)
            .clipShape(Capsule())
        }
        .frame(height: 34)
        Text(showsHard
             ? "Intervalle oder zügige Läufe, 1–2× pro Woche – trainieren die Spitzenleistung."
             : "Zone 2: Du kannst dich noch unterhalten. Baut die Grundlage, stört den Muskelaufbau kaum.")
            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

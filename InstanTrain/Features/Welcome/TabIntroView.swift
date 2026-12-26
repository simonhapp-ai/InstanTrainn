import SwiftUI

/// What a tab is for – shown once, the first time the tab opens (like Apple Fitness).
struct TabIntro: Identifiable, Equatable {
    struct Row: Equatable {
        var symbol: String
        var title: String
        var text: String
    }

    var tab: AppTab
    var symbol: String
    var color: Color
    var title: String
    var subtitle: String
    var rows: [Row]
    var id: String { "\(tab)" }

    static func intro(for tab: AppTab) -> TabIntro? {
        switch tab {
        case .home: nil
        case .plan:
            TabIntro(tab: .plan, symbol: "calendar", color: Theme.training, title: "Dein Trainingsplan",
                     subtitle: "Gebaut aus deinen Zielen, Tagen und dem, was du zur Verfügung hast.",
                     rows: [
                        Row(symbol: "bolt.fill", title: "LOS startet heute",
                            text: "Ein Tipp – alle Übungen mit Startgewichten sind vorbereitet."),
                        Row(symbol: "calendar.badge.clock", title: "Woche anpassen",
                            text: "Urlaub, Reise, wenig Zeit: Die Woche baut sich um, deine Ziele bleiben."),
                        Row(symbol: "slider.horizontal.3", title: "Plan ändern",
                            text: "Tage, Zeit pro Training, Aufteilung (z. B. Arnold-Split) und Lieblingsübungen."),
                     ])
        case .understand:
            TabIntro(tab: .understand, symbol: "figure.arms.open", color: Theme.accent, title: "Deinen Körper verstehen",
                     subtitle: "Was du trainierst, wie stark du bist und warum.",
                     rows: [
                        Row(symbol: "hand.tap.fill", title: "Tippe auf einen Muskel",
                            text: "Kraft in Prozent deiner biologischen Grenze und Startgewichte der Hauptübungen."),
                        Row(symbol: "flame.fill", title: "Deine Woche als Karte",
                            text: "Je kräftiger die Farbe, desto mehr Sätze – so siehst du Lücken sofort."),
                        Row(symbol: "book.fill", title: "Beiträge & Fragen",
                            text: "Kurz erklärt, mit Grafiken – und eine schnelle Antwort auf deine eigene Frage."),
                     ])
        case .progress:
            TabIntro(tab: .progress, symbol: "chart.line.uptrend.xyaxis", color: Theme.positive, title: "Dein Fortschritt",
                     subtitle: "Schwarz auf Weiß, wie du stärker wirst.",
                     rows: [
                        Row(symbol: "chart.xyaxis.line", title: "Kurven pro Übung",
                            text: "Top-Gewicht, geschätztes Maximum und Volumen – mehrere Übungen im Vergleich."),
                        Row(symbol: "scalemass.fill", title: "Körpergewicht",
                            text: "Mit 7-Tage-Schnitt, damit Tagesschwankungen nicht verwirren."),
                        Row(symbol: "clock.arrow.circlepath", title: "Nachtragen & Verlauf",
                            text: "Vergangene Trainings eintragen und jedes Training nachlesen."),
                     ])
        }
    }

    static func seenKey(_ tab: AppTab) -> String { "intro.seen.\(tab)" }
}

struct TabIntroView: View {
    let intro: TabIntro
    let onContinue: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 26) {
                    Image(systemName: intro.symbol)
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 96, height: 96)
                        .background(intro.color, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                        .padding(.top, 36)
                    VStack(spacing: 8) {
                        Text(intro.title).font(.largeTitle.weight(.heavy)).multilineTextAlignment(.center)
                        Text(intro.subtitle).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(Array(intro.rows.enumerated()), id: \.offset) { index, row in
                            HStack(alignment: .top, spacing: 16) {
                                Image(systemName: row.symbol)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(intro.color)
                                    .frame(width: 40)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(row.title).font(.headline)
                                    Text(row.text).font(.subheadline).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .opacity(appeared || reduceMotion ? 1 : 0)
                            .offset(y: appeared || reduceMotion ? 0 : 12)
                            .animation(reduceMotion ? nil : Theme.Motion.standard.delay(0.12 + Double(index) * 0.08), value: appeared)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .padding(.horizontal, 24)
            }
            Button("Weiter", action: onContinue)
                .buttonStyle(.primary)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
        }
        .background(Theme.background.ignoresSafeArea())
        .interactiveDismissDisabled()
        .onAppear { withAnimation(reduceMotion ? nil : Theme.Motion.focus) { appeared = true } }
    }
}

import SwiftUI
import InstanTrainKit

/// The two questions on the very first "LOS": Live Activities, then notifications – each explained
/// before iOS asks. Both are off until the user says yes; "Nicht jetzt" starts the workout anyway.
enum StartPermissionStep: String, Identifiable {
    case liveActivity, notifications
    var id: String { rawValue }
}

struct StartPermissionSheet: View {
    let step: StartPermissionStep
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                IconTile(symbol: symbol, tint: tint, size: 56)
                Text(eyebrow).font(.caption.weight(.heavy)).foregroundStyle(.secondary).textCase(.uppercase)
            }
            Text(title).font(.title2.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(reasons, id: \.self) { reason in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "checkmark").font(.subheadline.weight(.heavy)).foregroundStyle(tint)
                            .accessibilityHidden(true)
                        Text(reason).font(.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text(footnote).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                Button { onAnswer(true) } label: { Text(confirm).frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
                Button { onAnswer(false) } label: { Text("Nicht jetzt").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
            }
        }
        .padding(24)
        .background(Theme.background)
        .presentationDetents([.fraction(0.72), .large])
        .interactiveDismissDisabled()
    }

    private var eyebrow: String { step == .liveActivity ? "Schritt 1 von 2" : "Schritt 2 von 2" }

    private var symbol: String { step == .liveActivity ? "lock.iphone" : "bell.badge.fill" }

    private var tint: Color { step == .liveActivity ? Theme.training : Theme.accent }

    private var title: String {
        step == .liveActivity ? "Training auf dem Sperrbildschirm?" : "Soll ich dich erinnern?"
    }

    private var reasons: [String] {
        switch step {
        case .liveActivity:
            [
                "Satz abhaken, Gewicht und Wiederholungen ändern – direkt auf dem Sperrbildschirm, ohne das iPhone zu entsperren.",
                "Die Pause läuft sichtbar mit und zeigt „Bereit“, wenn es weitergeht.",
                "Du siehst immer, was dein Satz vom letzten Mal war.",
            ]
        case .notifications:
            [
                "Deine Serie läuft weiter: Abends ein Hinweis, falls heute noch etwas fehlt.",
                "An Trainingstagen: „Heute steht Training an“ – mit deinem Workout.",
                "Morgens kurz „Wie geht es dir?“ und sonntags dein Wochenfortschritt.",
            ]
        }
    }

    private var footnote: String {
        switch step {
        case .liveActivity: "Nur während eines Trainings. Abschalten jederzeit in Profil → Einstellungen."
        case .notifications: "Höchstens zwei am Tag, nie nachts, keine Werbung. Erledigtes wird nicht erinnert. Jede Art einzeln abschaltbar."
        }
    }

    private var confirm: String {
        step == .liveActivity ? "Sperrbildschirm aktivieren" : "Benachrichtigungen aktivieren"
    }
}

import SwiftUI

/// The very first screen – once in the app's life:
/// a moment of black, a blurred floor fades up, the logo slams onto it like a hammer (shadow,
/// dust ring, a small shake, a heavy haptic), "Willkommen bei InstanTrain" rises above it, the
/// whole scene slides up, the claim appears and "Bereit zum Loslegen" pops in. That button asks
/// for the privacy consent in a system alert; the onboarding follows.
/// Later launches without consent show the end state right away. Reduce Motion: fades only.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0 black · 1 floor · 2 logo landed · 3 welcome · 4 slid up + claim · 5 button
    @State private var stage = 0
    @State private var logoLanded = false
    @State private var impacts = 0
    @State private var isAskingConsent = false
    @State private var isReading = false
    @State private var declined = false

    private let logoHeight: CGFloat = 116

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    scene
                        .offset(y: stage >= 4 ? -proxy.size.height * 0.12 : 0)
                        .scaleEffect(stage >= 4 ? 0.86 : 1)
                    claim
                        .padding(.top, 8)
                        .padding(.horizontal, 32)
                        .opacity(stage >= 4 ? 1 : 0)
                        .offset(y: stage >= 4 ? -proxy.size.height * 0.1 : 24)
                    Spacer(minLength: 0)
                }
                .keyframeAnimator(initialValue: 0.0, trigger: impacts) { content, shake in
                    content.offset(y: shake)
                } keyframes: { _ in
                    CubicKeyframe(7, duration: 0.05)
                    CubicKeyframe(-4, duration: 0.06)
                    CubicKeyframe(2, duration: 0.06)
                    CubicKeyframe(0, duration: 0.1)
                }

                VStack {
                    Spacer()
                    startButton
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

                // A moment of black before anything appears.
                Color.black.ignoresSafeArea()
                    .opacity(stage == 0 ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: impacts)
        .sensoryFeedback(.impact(weight: .light), trigger: stage) { _, new in new == 5 }
        .task { await play() }
        .alert("Datenschutz", isPresented: $isAskingConsent) {
            Button("Zustimmen") { model.acceptPrivacy() }
                .keyboardShortcut(.defaultAction)
            Button("Datenschutzerklärung lesen") { isReading = true }
            Button("Ablehnen", role: .cancel) { declined = true }
        } message: {
            Text("\(model.configuration.appName) speichert deine Trainings- und Körperdaten und dein tägliches Befinden zuerst nur auf deinem Gerät. Mit Konto werden sie geschützt synchronisiert. Keine Werbung, kein Tracking.\n\nStimmst du der Verarbeitung gemäß der Datenschutzerklärung zu?")
        }
        .sheet(isPresented: $isReading, onDismiss: { isAskingConsent = true }) {
            NavigationStack { PrivacyPolicyView().doneButton() }
        }
    }

    // MARK: Scene

    /// Title above, the logo on its floor with a shadow and a dust ring.
    private var scene: some View {
        VStack(spacing: 22) {
            VStack(spacing: 2) {
                Text("Willkommen bei").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                Text(model.configuration.appName).font(.system(size: 40, weight: .heavy, design: .rounded)).tracking(-0.5)
            }
            .opacity(stage >= 3 ? 1 : 0)
            .offset(y: stage >= 3 ? 0 : 14)
            .accessibilityElement(children: .combine)

            ZStack(alignment: .bottom) {
                // The floor: a soft, blurred surface that "blurs up" out of the dark.
                Ellipse()
                    .fill(Theme.floor)
                    .frame(width: 290, height: 56)
                    .blur(radius: stage >= 1 ? 10 : 34)
                    .opacity(stage >= 1 ? 1 : 0)
                    .scaleEffect(stage >= 1 ? 1 : 0.7)
                    .offset(y: 22)
                // Dust ring on impact.
                Ellipse()
                    .stroke(Theme.ink.opacity(0.4), lineWidth: 2)
                    .frame(width: 150, height: 30)
                    .keyframeAnimator(initialValue: DustRing(), trigger: impacts) { ring, value in
                        ring.scaleEffect(value.scale).opacity(value.opacity)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            LinearKeyframe(0.6, duration: 0.01)
                            CubicKeyframe(1.9, duration: 0.45)
                        }
                        KeyframeTrack(\.opacity) {
                            LinearKeyframe(0.9, duration: 0.01)
                            CubicKeyframe(0, duration: 0.45)
                        }
                    }
                    .offset(y: 15)
                // Shadow: grows and darkens while the logo falls onto the floor.
                Ellipse()
                    .fill(Color.black.opacity(logoLanded ? 0.4 : 0.04))
                    .frame(width: 150, height: 26)
                    .scaleEffect(logoLanded ? 1 : 0.35)
                    .blur(radius: logoLanded ? 6 : 12)
                    .offset(y: 15)
                LogoMark()
                    .frame(height: logoHeight)
                    .keyframeAnimator(initialValue: Squash(), trigger: impacts) { logo, value in
                        logo.scaleEffect(x: value.x, y: value.y, anchor: .bottom)
                    } keyframes: { _ in
                        KeyframeTrack(\.x) {
                            CubicKeyframe(1.14, duration: 0.06)
                            SpringKeyframe(1, duration: 0.45, spring: .bouncy)
                        }
                        KeyframeTrack(\.y) {
                            CubicKeyframe(0.8, duration: 0.06)
                            SpringKeyframe(1, duration: 0.45, spring: .bouncy)
                        }
                    }
                    .offset(y: logoLanded ? 0 : -700)
                    .opacity(stage >= 1 ? 1 : 0)
            }
            .frame(height: logoHeight + 30)
            .accessibilityHidden(true)
        }
    }

    private var claim: some View {
        Text("Tracken war noch nie so flexibel und schnell.")
            .font(.title2.weight(.bold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var startButton: some View {
        VStack(spacing: 10) {
            if declined {
                Text("Ohne Zustimmung kann \(model.configuration.appName) nicht genutzt werden.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            Button("Bereit zum Loslegen") { isAskingConsent = true }
                .buttonStyle(.primary)
        }
        .scaleEffect(stage >= 5 ? 1 : 0.6)
        .opacity(stage >= 5 ? 1 : 0)
        .allowsHitTesting(stage >= 5)
    }

    // MARK: Timeline

    private func play() async {
        guard stage == 0 else { return }
        if model.hasSeenIntroAnimation || reduceMotion {
            // Calm version: everything fades in, one soft landing.
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 0))
            withAnimation(.easeOut(duration: reduceMotion ? 0.5 : 0.25)) {
                stage = 5
                logoLanded = true
            }
            model.markIntroAnimationSeen()
            return
        }
        try? await Task.sleep(for: .milliseconds(180))                   // black
        withAnimation(.easeOut(duration: 0.7)) { stage = 1 }               // floor blurs up
        try? await Task.sleep(for: .milliseconds(650))
        withAnimation(.timingCurve(0.6, 0, 1, 0.5, duration: 0.36)) {      // falls like a hammer
            logoLanded = true
        }
        try? await Task.sleep(for: .milliseconds(360))
        impacts += 1                                                       // slam: squash, dust, shake, haptic
        stage = 2
        try? await Task.sleep(for: .milliseconds(550))
        withAnimation(Theme.Motion.standard) { stage = 3 }                 // "Willkommen bei InstanTrain"
        try? await Task.sleep(for: .milliseconds(1_100))
        withAnimation(.spring(response: 0.7, dampingFraction: 0.86)) { stage = 4 }  // slides up, claim
        try? await Task.sleep(for: .milliseconds(750))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { stage = 5 }  // button pops in
        model.markIntroAnimationSeen()
    }

    struct Squash {
        var x = 1.0
        var y = 1.0
    }

    struct DustRing {
        var scale = 0.6
        var opacity = 0.0
    }
}

/// The privacy policy shown in the welcome screen and in the profile.
/// Provider details live in `Impressum` (the same as the other apps of the provider).
enum PrivacyPolicy {
    /// Bump to ask everybody again after a material change.
    static let version = "1.4"
    static let date = "9. Dezember 2026"
    static let controller = "\(Impressum.owner), \(Impressum.business) · \(Impressum.street), \(Impressum.city) · Kontakt: \(Impressum.email)"

    static let sections: [(title: String, text: String)] = [
        ("Verantwortlich", controller),
        ("Rechtsgrundlagen",
         "Konto, Synchronisierung und die Funktionen der App: Vertrag bzw. Nutzung der App (Art. 6 Abs. 1 lit. b DSGVO). Gesundheitsbezogene Angaben und KI-Fotoanalyse: deine ausdrückliche Einwilligung (Art. 6 Abs. 1 lit. a, Art. 9 Abs. 2 lit. a DSGVO), jederzeit widerrufbar. Technisch nötige Server-Protokolle: berechtigtes Interesse an einem sicheren Betrieb (Art. 6 Abs. 1 lit. f DSGVO)."),
        ("Lokal zuerst",
         "Alles, was du einträgst, wird zuerst auf deinem Gerät gespeichert. Ohne Konto verlassen deine Trainings- und Körperdaten und dein Befinden dein Gerät nicht."),
        ("Konto und Synchronisierung",
         "Mit einem Konto (E-Mail, „Mit Apple anmelden“ oder Google) speichern wir Trainings, Pläne, Körpergewicht, deinen täglichen Check-in und Profilangaben zusätzlich in einer Datenbank bei unserem Hosting-Anbieter Supabase. Zugriffsregeln (Row Level Security) sorgen dafür, dass nur du deine Daten lesen kannst. Von Apple oder Google erhalten wir nur, was du freigibst – in der Regel E-Mail und Name. Dasselbe Instan-Konto funktioniert auch in unserer App InstanTrack; dort gelten für Freunde und Chat deren eigene Datenschutzhinweise. Deine Trainingsdaten siehst nur du."),
        ("Gesundheitsbezogene Daten",
         "Training, Körpergewicht, Verletzungen und dein täglicher Check-in (wie es dir geht, z. B. „krank“, und wie das Essen lief) können Gesundheitsdaten sein. Wir verarbeiten sie nur, weil du hier zustimmst, und nur, um dir die Funktionen der App zu bieten. Du kannst die Zustimmung jederzeit widerrufen, indem du dein Konto löschst."),
        ("Apple Health",
         "Gelesen werden nur Schritte und Schlaf – nur auf deinem Gerät. Diese Werte werden nie hochgeladen und nie für Werbung oder Analysen genutzt."),
        ("Mikrofon und Sprache",
         "Beim Sprach-Onboarding und beim Diktieren von Trainings wandelt die Spracherkennung von Apple deine Sprache in Text um – auf dem Gerät, wenn es das unterstützt, sonst über Apples Dienst. Wir speichern keine Aufnahmen. Verwendet wird nur der erkannte Text (höchstens 500 Zeichen)."),
        ("KI-Funktionen",
         "Wenn du mit Konto KI-Funktionen nutzt (Fragen, Sprach-Onboarding, eine Übung per Sprache ändern), schicken wir deinen Text über unseren Server an Google Gemini. Die KI entscheidet nie über deine Trainingsdaten; alles wird geprüft, als Vorschlag gezeigt und bleibt änderbar."),
        ("Kamera und Fotos",
         "Die Kamera nutzt die App nur, wenn du möchtest – für dein Profilfoto und für Fotos von Trainingsmaschinen. Beide bleiben auf deinem Gerät. Den Namen einer Maschine liest die App auf dem Gerät vom Foto ab. Nur wenn das nicht reicht und du es erlaubt hast (jederzeit im Profil änderbar), geht eine verkleinerte Kopie ohne Metadaten an Google Gemini; Gesichter werden vorher auf deinem Gerät unkenntlich gemacht. Wir speichern diese Kopie nicht. Wählst du ein Bild aus deinen Fotos, sieht die App nur dieses eine Bild."),
        ("Empfänger und Drittländer",
         "Auftragsverarbeiter sind Supabase Inc. (Datenbank, Anmeldung, Server-Funktionen) und Google (Gemini, nur für KI-Funktionen). Beide können Daten auch in den USA verarbeiten; Grundlage sind EU-Standardvertragsklauseln bzw. das EU-US Data Privacy Framework. Bei „Mit Apple anmelden“ oder Google gelten zusätzlich deren Datenschutzbestimmungen."),
        ("Speicherdauer",
         "Deine Daten bleiben gespeichert, bis du sie oder dein Konto löschst. An die KI gesendete Texte und Fotos speichern wir nicht."),
        ("Keine Werbung, kein Tracking",
         "Keine Werbung, keine Analyse- oder Tracking-Dienste von Drittanbietern."),
        ("Löschen",
         "Im Profil unter „Konto löschen“ entfernst du alle deine Daten – auf dem Gerät und auf dem Server, auch die deines Instan-Kontos in InstanTrack. Lokale Daten verschwinden außerdem, wenn du die App löschst."),
        ("Deine Rechte",
         "Du hast das Recht auf Auskunft, Berichtigung, Löschung, Einschränkung der Verarbeitung, Datenübertragbarkeit, Widerspruch und Widerruf deiner Einwilligung (mit Wirkung für die Zukunft) – schreib uns an \(Impressum.email). Du kannst dich außerdem bei einer Datenschutz-Aufsichtsbehörde beschweren, z. B. bei der Landesbeauftragten für den Datenschutz Niedersachsen."),
    ]
}

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Version \(PrivacyPolicy.version) · Stand \(PrivacyPolicy.date)")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(PrivacyPolicy.sections, id: \.title) { section in
                    Card {
                        Text(section.title).font(.headline)
                        Text(section.text).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Datenschutz")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - "Fertig" in every sheet

/// Sheets cover the tab bar, so every sheet gets a "Fertig" on the right.
struct DoneButtonModifier: ViewModifier {
    var title = "Fertig"
    var action: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(title) { if let action { action() } else { dismiss() } }
                    .fontWeight(.semibold)
            }
        }
    }
}

extension View {
    /// Adds "Fertig" on the right of a sheet's navigation bar (apply to the sheet's root view).
    func doneButton(_ title: String = "Fertig", action: (() -> Void)? = nil) -> some View {
        modifier(DoneButtonModifier(title: title, action: action))
    }
}

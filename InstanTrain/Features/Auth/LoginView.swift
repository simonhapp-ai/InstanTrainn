import SwiftUI

/// Sign-in for returning users (new users go through the onboarding).
struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var message: String?
    @FocusState private var focusedField: Field?

    private enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    LogoMark().frame(height: 56)
                    Text(model.configuration.appName).font(.largeTitle.bold())
                    Text("Du trainierst. Wir merken uns alles.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 48)

                if model.isCloudAvailable {
                    SocialSignInButtons()
                    HStack(spacing: 10) {
                        Rectangle().fill(Theme.border).frame(height: 2)
                        Text("oder mit E-Mail").font(.caption.weight(.heavy)).foregroundStyle(.secondary).fixedSize()
                        Rectangle().fill(Theme.border).frame(height: 2)
                    }
                    VStack(spacing: 12) {
                        TextField("E-Mail", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .password }
                            .padding()
                            .cardSurface(corner: 14)
                        SecureField("Passwort", text: $password)
                            .textContentType(.password)
                            .focused($focusedField, equals: .password)
                            .submitLabel(.go)
                            .onSubmit(submit)
                            .padding()
                            .cardSurface(corner: 14)
                        if let message {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button(action: submit) {
                            if isBusy { ProgressView().tint(.white) } else { Text("Anmelden") }
                        }
                        .buttonStyle(.primary)
                        .disabled(isBusy || email.isEmpty || password.isEmpty)
                    }
                } else {
                    Card {
                        Label("Konten sind in dieser Version nicht eingerichtet.", systemImage: "info.circle").font(.subheadline)
                        Text("Starte lokal – alles bleibt auf diesem Gerät.").font(.footnote).foregroundStyle(.secondary)
                    }
                }

                VStack(spacing: 12) {
                    Button {
                        model.wantsSignIn = false
                        resetOnboarding()
                    } label: {
                        Label("Neu hier? Fragen beantworten", systemImage: "sparkles").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.secondary)
                    Button("Ohne Konto starten") { model.startLocal() }.font(.subheadline)
                    Button("Demo mit Beispieldaten") { model.startDemo() }.font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(24)
        }
        .background(Theme.background)
        .scrollDismissesKeyboard(.interactively)
    }

    private func resetOnboarding() {
        UserDefaults.standard.set(false, forKey: AppModel.onboardingCompletedKey)
        model.restartOnboarding()
    }

    private func submit() {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                try await model.signIn(email: email, password: password)
                password = ""
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

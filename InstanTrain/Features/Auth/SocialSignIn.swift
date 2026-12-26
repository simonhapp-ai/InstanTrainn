import AuthenticationServices
import CryptoKit
import SwiftUI

/// The random nonce for "Sign in with Apple": Apple gets its SHA-256 hash, Supabase the raw
/// value – so a stolen ID token cannot be replayed.
enum AppleNonce {
    static func random(length: Int = 32) -> String {
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in characters[Int.random(in: 0..<characters.count, using: &generator)] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// "Mit Apple fortfahren" and "Mit Google fortfahren" – both create the account on first use.
struct SocialSignInButtons: View {
    /// Runs right before the account starts (e.g. keep the onboarding answers).
    var beforeSignIn: (() -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = ""
    @State private var isBusy = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 10) {
            SignInWithAppleButton(.continue) { request in
                nonce = AppleNonce.random()
                request.requestedScopes = [.fullName, .email]
                request.nonce = AppleNonce.sha256(nonce)
            } onCompletion: { result in
                handleApple(result)
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .disabled(isBusy)

            Button {
                signInWithGoogle()
            } label: {
                HStack(spacing: 10) {
                    Text("G").font(.title3.weight(.black)).foregroundStyle(Color(red: 0.26, green: 0.52, blue: 0.96))
                    Text("Mit Google fortfahren")
                }
            }
            .buttonStyle(.chunky(.neutral, size: .large))
            .disabled(isBusy)

            if isBusy { ProgressView().padding(.top, 2) }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                message = "Die Anmeldung mit Apple hat nicht geklappt. Versuch es noch einmal."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else {
                message = "Apple hat keine Anmeldedaten geliefert."
                return
            }
            let name = credential.fullName.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
            run { try await model.signInWithApple(idToken: idToken, nonce: nonce, fullName: name) }
        }
    }

    private func signInWithGoogle() {
        run { try await model.signInWithGoogle() }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        beforeSignIn?()
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                try await action()
            } catch is CancellationError {
                // Closed by the user – nothing to say.
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

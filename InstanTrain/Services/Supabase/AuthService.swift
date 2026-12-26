import Foundation
import InstanTrainKit
import Supabase

struct AuthUser: Equatable, Sendable {
    var id: UUID
    var email: String?
    /// Account lives only on this device (no cloud sync).
    var isLocalOnly: Bool
    /// The demo account with sample history.
    var hasSampleData: Bool = false
}

enum SignUpOutcome: Equatable, Sendable {
    case signedIn(AuthUser)
    /// Supabase requires e-mail confirmation before the first sign-in.
    case confirmationRequired
}

enum AuthError: LocalizedError, Equatable {
    case notConfigured
    case invalidInput(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Konten sind in dieser Version nicht eingerichtet. Du kannst lokal starten."
        case .invalidInput(let message): message
        case .failed(let message): message
        }
    }
}

@MainActor
protocol AuthService: AnyObject {
    var isCloudAvailable: Bool { get }
    /// Restores a persisted session (refreshing it if needed).
    func restoreSession() async -> AuthUser?
    func signIn(email: String, password: String) async throws -> AuthUser
    func signUp(email: String, password: String) async throws -> SignUpOutcome
    func signOut() async
    /// Deletes the account server-side (cascades to all user rows).
    func deleteAccount() async throws
}

/// E-mail + password auth via Supabase. Sessions are persisted in the Keychain by the SDK.
@MainActor
final class SupabaseAuthService: AuthService {
    private let client: SupabaseClient
    var isCloudAvailable: Bool { true }

    init(client: SupabaseClient) {
        self.client = client
    }

    func restoreSession() async -> AuthUser? {
        do {
            let session = try await client.auth.session
            return AuthUser(id: session.user.id, email: session.user.email, isLocalOnly: false)
        } catch {
            return nil
        }
    }

    func signIn(email: String, password: String) async throws -> AuthUser {
        try Self.validate(email: email, password: password)
        do {
            let session = try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            return AuthUser(id: session.user.id, email: session.user.email, isLocalOnly: false)
        } catch {
            AppLog.auth.notice("Sign in failed")
            throw AuthError.failed(Self.friendlyMessage(for: error))
        }
    }

    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        try Self.validate(email: email, password: password)
        do {
            let response = try await client.auth.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password)
            if let session = response.session {
                return .signedIn(AuthUser(id: session.user.id, email: session.user.email, isLocalOnly: false))
            }
            return .confirmationRequired
        } catch {
            AppLog.auth.notice("Sign up failed")
            throw AuthError.failed(Self.friendlyMessage(for: error))
        }
    }

    // MARK: Apple + Google

    /// Where Supabase sends the browser back after Google (must be in the project's redirect URLs).
    static var redirectURL: URL { URL(string: "\(SharedConfiguration.urlScheme)://auth-callback")! }

    /// Native "Sign in with Apple": Apple's ID token + the raw nonce go to Supabase.
    /// Apple shares the name only on the very first sign-in, so it is kept in the user metadata.
    func signInWithApple(idToken: String, nonce: String, fullName: String?) async throws -> AuthUser {
        do {
            let session = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))
            if let fullName, !fullName.isEmpty {
                _ = try? await client.auth.update(user: UserAttributes(data: ["full_name": .string(fullName)]))
            }
            return AuthUser(id: session.user.id, email: session.user.email, isLocalOnly: false)
        } catch {
            AppLog.auth.notice("Apple sign in failed")
            throw AuthError.failed(Self.friendlyMessage(for: error))
        }
    }

    /// Google through the system browser sheet (ASWebAuthenticationSession, PKCE) – no Google SDK.
    func signInWithGoogle() async throws -> (user: AuthUser, name: String?) {
        do {
            let session = try await client.auth.signInWithOAuth(provider: .google, redirectTo: Self.redirectURL)
            let metadata = session.user.userMetadata
            let name = (metadata["full_name"] ?? metadata["name"]).flatMap { $0.stringValue }
            return (AuthUser(id: session.user.id, email: session.user.email, isLocalOnly: false), name)
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            AppLog.auth.notice("Google sign in failed")
            throw AuthError.failed(Self.friendlyMessage(for: error))
        }
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let text = String(describing: error).lowercased()
        return text.contains("canceledlogin") || text.contains("cancelled") || text.contains("canceled")
    }

    func signOut() async {
        do {
            try await client.auth.signOut(scope: .local)
        } catch {
            AppLog.auth.notice("Sign out request failed; local session cleared anyway")
        }
    }

    func deleteAccount() async throws {
        do {
            try await client.rpc("delete_my_account").execute()
            try? await client.auth.signOut(scope: .local)
        } catch {
            throw AuthError.failed("Dein Konto konnte gerade nicht gelöscht werden. Versuch es noch einmal, wenn du online bist.")
        }
    }

    static func validate(email: String, password: String) throws {
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("@"), trimmed.contains("."), trimmed.count >= 5 else {
            throw AuthError.invalidInput("Bitte gib eine gültige E-Mail-Adresse ein.")
        }
        guard password.count >= 8 else {
            throw AuthError.invalidInput("Das Passwort braucht mindestens 8 Zeichen.")
        }
    }

    /// Maps SDK errors to calm, non-technical messages. Never echoes credentials.
    private static func friendlyMessage(for error: Error) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("invalid login") || text.contains("invalid_credentials") {
            return "E-Mail oder Passwort ist falsch."
        }
        if text.contains("already registered") || text.contains("user_already_exists") {
            return "Mit dieser E-Mail gibt es schon ein Konto. Melde dich an."
        }
        if text.contains("email not confirmed") || text.contains("email_not_confirmed") {
            return "Bitte bestätige zuerst deine E-Mail – schau in dein Postfach."
        }
        if text.contains("provider is not enabled") || text.contains("provider_disabled") || text.contains("unsupported provider") {
            return "Diese Anmeldung ist auf dem Server noch nicht eingerichtet."
        }
        if error is URLError || text.contains("offline") || text.contains("network") {
            return "Du bist offline. Verbinde dich mit dem Internet oder starte lokal."
        }
        return "Etwas ist schiefgelaufen. Bitte versuch es noch einmal."
    }
}

/// Accounts that live only on this device: the demo (with sample history) or a
/// personal local profile (empty, for testing with your own values).
@MainActor
final class LocalAuthService: AuthService {
    static let demoUserId = UUID(uuidString: "D3300000-0000-4000-8000-000000000001")!
    private static let kindKey = "local.session.kind"
    private static let localIdKey = "local.session.userId"
    private let defaults: UserDefaults

    var isCloudAvailable: Bool { false }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var localUserId: UUID {
        if let stored = defaults.string(forKey: Self.localIdKey).flatMap(UUID.init(uuidString:)) { return stored }
        let id = UUID()
        defaults.set(id.uuidString, forKey: Self.localIdKey)
        return id
    }

    func restoreSession() async -> AuthUser? {
        switch defaults.string(forKey: Self.kindKey) {
        case "demo": demoUser
        case "local": localUser
        default: nil
        }
    }

    var demoUser: AuthUser { AuthUser(id: Self.demoUserId, email: nil, isLocalOnly: true, hasSampleData: true) }
    var localUser: AuthUser { AuthUser(id: localUserId, email: nil, isLocalOnly: true) }

    func startDemo() -> AuthUser {
        defaults.set("demo", forKey: Self.kindKey)
        return demoUser
    }

    func startLocal() -> AuthUser {
        defaults.set("local", forKey: Self.kindKey)
        return localUser
    }

    func signIn(email: String, password: String) async throws -> AuthUser { throw AuthError.notConfigured }
    func signUp(email: String, password: String) async throws -> SignUpOutcome { throw AuthError.notConfigured }

    func signOut() async {
        defaults.removeObject(forKey: Self.kindKey)
    }

    func deleteAccount() async throws {
        if defaults.string(forKey: Self.kindKey) == "local" { defaults.removeObject(forKey: Self.localIdKey) }
        defaults.removeObject(forKey: Self.kindKey)
    }
}

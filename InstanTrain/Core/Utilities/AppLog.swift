import Foundation
import OSLog

/// Central loggers. Rules: never log passwords, tokens, e-mail addresses,
/// HealthKit values or food/body data. Use `privacy: .public` only for
/// technical, non-personal values (table names, status codes).
enum AppLog {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "InstanTrain"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let auth = Logger(subsystem: subsystem, category: "auth")
    static let persistence = Logger(subsystem: subsystem, category: "persistence")
    static let sync = Logger(subsystem: subsystem, category: "sync")
    static let workout = Logger(subsystem: subsystem, category: "workout")
    static let network = Logger(subsystem: subsystem, category: "network")
    static let health = Logger(subsystem: subsystem, category: "health")
    static let analytics = Logger(subsystem: subsystem, category: "analytics")
}

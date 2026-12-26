import Foundation
import Observation
import InstanTrainKit

/// What the user sees about sync – deliberately calm and non-technical.
enum SyncStatus: Equatable {
    /// Demo mode or no Supabase project configured.
    case localOnly
    case idle(lastSync: Date?)
    case syncing
    /// Changes are saved on the device and wait for a connection.
    case waiting(pending: Int)

    var message: String {
        switch self {
        case .localOnly: "Auf diesem Gerät gespeichert"
        case .idle(let date): date.map { "Synchronisiert \($0.formatted(.relative(presentation: .named).locale(Locale(identifier: "de_DE"))))" } ?? "Synchronisiert"
        case .syncing: "Synchronisiere …"
        case .waiting: "Lokal gespeichert. Wird später synchronisiert."
        }
    }

    var symbol: String {
        switch self {
        case .localOnly: "iphone"
        case .idle: "checkmark.icloud"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .waiting: "icloud.slash"
        }
    }
}

/// Outbox-based sync: push local changes (FIFO), then pull server changes
/// newer than a per-table cursor. Last-write-wins on `updated_at`.
/// Network work never blocks the UI – local writes have already completed.
@MainActor
@Observable
final class SyncEngine {
    private(set) var status: SyncStatus
    private(set) var lastSyncedAt: Date?

    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private let remote: RemoteSyncClient?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var scheduledTask: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var needsAnotherRun = false
    /// Called after pulled changes were applied, so in-memory state can refresh.
    @ObservationIgnored var onRemoteChanges: (() -> Void)?

    static let pageSize = 500

    init(store: LocalStore, remote: RemoteSyncClient?, defaults: UserDefaults = .standard) {
        self.store = store
        self.remote = remote
        self.defaults = defaults
        self.status = remote == nil ? .localOnly : .idle(lastSync: nil)
        self.lastSyncedAt = defaults.object(forKey: "sync.lastSyncedAt.\(store.userId)") as? Date
        if remote != nil { status = store.pendingCount() > 0 ? .waiting(pending: store.pendingCount()) : .idle(lastSync: lastSyncedAt) }
    }

    var pendingCount: Int { store.pendingCount() }

    /// Debounced background sync after local writes.
    func scheduleSync(after delay: Duration = .seconds(2)) {
        guard remote != nil else { return }
        scheduledTask?.cancel()
        scheduledTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard let remote else { return }
        if isRunning {
            needsAnotherRun = true
            return
        }
        isRunning = true
        status = .syncing
        defer { isRunning = false }

        repeat {
            needsAnotherRun = false
            do {
                try await push(remote)
                let changed = try await pull(remote)
                lastSyncedAt = .now
                defaults.set(lastSyncedAt, forKey: "sync.lastSyncedAt.\(store.userId)")
                if changed { onRemoteChanges?() }
                try? await remote.upsertSyncMetadata(metadata())
            } catch SyncError.offline {
                AppLog.sync.info("Offline – will retry later")
                break
            } catch {
                AppLog.sync.error("Sync failed: \(String(describing: error), privacy: .public)")
                break
            }
        } while needsAnotherRun

        let pending = store.pendingCount()
        status = pending > 0 ? .waiting(pending: pending) : .idle(lastSync: lastSyncedAt)
    }

    // MARK: Push

    private func push(_ remote: RemoteSyncClient) async throws {
        for item in store.queuedItems() {
            guard let type = item.entityType, let payload = store.payload(for: item) else {
                store.markUploaded(item, uploadedPayload: Data())
                continue
            }
            do {
                try await remote.upsert(table: type.tableName, payload: payload)
                store.markUploaded(item, uploadedPayload: payload)
            } catch SyncError.offline {
                throw SyncError.offline
            } catch {
                // Keep the item (no data loss) and back off; continue with the rest.
                store.markFailed(item, error: String(describing: error))
                AppLog.sync.error("Upload of \(type.tableName, privacy: .public) failed, will retry")
            }
        }
    }

    // MARK: Pull

    private func pull(_ remote: RemoteSyncClient) async throws -> Bool {
        var changed = false
        let decoder = SyncCoding.makeDecoder()
        for type in SyncEntityType.allCases {
            var cursor = defaults.string(forKey: cursorKey(type))
            while true {
                let page: RemoteChangePage
                do {
                    page = try await remote.changes(table: type.tableName, after: cursor, limit: Self.pageSize)
                } catch SyncError.rejected(let message) where Self.isMissingTable(message) {
                    // A table from a newer migration that is not live yet: skip it, sync the rest.
                    AppLog.sync.notice("Table \(type.tableName, privacy: .public) not available yet – skipped")
                    break
                }
                guard page.count > 0 else { break }
                let results = try apply(page.rows, as: type, decoder: decoder)
                changed = changed || results.contains { $0 == .inserted || $0 == .updated }
                store.persist()
                cursor = page.lastCursor ?? cursor
                defaults.set(cursor, forKey: cursorKey(type))
                if page.count < Self.pageSize { break }
            }
        }
        return changed
    }

    /// PostgREST "table not found" (schema cache) or Postgres "undefined table".
    nonisolated static func isMissingTable(_ message: String) -> Bool {
        message.contains("PGRST205") || message.contains("42P01")
    }

    private func apply(_ rows: Data, as type: SyncEntityType, decoder: JSONDecoder) throws -> [LocalStore.RemoteApplyResult] {
        func decodeAndApply<T: SyncableValue>(_: T.Type) throws -> [LocalStore.RemoteApplyResult] {
            try decoder.decode([T].self, from: rows)
                .filter { $0.ownerId == store.userId }
                .map { store.applyRemote($0) }
        }
        switch type {
        case .profile: return try decodeAndApply(UserProfile.self)
        case .customExercise: return try decodeAndApply(CustomExercise.self)
        case .workoutSession: return try decodeAndApply(WorkoutSession.self)
        case .workoutExercise: return try decodeAndApply(WorkoutExerciseEntry.self)
        case .setLog: return try decodeAndApply(SetLog.self)
        case .bodyWeight: return try decodeAndApply(BodyWeightEntry.self)
        case .conversionPreference: return try decodeAndApply(ConversionPreference.self)
        case .trainingPlan: return try decodeAndApply(TrainingPlan.self)
        case .sportActivity: return try decodeAndApply(SportActivity.self)
        case .dailyCheckIn: return try decodeAndApply(DailyCheckIn.self)
        }
    }

    private func cursorKey(_ type: SyncEntityType) -> String { "sync.cursor.\(store.userId).\(type.rawValue)" }

    private func metadata() -> SyncMetadataRow {
        let deviceKey = "sync.deviceId"
        let deviceId = defaults.string(forKey: deviceKey) ?? {
            let id = UUID().uuidString
            defaults.set(id, forKey: deviceKey)
            return id
        }()
        return SyncMetadataRow(
            id: StableUUID.make("sync-metadata:\(store.userId):\(deviceId)"),
            userId: store.userId,
            deviceId: deviceId,
            lastPushAt: .now,
            lastPullAt: .now,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            pendingCount: store.pendingCount(),
            updatedAt: .now
        )
    }
}

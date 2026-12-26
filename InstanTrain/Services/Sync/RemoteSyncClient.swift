import Foundation
import Supabase
import InstanTrainKit

/// Server side of the sync. Implemented with Supabase; mockable in tests.
nonisolated protocol RemoteSyncClient: Sendable {
    /// Idempotent insert-or-update of one row (primary key `id`).
    func upsert(table: String, payload: Data) async throws
    /// Rows changed after `cursor` (server `synced_at`), oldest first.
    func changes(table: String, after cursor: String?, limit: Int) async throws -> RemoteChangePage
    func upsertSyncMetadata(_ metadata: SyncMetadataRow) async throws
}

nonisolated struct RemoteChangePage: Sendable {
    /// JSON array of rows exactly as returned by PostgREST.
    var rows: Data
    var count: Int
    /// `synced_at` of the last row – the next cursor.
    var lastCursor: String?
}

nonisolated struct SyncMetadataRow: Codable, Sendable {
    var id: UUID
    var userId: UUID
    var deviceId: String
    var lastPushAt: Date?
    var lastPullAt: Date?
    var appVersion: String
    var pendingCount: Int
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case deviceId = "device_id"
        case lastPushAt = "last_push_at"
        case lastPullAt = "last_pull_at"
        case appVersion = "app_version"
        case pendingCount = "pending_count"
        case updatedAt = "updated_at"
    }
}

nonisolated enum SyncError: Error {
    /// No connectivity – stop and retry later without counting as a failure of the row.
    case offline
    case rejected(String)
}

nonisolated struct SupabaseSyncClient: RemoteSyncClient {
    let client: SupabaseClient

    func upsert(table: String, payload: Data) async throws {
        do {
            // Payloads are already in Postgres column format; AnyJSON forwards them untouched.
            let row = try JSONDecoder().decode(AnyJSON.self, from: payload)
            try await client.from(table).upsert(row, onConflict: "id", returning: .minimal).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func changes(table: String, after cursor: String?, limit: Int) async throws -> RemoteChangePage {
        do {
            var query = client.from(table).select()
            if let cursor { query = query.gt("synced_at", value: cursor) }
            let response = try await query.order("synced_at", ascending: true).limit(limit).execute()
            let cursors = try JSONDecoder().decode([CursorRow].self, from: response.data)
            return RemoteChangePage(rows: response.data, count: cursors.count, lastCursor: cursors.last?.syncedAt)
        } catch {
            throw Self.map(error)
        }
    }

    func upsertSyncMetadata(_ metadata: SyncMetadataRow) async throws {
        do {
            let payload = try SyncCoding.makeEncoder().encode(metadata)
            let row = try JSONDecoder().decode(AnyJSON.self, from: payload)
            try await client.from("sync_metadata").upsert(row, onConflict: "id", returning: .minimal).execute()
        } catch {
            throw Self.map(error)
        }
    }

    private struct CursorRow: Decodable {
        var syncedAt: String?
        enum CodingKeys: String, CodingKey { case syncedAt = "synced_at" }
    }

    static func map(_ error: Error) -> Error {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
                 .cannotFindHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed:
                return SyncError.offline
            default:
                return SyncError.rejected("network: \(urlError.code.rawValue)")
            }
        }
        if let postgrest = error as? PostgrestError {
            return SyncError.rejected("postgrest \(postgrest.code ?? "?"): \(postgrest.message)")
        }
        return SyncError.rejected(String(describing: type(of: error)))
    }
}

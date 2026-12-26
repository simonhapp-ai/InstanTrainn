import Foundation
import SwiftData
import InstanTrainKit

/// Local sync state of a cached record.
enum SyncState: String, Codable, Sendable {
    /// Changed locally, waiting in the outbox.
    case pending
    /// Matches the server.
    case synced
    /// Demo / local-only data that is never uploaded.
    case localOnly = "local_only"
}

/// SwiftData cache for every user-owned row.
///
/// The `payload` is the exact JSON row that Supabase stores (see the Codable
/// domain types in InstanTrainKit), so the outbox can upload it as-is and pulls
/// can store server rows without a separate mapping layer. A few columns are
/// duplicated out of the payload so SwiftData can filter and sort cheaply.
@Model
final class CachedRecord {
    /// "<table>:<uuid>" – unique across entity types.
    @Attribute(.unique) var key: String
    var id: UUID
    var entityTypeRaw: String
    var userId: UUID
    /// workout_id for exercises, workout_exercise_id for sets, food_product_id for entries.
    var parentId: UUID?
    /// started_at / performed_at / consumed_at / measured_at – used for ordering.
    var sortDate: Date
    var updatedAt: Date
    var deletedAt: Date?
    var syncStateRaw: String
    var payload: Data

    init(key: String, id: UUID, entityType: SyncEntityType, userId: UUID, parentId: UUID?, sortDate: Date,
         updatedAt: Date, deletedAt: Date?, syncState: SyncState, payload: Data) {
        self.key = key
        self.id = id
        self.entityTypeRaw = entityType.rawValue
        self.userId = userId
        self.parentId = parentId
        self.sortDate = sortDate
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStateRaw = syncState.rawValue
        self.payload = payload
    }

    var syncState: SyncState {
        get { SyncState(rawValue: syncStateRaw) ?? .pending }
        set { syncStateRaw = newValue.rawValue }
    }

    static func makeKey(_ type: SyncEntityType, _ id: UUID) -> String { "\(type.rawValue):\(id.uuidString)" }
}

/// Outbox entry. One entry per entity: repeated local edits coalesce into it,
/// and the push always sends the record's *current* payload (idempotent upsert).
@Model
final class SyncQueueItem {
    @Attribute(.unique) var key: String
    var id: UUID
    var userId: UUID
    var entityTypeRaw: String
    var entityId: UUID
    var operationRaw: String
    var createdAt: Date
    var retryCount: Int
    var lastError: String?
    var nextAttemptAt: Date?

    init(userId: UUID, entityType: SyncEntityType, entityId: UUID, operation: SyncOperation, createdAt: Date = .now) {
        self.key = CachedRecord.makeKey(entityType, entityId)
        self.id = UUID()
        self.userId = userId
        self.entityTypeRaw = entityType.rawValue
        self.entityId = entityId
        self.operationRaw = operation.rawValue
        self.createdAt = createdAt
        self.retryCount = 0
    }

    var entityType: SyncEntityType? { SyncEntityType(rawValue: entityTypeRaw) }
    var operation: SyncOperation { SyncOperation(rawValue: operationRaw) ?? .update }
}

enum PersistenceController {
    static let schema = Schema([CachedRecord.self, SyncQueueItem.self])

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            "InstanTrain",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            allowsSave: true
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

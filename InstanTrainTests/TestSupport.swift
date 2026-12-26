import Foundation
import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// Everything a test needs, wired like the app but in memory and without network.
@MainActor
struct TestEnvironment {
    let container: ModelContainer
    let store: LocalStore
    let repository: LocalWorkoutRepository
    let analytics: LocalProductAnalytics
    let liveActivity: NoopLiveActivityController
    let widget: NoopWidgetSnapshotPublisher
    let userId: UUID

    init(userId: UUID = UUID(), syncEnabled: Bool = false) throws {
        container = try PersistenceController.makeContainer(inMemory: true)
        self.userId = userId
        store = LocalStore(context: ModelContext(container), userId: userId, isSyncEnabled: syncEnabled)
        repository = LocalWorkoutRepository(store: store)
        analytics = LocalProductAnalytics()
        liveActivity = NoopLiveActivityController()
        widget = NoopWidgetSnapshotPublisher()
    }

    func makeService(clock: @escaping () -> Date = { .now }) -> WorkoutService {
        WorkoutService(repository: repository, analytics: analytics, liveActivity: liveActivity,
                       widgetPublisher: widget, clock: clock)
    }

    /// Stores a finished workout with the given sets, `daysAgo` days in the past.
    @discardableResult
    func seedWorkout(_ focus: WorkoutFocus, daysAgo: Int, _ items: [(ExerciseDefinition, [(Double, Int)])]) -> WorkoutSession {
        let start = Date.now.addingTimeInterval(TimeInterval(-daysAgo * 86_400))
        let session = store.save(WorkoutSession(userId: userId, startedAt: start, endedAt: start.addingTimeInterval(2_700),
                                                durationSeconds: 2_700, focus: focus), now: start)
        for (position, item) in items.enumerated() {
            let entry = store.save(WorkoutExerciseEntry(userId: userId, workoutId: session.id, exercise: item.0,
                                                        position: position, plannedSets: item.1.count, createdAt: start), now: start)
            for (index, set) in item.1.enumerated() {
                store.save(SetLog(userId: userId, workoutExerciseId: entry.id, setNumber: index + 1,
                                  weight: set.0, reps: set.1, performedAt: start.addingTimeInterval(TimeInterval(index * 120))), now: start)
            }
        }
        return session
    }
}

enum Lib {
    static let bench = ExerciseLibrary.exercise(named: "Bench Press")!
    static let dbBench = ExerciseLibrary.exercise(named: "Dumbbell Bench Press")!
    static let latPulldown = ExerciseLibrary.exercise(named: "Lat Pulldown")!
    static let legPress = ExerciseLibrary.exercise(named: "Leg Press")!
}

/// In-memory stand-in for Supabase PostgREST. Records upload order, can go offline.
actor MockRemoteSyncClient: RemoteSyncClient {
    private(set) var uploads: [(table: String, id: String)] = []
    private var rows: [String: [String: [String: Any]]] = [:]
    var isOffline = false
    var rejectTables: Set<String> = []
    /// Tables of a migration that is not live yet (PostgREST answers PGRST205).
    var missingTables: Set<String> = []
    private var cursor = 0

    func setOffline(_ offline: Bool) { isOffline = offline }
    func setRejected(_ tables: Set<String>) { rejectTables = tables }
    func setMissing(_ tables: Set<String>) { missingTables = tables }

    func upsert(table: String, payload: Data) async throws {
        if isOffline { throw SyncError.offline }
        if missingTables.contains(table) { throw SyncError.rejected("postgrest PGRST205: Could not find the table 'public.\(table)'") }
        if rejectTables.contains(table) { throw SyncError.rejected("test rejection") }
        guard var object = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let id = object["id"] as? String else { throw SyncError.rejected("bad payload") }
        cursor += 1
        object["synced_at"] = String(format: "2026-11-30T10:00:00.%06d+00:00", cursor)
        rows[table, default: [:]][id.lowercased()] = object
        uploads.append((table, id))
    }

    func changes(table: String, after cursor: String?, limit: Int) async throws -> RemoteChangePage {
        if isOffline { throw SyncError.offline }
        if missingTables.contains(table) { throw SyncError.rejected("postgrest PGRST205: Could not find the table 'public.\(table)'") }
        let all = (rows[table] ?? [:]).values
            .filter { cursor == nil || ($0["synced_at"] as! String) > cursor! }
            .sorted { ($0["synced_at"] as! String) < ($1["synced_at"] as! String) }
            .prefix(limit)
        let data = try JSONSerialization.data(withJSONObject: Array(all))
        return RemoteChangePage(rows: data, count: all.count, lastCursor: all.last?["synced_at"] as? String)
    }

    func upsertSyncMetadata(_ metadata: SyncMetadataRow) async throws {
        if isOffline { throw SyncError.offline }
    }

    func count(_ table: String) -> Int { rows[table]?.count ?? 0 }

    /// Simulates an edit made on another device.
    func injectRow(table: String, json: [String: Any]) {
        cursor += 1
        var object = json
        object["synced_at"] = String(format: "2026-11-30T10:00:00.%06d+00:00", cursor)
        rows[table, default: [:]][(json["id"] as! String).lowercased()] = object
    }
}

func isolatedDefaults(file: StaticString = #filePath, line: UInt = #line) -> UserDefaults {
    let name = "instantrain.tests.\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
}

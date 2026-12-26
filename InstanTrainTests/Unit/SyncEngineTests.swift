import XCTest
@testable import InstanTrain
import InstanTrainKit

@MainActor
final class SyncEngineTests: XCTestCase {
    func testLocalWritesGoToTheOutboxAndUploadInDependencyOrder() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        let service = env.makeService()

        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)
        service.setWeight(80)
        service.completeSet()
        XCTAssertEqual(env.store.pendingCount(), 3, "session, exercise, set are queued (coalesced)")

        await sync.syncNow()

        let tables = await remote.uploads.map(\.table)
        XCTAssertEqual(tables, ["workout_sessions", "workout_exercises", "set_logs"])
        XCTAssertEqual(env.store.pendingCount(), 0)
        XCTAssertEqual(sync.status, .idle(lastSync: sync.lastSyncedAt))
    }

    func testOfflineKeepsEverythingAndSyncsLater() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        await remote.setOffline(true)
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        let service = env.makeService()
        service.startWorkout(focus: .legs)
        service.addExercise(Lib.legPress)
        service.setWeight(180)
        service.completeSet()

        await sync.syncNow()

        XCTAssertEqual(env.store.pendingCount(), 3)
        XCTAssertEqual(sync.status, .waiting(pending: 3))
        XCTAssertEqual(sync.status.message, "Lokal gespeichert. Wird später synchronisiert.")
        XCTAssertEqual(env.repository.allSets().count, 1, "Logging worked offline")

        await remote.setOffline(false)
        await sync.syncNow()
        XCTAssertEqual(env.store.pendingCount(), 0)
        let uploaded = await remote.count("set_logs")
        XCTAssertEqual(uploaded, 1)
    }

    func testRejectedRowsStayQueuedWithBackoff() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        await remote.setRejected(["body_weight_entries"])
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        ProfileRepository(store: env.store).logBodyWeight(80.4)

        await sync.syncNow()

        let items = env.store.queuedItems(now: .distantFuture)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.retryCount, 1)
        XCTAssertNotNil(items.first?.lastError)
        XCTAssertTrue(env.store.queuedItems(now: .now).isEmpty, "Backoff delays the next attempt")
    }

    func testRepeatedEditsCoalesceIntoOneUpload() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        let profiles = ProfileRepository(store: env.store)
        var profile = profiles.profile()
        for name in ["A", "Al", "Ale", "Alex"] {
            profile.displayName = name
            profile = profiles.save(profile)
        }
        XCTAssertEqual(env.store.pendingCount(), 1)

        await sync.syncNow()

        let uploads = await remote.uploads
        XCTAssertEqual(uploads.count, 1)
    }

    func testPullAppliesNewerRemoteChangesAndKeepsNewerLocalOnes() async throws {
        let env = try TestEnvironment(syncEnabled: true)
        let remote = MockRemoteSyncClient()
        let sync = SyncEngine(store: env.store, remote: remote, defaults: isolatedDefaults())
        var changed = false
        sync.onRemoteChanges = { changed = true }

        // A body weight logged on another device.
        let otherDeviceId = UUID()
        await remote.injectRow(table: "body_weight_entries", json: [
            "id": otherDeviceId.uuidString, "user_id": env.userId.uuidString, "weight_kg": 80.6,
            "measured_at": "2026-11-29T07:00:00.000Z", "created_at": "2026-11-29T07:00:00.000Z",
            "updated_at": "2026-11-29T07:00:00.000Z",
        ])
        // A row from another user must never be applied locally.
        await remote.injectRow(table: "body_weight_entries", json: [
            "id": UUID().uuidString, "user_id": UUID().uuidString, "weight_kg": 99.0,
            "measured_at": "2026-11-29T07:00:00.000Z", "created_at": "2026-11-29T07:00:00.000Z",
            "updated_at": "2026-11-29T07:00:00.000Z",
        ])

        await sync.syncNow()

        XCTAssertTrue(changed)
        let weights = ProfileRepository(store: env.store).bodyWeights()
        XCTAssertEqual(weights.map(\.weightKg), [80.6])

        // Local edit that is newer than the server copy wins over a stale pull.
        var local = try XCTUnwrap(weights.first)
        local.weightKg = 80.2
        env.store.save(local, now: Date(timeIntervalSince1970: 1_900_000_000))
        var stale = local
        stale.weightKg = 70
        stale.updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(env.store.applyRemote(stale), .keptLocal)
        XCTAssertEqual(ProfileRepository(store: env.store).bodyWeights().first?.weightKg, 80.2)
    }

    func testDemoModeNeverQueuesUploads() throws {
        let env = try TestEnvironment(syncEnabled: false)
        let service = env.makeService()
        service.startWorkout(focus: .push)
        service.addExercise(Lib.bench)
        service.setWeight(80)
        service.completeSet()
        XCTAssertEqual(env.store.pendingCount(), 0)
        XCTAssertEqual(SyncEngine(store: env.store, remote: nil).status, .localOnly)
    }

    func testDataIsScopedPerUser() throws {
        let env = try TestEnvironment()
        env.seedWorkout(.push, daysAgo: 1, [(Lib.bench, [(80, 10)])])
        let otherUser = LocalStore(context: env.store.context, userId: UUID(), isSyncEnabled: false)
        XCTAssertTrue(LocalWorkoutRepository(store: otherUser).sessions().isEmpty)
        XCTAssertEqual(env.repository.sessions().count, 1)
    }
}

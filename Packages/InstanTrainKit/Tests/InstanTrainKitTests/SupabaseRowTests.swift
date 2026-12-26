import XCTest
@testable import InstanTrainKit

final class SupabaseRowTests: XCTestCase {
    func testClearedOptionalsAreSentAsExplicitNull() throws {
        var session = WorkoutSession(userId: UUID(), startedAt: .now, pausedAt: .now, focus: .push)
        session.pausedAt = nil // resumed on this device – the server must forget the pause too
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: SyncCoding.encodeRow(session)) as? [String: Any])
        XCTAssertTrue(object["paused_at"] is NSNull)
        XCTAssertTrue(object["ended_at"] is NSNull)
        XCTAssertEqual(Set(object.keys), Set(WorkoutSession.tableColumns))
    }

    func testEncodeRowIsDeterministicAndRoundTrips() throws {
        let log = SetLog(userId: UUID(), workoutExerciseId: UUID(), setNumber: 2, weight: 82.5, reps: 10, rir: nil)
        let first = try SyncCoding.encodeRow(log)
        let second = try SyncCoding.encodeRow(log)
        XCTAssertEqual(first, second)
        let decoded = try SyncCoding.makeDecoder().decode(SetLog.self, from: first)
        XCTAssertEqual(decoded.weight, 82.5)
        XCTAssertNil(decoded.rir)
    }

    /// Every column the app writes must exist in the Postgres schema.
    func testSwiftColumnsMatchMigrations() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("supabase/migrations")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "sql" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        // All migrations in order; drop "--" comments, they may contain ";".
        let sql = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.range(of: "--").map { String(line[..<$0.lowerBound]) } ?? String(line) }
            .joined(separator: "\n")

        let tables: [SyncEntityType: [String]] = [
            .profile: UserProfile.tableColumns,
            .customExercise: CustomExercise.tableColumns,
            .workoutSession: WorkoutSession.tableColumns,
            .workoutExercise: WorkoutExerciseEntry.tableColumns,
            .setLog: SetLog.tableColumns,
            .bodyWeight: BodyWeightEntry.tableColumns,
            .conversionPreference: ConversionPreference.tableColumns,
            .trainingPlan: TrainingPlan.tableColumns,
            .sportActivity: SportActivity.tableColumns,
            .dailyCheckIn: DailyCheckIn.tableColumns,
        ]
        XCTAssertEqual(Set(tables.keys), Set(SyncEntityType.allCases))

        for (type, columns) in tables {
            let header = "create table public.\(type.tableName) ("
            let start = try XCTUnwrap(sql.range(of: header), "missing table \(type.tableName)")
            let rest = sql[start.upperBound...]
            let body = rest[..<(rest.range(of: "\n);")?.lowerBound ?? rest.endIndex)]
            var sqlColumns = Set(body.split(separator: "\n").compactMap { line -> String? in
                let word = line.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init)
                guard let word, let first = word.first, first.isLetter, !["check", "unique", "primary"].contains(word) else { return nil }
                return word
            })
            // Columns added later: "alter table public.<table> … add column [if not exists] <name>".
            var searchStart = sql.startIndex
            while let alter = sql.range(of: "alter table public.\(type.tableName)\n", range: searchStart..<sql.endIndex)
                ?? sql.range(of: "alter table public.\(type.tableName) ", range: searchStart..<sql.endIndex) {
                let statement = sql[alter.upperBound...].prefix { $0 != ";" }
                for match in statement.matches(of: /add column (?:if not exists )?([a-z_0-9]+)/) {
                    sqlColumns.insert(String(match.1))
                }
                searchStart = alter.upperBound
            }
            for column in columns {
                XCTAssertTrue(sqlColumns.contains(column), "\(type.tableName).\(column) is missing in the migration")
            }
            XCTAssertTrue(sqlColumns.contains("synced_at"), "\(type.tableName) needs synced_at for pulls")
        }
    }
}

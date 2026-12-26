import XCTest
@testable import InstanTrainKit

final class LibraryTests: XCTestCase {
    func testLibraryHasEnoughUniqueExercises() {
        let exercises = ExerciseLibrary.exercises
        XCTAssertGreaterThanOrEqual(exercises.count, 30)
        XCTAssertEqual(Set(exercises.map(\.id)).count, exercises.count)
        XCTAssertEqual(Set(exercises.map { $0.name.lowercased() }).count, exercises.count)
        XCTAssertTrue(exercises.allSatisfy { !$0.instructions.isEmpty && $0.isSystem })
        for group in MuscleGroup.allCases {
            XCTAssertTrue(exercises.contains { $0.muscleGroup == group }, "No exercise for \(group)")
        }
    }

    func testConversionRulesReferenceLibraryExercises() {
        for rule in ExerciseLibrary.conversionRules {
            XCTAssertNotNil(ExerciseLibrary.exercise(id: rule.sourceExercise), rule.description)
            XCTAssertNotNil(ExerciseLibrary.exercise(id: rule.targetExercise), rule.description)
            XCTAssertTrue(rule.factor > 0 && rule.factor < 10)
            XCTAssertTrue((0...1).contains(rule.confidence))
        }
    }

    func testAliasLookup() {
        XCTAssertEqual(ExerciseLibrary.exercise(named: "Bankdrücken")?.name, "Bench Press")
        XCTAssertEqual(ExerciseCatalog().search("pulldown").first?.name, "Lat Pulldown")
    }

    func testFocusRoundTrip() {
        for focus in WorkoutFocus.quickOptions + [.free, .muscle(.biceps)] {
            XCTAssertEqual(WorkoutFocus(rawValue: focus.rawValue), focus)
        }
    }

    func testSyncCodingRoundTripKeepsMilliseconds() throws {
        let date = Date(timeIntervalSince1970: 1_790_000_000.123)
        let log = SetLog(userId: UUID(), workoutExerciseId: UUID(), setNumber: 1, weight: 82.5, reps: 10, performedAt: date)
        let data = try SyncCoding.makeEncoder().encode(log)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"workout_exercise_id\""))
        XCTAssertTrue(json.contains("\"performed_at\""))
        let decoded = try SyncCoding.makeDecoder().decode(SetLog.self, from: data)
        XCTAssertEqual(decoded.performedAt.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertNotNil(SyncCoding.parse("2026-11-30T10:00:00.123456+00:00"))
        XCTAssertNotNil(SyncCoding.parse("2026-11-30T10:00:00+00:00"))
    }

    func testStableUUIDIsDeterministic() {
        XCTAssertEqual(StableUUID.make("a"), StableUUID.make("a"))
        XCTAssertNotEqual(StableUUID.make("a"), StableUUID.make("b"))
    }
}

/// Scans the repository for secrets that must never be committed or shipped.
final class SecurityScanTests: XCTestCase {
    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // InstanTrainKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // InstanTrainKit
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
    }

    private let scannedExtensions: Set<String> = ["swift", "plist", "xcconfig", "ts", "json", "toml", "sql", "md", "entitlements", "pbxproj", "example"]
    private let skippedDirectories: Set<String> = [".git", ".build", "node_modules", "DerivedData", ".swiftpm", "build"]

    func testNoSecretsInRepository() throws {
        let patterns: [(String, Regex<Substring>)] = [
            ("Google API key", /AIza[0-9A-Za-z_\-]{30,}/),
            ("Google auth key (AI Studio)", /AQ\.[0-9A-Za-z_\-]{40,}/),
            ("Supabase secret key", /sb_secret_[0-9A-Za-z_\-]{20,}/), // placeholders like sb_secret_xxx are fine
            ("JWT (service role or anon key)", /eyJhbGciOi[0-9A-Za-z_\-]{20,}\.[0-9A-Za-z_\-]{20,}/),
            ("Private key", /-----BEGIN (?:RSA |EC )?PRIVATE KEY-----/),
        ]
        var findings: [String] = []
        let enumerator = FileManager.default.enumerator(at: repositoryRoot, includingPropertiesForKeys: [.isDirectoryKey])
        while let url = enumerator?.nextObject() as? URL {
            if skippedDirectories.contains(url.lastPathComponent) {
                enumerator?.skipDescendants()
                continue
            }
            // Local, git-ignored configuration may legitimately hold the publishable key.
            if url.lastPathComponent == "Local.xcconfig" || url.lastPathComponent == ".env" { continue }
            guard scannedExtensions.contains(url.pathExtension),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for (label, pattern) in patterns where text.contains(pattern) {
                findings.append("\(label) in \(url.path.replacingOccurrences(of: repositoryRoot.path, with: ""))")
            }
        }
        XCTAssertEqual(findings, [], "Secrets found in the repository")
    }

    func testClientNeverReferencesServiceRoleKey() throws {
        let appSources = repositoryRoot.appendingPathComponent("InstanTrain")
        let enumerator = FileManager.default.enumerator(at: appSources, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard ["swift", "plist"].contains(url.pathExtension),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            XCTAssertFalse(text.localizedCaseInsensitiveContains("service_role"), url.lastPathComponent)
            XCTAssertFalse(text.contains("GEMINI_API_KEY"), url.lastPathComponent)
        }
    }
}

/// The hand-written date coding must match ISO8601DateFormatter exactly (rows are compared byte-wise).
final class SyncDateCodingTests: XCTestCase {
    func testFormatMatchesFoundationAndRoundTrips() {
        let reference = ISO8601DateFormatter()
        reference.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<2_000 {
            let millis = Double(Int64.random(in: -2_000_000_000_000...4_000_000_000_000, using: &generator))
            let date = Date(timeIntervalSince1970: millis / 1000)
            XCTAssertEqual(SyncCoding.format(date), reference.string(from: date))
            XCTAssertEqual(SyncCoding.parse(SyncCoding.format(date))!.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.0005)
        }
    }

    func testParsesServerVariants() {
        let base = SyncCoding.parse("2026-11-30T10:00:00Z")!
        XCTAssertEqual(SyncCoding.parse("2026-11-30T10:00:00+00:00"), base)
        XCTAssertEqual(SyncCoding.parse("2026-11-30T11:30:00+01:30"), base)
        XCTAssertEqual(SyncCoding.parse("2026-11-30T10:00:00.123456+00:00")!.timeIntervalSince(base), 0.123456, accuracy: 0.000_001)
        XCTAssertEqual(SyncCoding.parse("2026-11-30 10:00:00+00"), base)
        XCTAssertNil(SyncCoding.parse("2026-13-30T10:00:00Z"))
        XCTAssertNil(SyncCoding.parse("gestern"))
        XCTAssertNil(SyncCoding.parse("2026-11-30T10:00:00Zjunk"))
    }

    func testDecodingThousandsOfRowsIsFast() throws {
        let decoder = SyncCoding.makeDecoder()
        let row = Data(#"{"a":"2026-11-30T10:00:00.123Z","b":"2026-11-30T10:00:00.123456+00:00"}"#.utf8)
        struct Row: Decodable { let a: Date; let b: Date }
        let start = Date.now
        for _ in 0..<4_000 { _ = try decoder.decode(Row.self, from: row) }
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 0.5)
    }
}

import Foundation

/// Every table the app synchronises. The order is the dependency order used for
/// pulling (parents before children). Pushing follows the outbox FIFO order,
/// which already respects dependencies because parents are created first.
public enum SyncEntityType: String, Codable, CaseIterable, Sendable {
    case profile = "profiles"
    case customExercise = "custom_exercises"
    case workoutSession = "workout_sessions"
    case workoutExercise = "workout_exercises"
    case setLog = "set_logs"
    case bodyWeight = "body_weight_entries"
    case conversionPreference = "user_conversion_preferences"
    case trainingPlan = "training_plans"
    case sportActivity = "sport_activities"
    case dailyCheckIn = "daily_checkins"

    public var tableName: String { rawValue }
}

public enum SyncOperation: String, Codable, Sendable {
    case insert, update, delete
}

/// JSON coding used for outbox payloads. ISO-8601 with fractional seconds keeps
/// millisecond precision for last-write-wins comparisons.
public enum SyncCoding {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(format(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = parse(text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(text)")
        }
        return decoder
    }

    /// "2026-11-30T10:00:00.123Z" – UTC with milliseconds.
    public static func format(_ date: Date) -> String {
        let millis = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let days = millis >= 0 ? millis / 86_400_000 : (millis - 86_399_999) / 86_400_000
        var rest = millis - days * 86_400_000
        let (year, month, day) = civil(fromDays: days)
        let hour = rest / 3_600_000; rest %= 3_600_000
        let minute = rest / 60_000; rest %= 60_000
        let second = rest / 1000
        let milli = rest % 1000
        func pad(_ value: Int64, _ width: Int) -> String {
            let text = String(value)
            return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))T\(pad(hour, 2)):\(pad(minute, 2)):\(pad(second, 2)).\(pad(milli, 3))Z"
    }

    /// Parses ISO-8601 timestamps with or without fractional seconds (any number of digits, e.g.
    /// Postgres' microseconds) and with "Z" or a "+hh:mm" offset. Hand-written: rows are decoded by the
    /// thousand on the main thread, and creating an `ISO8601DateFormatter` per date cost ~1 ms each.
    public static func parse(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        var index = 0
        func number(_ digits: Int) -> Int64? {
            guard index + digits <= bytes.count else { return nil }
            var value: Int64 = 0
            for _ in 0..<digits {
                let byte = bytes[index]
                guard byte >= 48, byte <= 57 else { return nil }
                value = value * 10 + Int64(byte - 48)
                index += 1
            }
            return value
        }
        func expect(_ char: UInt8) -> Bool {
            guard index < bytes.count, bytes[index] == char else { return false }
            index += 1
            return true
        }
        guard let year = number(4), expect(45), let month = number(2), expect(45), let day = number(2),
              index < bytes.count, bytes[index] == 84 || bytes[index] == 116 || bytes[index] == 32 else { return nil }
        index += 1
        guard let hour = number(2), expect(58), let minute = number(2), expect(58), let second = number(2),
              (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 61 else { return nil }
        var fraction = 0.0
        if index < bytes.count, bytes[index] == 46 {
            index += 1
            var scale = 0.1
            let start = index
            while index < bytes.count, bytes[index] >= 48, bytes[index] <= 57 {
                fraction += Double(bytes[index] - 48) * scale
                scale /= 10
                index += 1
            }
            guard index > start else { return nil }
        }
        var offset: Int64 = 0
        if index < bytes.count {
            let sign = bytes[index]
            if sign == 90 || sign == 122 {
                index += 1
            } else if sign == 43 || sign == 45 {
                index += 1
                guard let hours = number(2) else { return nil }
                _ = expect(58)
                let minutes = number(2) ?? 0
                offset = (hours * 3600 + minutes * 60) * (sign == 45 ? -1 : 1)
            } else {
                return nil
            }
        }
        guard index == bytes.count else { return nil }
        let days = daysFromCivil(year: year, month: month, day: day)
        let seconds = days * 86_400 + hour * 3600 + minute * 60 + second - offset
        return Date(timeIntervalSince1970: Double(seconds) + fraction)
    }

    /// Days since 1970-01-01 (proleptic Gregorian; Howard Hinnant's algorithm).
    private static func daysFromCivil(year: Int64, month: Int64, day: Int64) -> Int64 {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func civil(fromDays days: Int64) -> (Int64, Int64, Int64) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let day = doy - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (month <= 2 ? yoe + era * 400 + 1 : yoe + era * 400, month, day)
    }
}

/// A value stored as one row of a Supabase table. `tableColumns` lists every
/// column the client writes, so uploads can send explicit `null`s: PostgREST
/// upserts only touch columns present in the body, and a value cleared on the
/// device (e.g. `paused_at` after resuming) must be cleared on the server too.
public protocol SupabaseRow: Codable {
    static var tableColumns: [String] { get }
}

extension UserProfile: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension DailyCheckIn: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension SportActivity: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension WorkoutSession: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension WorkoutExerciseEntry: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension SetLog: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension CustomExercise: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension BodyWeightEntry: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension ConversionPreference: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension TrainingPlan: SupabaseRow {
    public static var tableColumns: [String] { CodingKeys.allCases.map(\.stringValue) }
}

extension SyncCoding {
    /// Encodes a row for upload/caching: every column present (missing optionals as `null`),
    /// keys sorted so equal rows produce equal bytes.
    public static func encodeRow<T: SupabaseRow>(_ value: T) throws -> Data {
        let data = try makeEncoder().encode(value)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
        for column in T.tableColumns where object[column] == nil {
            object[column] = NSNull()
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}

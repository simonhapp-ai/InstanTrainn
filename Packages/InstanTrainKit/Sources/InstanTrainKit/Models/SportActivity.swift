import Foundation

/// A finished run, ride, row, swim, Hyrox, mobility or athletics session. Synced to `sport_activities`.
/// Strength and calisthenics stay in `workout_sessions` with their sets; Apple Health workouts are never uploaded.
public struct SportActivity: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userId: UUID
    public var discipline: TrainingDiscipline
    public var title: String
    public var startedAt: Date
    public var durationSeconds: Int
    public var distanceMeters: Int?
    /// Felt effort 1 (very easy) … 10 (maximal).
    public var effort: Int?
    /// The planned workout this session followed (nil = free session).
    public var plannedWorkoutId: UUID?
    public var blocksCompleted: Int?
    public var blocksPlanned: Int?
    public var notes: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID = UUID(), userId: UUID, discipline: TrainingDiscipline, title: String, startedAt: Date,
        durationSeconds: Int, distanceMeters: Int? = nil, effort: Int? = nil, plannedWorkoutId: UUID? = nil,
        blocksCompleted: Int? = nil, blocksPlanned: Int? = nil, notes: String? = nil,
        createdAt: Date? = nil, updatedAt: Date? = nil, deletedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.discipline = discipline
        self.title = String(title.prefix(80))
        self.startedAt = startedAt
        self.durationSeconds = max(0, durationSeconds)
        self.distanceMeters = distanceMeters.flatMap { $0 > 0 ? $0 : nil }
        self.effort = effort.map { min(10, max(1, $0)) }
        self.plannedWorkoutId = plannedWorkoutId
        self.blocksCompleted = blocksCompleted
        self.blocksPlanned = blocksPlanned
        self.notes = notes
        self.createdAt = createdAt ?? startedAt
        self.updatedAt = updatedAt ?? startedAt
        self.deletedAt = deletedAt
    }

    public var endedAt: Date { startedAt.addingTimeInterval(TimeInterval(durationSeconds)) }

    /// Seconds per km (running and walking-type sessions with a distance).
    public var paceSecondsPerKm: Int? {
        guard let distanceMeters, distanceMeters >= 100, durationSeconds > 0 else { return nil }
        return Int((Double(durationSeconds) / Double(distanceMeters) * 1_000).rounded())
    }

    /// "5:42 min/km".
    public var paceText: String? {
        paceSecondsPerKm.map { "\($0 / 60):\(String(format: "%02d", $0 % 60)) min/km" }
    }

    /// "5,2 km".
    public var distanceText: String? {
        distanceMeters.map { $0 >= 1_000 ? "\(SessionBlock.number((Double($0) / 100).rounded() / 10)) km" : "\($0) m" }
    }

    public var minutes: Int { Int((Double(durationSeconds) / 60).rounded()) }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, discipline, title, effort, notes
        case userId = "user_id"
        case startedAt = "started_at"
        case durationSeconds = "duration_seconds"
        case distanceMeters = "distance_meters"
        case plannedWorkoutId = "planned_workout_id"
        case blocksCompleted = "blocks_completed"
        case blocksPlanned = "blocks_planned"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }
}

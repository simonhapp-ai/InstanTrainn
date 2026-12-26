import Foundation
import InstanTrainKit

/// A domain value that is cached locally and synced to one Supabase table.
protocol SyncableValue: SupabaseRow, Sendable, Identifiable where ID == UUID {
    static var entityType: SyncEntityType { get }
    var ownerId: UUID { get }
    var parentId: UUID? { get }
    var sortDate: Date { get }
    var updatedAt: Date { get set }
    var deletedAt: Date? { get set }
}

extension SyncableValue {
    var parentId: UUID? { nil }
}

extension UserProfile: SyncableValue {
    static var entityType: SyncEntityType { .profile }
    var ownerId: UUID { id }
    var sortDate: Date { createdAt }
    /// Profiles are never soft-deleted; account deletion removes them server-side.
    var deletedAt: Date? {
        get { nil }
        set { _ = newValue }
    }
}

extension WorkoutSession: SyncableValue {
    static var entityType: SyncEntityType { .workoutSession }
    var ownerId: UUID { userId }
    var sortDate: Date { startedAt }
}

extension WorkoutExerciseEntry: SyncableValue {
    static var entityType: SyncEntityType { .workoutExercise }
    var ownerId: UUID { userId }
    var parentId: UUID? { workoutId }
    var sortDate: Date { createdAt }
}

extension SetLog: SyncableValue {
    static var entityType: SyncEntityType { .setLog }
    var ownerId: UUID { userId }
    var parentId: UUID? { workoutExerciseId }
    var sortDate: Date { performedAt }
}

extension CustomExercise: SyncableValue {
    static var entityType: SyncEntityType { .customExercise }
    var ownerId: UUID { userId }
    var sortDate: Date { createdAt }
}

extension BodyWeightEntry: SyncableValue {
    static var entityType: SyncEntityType { .bodyWeight }
    var ownerId: UUID { userId }
    var sortDate: Date { measuredAt }
}

extension TrainingPlan: SyncableValue {
    static var entityType: SyncEntityType { .trainingPlan }
    var ownerId: UUID { userId }
    var sortDate: Date { createdAt }
}

extension ConversionPreference: SyncableValue {
    static var entityType: SyncEntityType { .conversionPreference }
    var ownerId: UUID { userId }
    var sortDate: Date { updatedAt }
}

extension SportActivity: SyncableValue {
    static var entityType: SyncEntityType { .sportActivity }
    var ownerId: UUID { userId }
    var sortDate: Date { startedAt }
}

extension DailyCheckIn: SyncableValue {
    static var entityType: SyncEntityType { .dailyCheckIn }
    var ownerId: UUID { userId }
    var sortDate: Date { date() ?? createdAt }
}

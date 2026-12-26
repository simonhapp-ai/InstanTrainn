import SwiftData
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// The strength the onboarding shows must be exactly the strength the account uses
/// (body map, bubbles, start weights) – one source for everything.
@MainActor
final class OnboardingStrengthTransferTests: XCTestCase {
    func testOnboardingStrengthArrivesUnchangedInTheAccount() throws {
        var draft = OnboardingDraft()
        draft.apply(GuidedOnboarding.profile(from: [
            .basics: "31, männlich, 1,82 Meter, 82 Kilo",
            .goal: "Muskeln aufbauen, Ziel 86 Kilo",
            .experience: "seit drei Jahren im Gym",
            .schedule: "viermal die Woche, eine Stunde",
            .strength: "Bankdrücken 100 kg mal 5, Kniebeuge 140 mal 5, Kreuzheben 180 mal 3, 12 Klimmzüge",
            .endurance: "5 km in 24 Minuten, 40 Liegestütze",
            .limits: "nein",
        ]))
        XCTAssertEqual(draft.sex, .male)
        XCTAssertEqual(draft.heightCm, 182)
        XCTAssertEqual(draft.benchmarks.count, 3)
        let preview = draft.strengthProfile()

        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(),
            defaults: isolatedDefaults()
        )
        session.applyOnboarding(draft)
        let account = session.workout.strengthProfile

        XCTAssertEqual(session.profile.heightCm, 182)
        XCTAssertEqual(session.profile.sex, .male)
        XCTAssertEqual(session.profile.endurance?.maxPullUps, 12)
        XCTAssertEqual(session.latestBodyWeight, 82)
        XCTAssertEqual(account.level, preview.level)
        for muscle in MuscleGroup.allCases {
            XCTAssertEqual(StrengthMap.percent(for: muscle, profile: account), StrengthMap.percent(for: muscle, profile: preview),
                           "\(muscle) differs between onboarding and account")
        }
        let bench = try XCTUnwrap(ExerciseLibrary.exercise(named: "Bench Press"))
        XCTAssertEqual(account.estimatedOneRepMax(for: bench) ?? 0, preview.estimatedOneRepMax(for: bench) ?? -1, accuracy: 0.01)
        XCTAssertEqual(account.strength(for: bench)?.source, .benchmark)
    }
}

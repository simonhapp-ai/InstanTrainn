import SwiftData
import UIKit
import XCTest
@testable import InstanTrain
import InstanTrainKit

/// First run: privacy consent first, one-time tab intros, profile photo, first steps with red
/// badges, the rest-day Home and the Apple nonce.
@MainActor
final class FirstRunTests: XCTestCase {
    private func photoDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("photos-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeModel(defaults: UserDefaults) throws -> AppModel {
        AppModel(configuration: .preview, container: try PersistenceController.makeContainer(inMemory: true),
                 defaults: defaults, photoDirectory: photoDirectory(), autoLaunch: false)
    }

    func testPrivacyMustBeAcceptedOncePerPolicyVersion() throws {
        let defaults = isolatedDefaults()
        let model = try makeModel(defaults: defaults)
        XCTAssertFalse(model.hasAcceptedPrivacy, "first launch starts with the consent")
        model.acceptPrivacy()
        XCTAssertTrue(model.hasAcceptedPrivacy)
        XCTAssertNotNil(model.privacyAcceptedAt)
        XCTAssertTrue(try makeModel(defaults: defaults).hasAcceptedPrivacy, "remembered on the next launch")

        defaults.set("0.9", forKey: AppModel.privacyVersionKey)
        XCTAssertFalse(try makeModel(defaults: defaults).hasAcceptedPrivacy, "a new policy version asks again")
    }

    func testLogoAnimationPlaysOnlyOnTheVeryFirstLaunch() throws {
        let defaults = isolatedDefaults()
        let model = try makeModel(defaults: defaults)
        XCTAssertFalse(model.hasSeenIntroAnimation)
        model.markIntroAnimationSeen()
        XCTAssertTrue(try makeModel(defaults: defaults).hasSeenIntroAnimation, "later launches show the end state")
    }

    func testAnswersAreKeptForTheAccountWithoutLeavingTheOnboarding() throws {
        let defaults = isolatedDefaults()
        let model = try makeModel(defaults: defaults)
        var draft = OnboardingDraft()
        draft.name = "Kim"
        draft.split = .arnold
        model.stashOnboarding(draft)
        XCTAssertFalse(model.hasCompletedOnboarding, "no jump to the login screen while Apple/Google is open")
        XCTAssertEqual(OnboardingDraft.load(from: defaults)?.split, .arnold)
    }

    func testTabIntrosAppearOnlyOnce() throws {
        let model = try makeModel(defaults: isolatedDefaults())
        model.showIntroIfNeeded(for: .home)
        XCTAssertNil(model.tabIntro, "Home has no intro")
        model.showIntroIfNeeded(for: .plan)
        XCTAssertEqual(model.tabIntro?.tab, .plan)
        model.finishIntro()
        model.showIntroIfNeeded(for: .plan)
        XCTAssertNil(model.tabIntro)
        model.showIntroIfNeeded(for: .progress)
        XCTAssertEqual(model.tabIntro?.tab, .progress)
        XCTAssertEqual(TabIntro.intro(for: .understand)?.rows.count, 3)
    }

    func testOnboardingPhotoBelongsToTheAccountThatStarts() throws {
        let store = ProfilePhotoStore(directory: photoDirectory())
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1_200, height: 900)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 900))
        }
        store.save(image, for: nil)
        XCTAssertTrue(store.hasPhoto(for: nil))

        let user = UUID()
        store.adoptPending(for: user)
        XCTAssertFalse(store.hasPhoto(for: nil))
        let saved = try XCTUnwrap(store.image(for: user))
        XCTAssertEqual(saved.size.width, saved.size.height, "square avatar")
        XCTAssertLessThanOrEqual(saved.size.width * saved.scale, 600)

        store.remove(for: user)
        XCTAssertFalse(store.hasPhoto(for: user))
    }

    func testFirstStepsFollowWhatTheUserReallyDid() throws {
        let photos = ProfilePhotoStore(directory: photoDirectory())
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(try PersistenceController.makeContainer(inMemory: true)),
            supabase: nil, configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: MockHealthDataService(),
            defaults: isolatedDefaults()
        )
        XCTAssertEqual(session.openFirstSteps(photos: photos), FirstStep.allCases)

        session.markFirstStep(.article)
        session.markFirstStep(.bodyMap)
        XCTAssertTrue(session.isDone(.article, photos: photos))
        XCTAssertTrue(session.isDone(.bodyMap, photos: photos))

        session.workout.startWorkout(focus: .push)
        XCTAssertTrue(session.isDone(.workout, photos: photos), "starting counts")
        session.workout.discardWorkout()
        XCTAssertFalse(session.isDone(.workout, photos: photos))

        photos.save(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { _ in }, for: session.user.id)
        XCTAssertEqual(session.openFirstSteps(photos: photos), [.workout])
    }

    func testRestDayHidesTheTrainingCard() {
        let calendar = Calendar.current
        let tuesday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let wednesday = calendar.date(byAdding: .day, value: 1, to: tuesday)!
        let plan = PlanGenerator.generate(PlanRequest(
            location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5], sessionMinutes: 60,
            experience: .underOneYear, goal: .maintenance
        ), userId: UUID())
        XCTAssertFalse(HomeLayout.showsTrainingCard(plan: plan, isWorkoutActive: false, now: tuesday), "rest day")
        XCTAssertTrue(HomeLayout.showsTrainingCard(plan: plan, isWorkoutActive: false, now: wednesday))
        XCTAssertTrue(HomeLayout.showsTrainingCard(plan: plan, isWorkoutActive: true, now: tuesday), "running workout")
        XCTAssertTrue(HomeLayout.showsTrainingCard(plan: nil, isWorkoutActive: false, now: tuesday), "invites to create a plan")
    }

    func testAppleNonceIsHashedForAppleAndRawForSupabase() {
        XCTAssertEqual(AppleNonce.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let nonce = AppleNonce.random()
        XCTAssertEqual(nonce.count, 32)
        XCTAssertNotEqual(nonce, AppleNonce.random())
        XCTAssertEqual(SupabaseAuthService.redirectURL.absoluteString, "instantrain://auth-callback")
    }
}

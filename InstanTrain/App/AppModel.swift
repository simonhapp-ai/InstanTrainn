import Foundation
import Observation
import SwiftData
import Supabase
import InstanTrainKit

enum AppTab: Hashable {
    case home, plan, understand, progress
}

/// App-wide state: configuration, auth phase and simple routing.
@MainActor
@Observable
final class AppModel {
    enum Phase {
        case launching
        case signedOut
        case signedIn(SessionServices)
    }

    private(set) var phase: Phase = .launching
    private(set) var hasCompletedOnboarding: Bool
    /// The privacy policy (current version) was accepted on this device – the first action ever.
    private(set) var hasAcceptedPrivacy: Bool
    /// Shows the sign-in screen instead of the onboarding (returning users).
    var wantsSignIn = false
    var selectedTab: AppTab = .home
    /// The workout lives in the Heute tab: "presenting" it means switching there. Reading it says
    /// whether the user is looking at the running workout right now.
    var isWorkoutPresented: Bool {
        get { selectedTab == .home && (session?.workout.isActive ?? false) }
        set { if newValue { selectedTab = .home } }
    }
    /// A run / ride / Hyrox session from the plan (blocks instead of sets).
    var sportSession: PlannedWorkout?
    var isStartWorkoutPresented = false
    /// "Eintragen": build a training yourself – dictated or picked – and save or start it.
    var isEntryPresented = false
    var isProfilePresented = false
    var isWeekProgressPresented = false
    /// Month view behind the streak badge (which days counted).
    var isActivityCalendarPresented = false
    /// The daily check-in ("Wie geht's dir heute?") – first open of a day.
    var isCheckInPresented = false
    /// The first "LOS" asks for Live Activities, then notifications, before the workout starts.
    var startPermission: StartPermissionStep?
    @ObservationIgnored private var pendingStart: PlannedWorkout?
    static let askedStartPermissionsKey = "permissions.askedOnFirstStart"
    /// Re-running the onboarding for an existing account (from the profile).
    var isOnboardingReplayPresented = false
    /// One-time explanation of a tab (Plan, Verstehen, Fortschritt) on its first visit.
    var tabIntro: TabIntro?
    /// Screenshots don't show the one-time tab intros (except `-uiPreview intro-<tab>`).
    @ObservationIgnored private var suppressesIntros = false
    /// Screenshots don't get the daily check-in either (except `-uiPreview checkin`).
    @ObservationIgnored private var suppressesCheckIn = false
    /// An article to open in Verstehen (notification tap or `-uiPreview article-<slug>`).
    var articlePreview: String?
    #if DEBUG
    /// `-uiPreview onboarding-<stage>` opens the quick onboarding at that stage (screenshots only).
    var onboardingPreviewStage: String?
    /// `-uiPreview understand-<front|back|upper|lower>[-<muscle>]` for body map screenshots.
    /// `-uiPreview understand[-<zone>[-<muscle>]][-edit]`, e.g. `understand-chest-upperChest`.
    var bodyMapPreview: (zone: String?, muscle: String?, edit: Bool)?
    /// `-uiPreview week-adjust|plan-adapted`: the holiday scenario (Arnold split, 2× gym + calisthenics).
    var weekAdjustPreview: (text: String, scrolls: Bool)?
    /// `-uiPreview plan-setup`: the plan setup opens on "Was willst du trainieren?".
    var opensPlanSetup = false
    var opensPlanExplanation = false
    /// `-uiPreview home-day`: Heute scrolled to "Dein Tag" with a check-in (screenshots only).
    var scrollsToDayCard = false
    /// `-uiPreview entry`: the "Eintragen" sheet with a dictated training (screenshots only).
    var entryPreviewText: String?
    /// `-uiPreview profile-goal|personal|settings`: the profile with that page open.
    var profilePreviewPage: String?
    #endif

    let configuration: AppConfiguration
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored let supabase: SupabaseClient?
    @ObservationIgnored private let cloudAuth: SupabaseAuthService?
    @ObservationIgnored private let localAuth: LocalAuthService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored private let liveActivity: LiveActivityControlling
    @ObservationIgnored private let widgetPublisher: WidgetSnapshotPublishing
    @ObservationIgnored let health: HealthDataService
    @ObservationIgnored private var launchTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    /// Profile photos on this device (onboarding photo waits until an account starts).
    let photos: ProfilePhotoStore

    static let onboardingCompletedKey = "onboarding.completed.v2"
    static let introAnimationKey = "intro.animation.seen"
    static let privacyVersionKey = "privacy.accepted.version"
    static let privacyDateKey = "privacy.accepted.at"

    init(
        configuration: AppConfiguration = .load(),
        container: ModelContainer? = nil,
        defaults: UserDefaults = .standard,
        photoDirectory: URL? = nil,
        autoLaunch: Bool = true
    ) {
        self.configuration = configuration
        self.defaults = defaults
        self.photos = ProfilePhotoStore(directory: photoDirectory)
        self.hasCompletedOnboarding = defaults.bool(forKey: Self.onboardingCompletedKey)
        self.hasAcceptedPrivacy = defaults.string(forKey: Self.privacyVersionKey) == PrivacyPolicy.version
        if let container {
            self.container = container
        } else {
            do {
                self.container = try PersistenceController.makeContainer()
            } catch {
                AppLog.persistence.fault("Persistent store unavailable, using memory: \(error.localizedDescription, privacy: .public)")
                self.container = try! PersistenceController.makeContainer(inMemory: true)
            }
        }
        if let url = configuration.supabaseURL, let key = configuration.supabasePublishableKey {
            let client = SupabaseClient(supabaseURL: url, supabaseKey: key)
            self.supabase = client
            self.cloudAuth = SupabaseAuthService(client: client)
        } else {
            self.supabase = nil
            self.cloudAuth = nil
        }
        self.localAuth = LocalAuthService(defaults: defaults)
        let analytics = LocalProductAnalytics()
        self.analytics = analytics
        self.liveActivity = LiveActivityController(analytics: analytics)
        self.widgetPublisher = WidgetSnapshotPublisher()
        self.health = HealthKitService(defaults: defaults)

        // Live Activity / widget buttons run App Intents in this process and land here.
        WorkoutIntentBridge.handler = { [weak self] action in
            await self?.handleQuickAction(action)
        }
        if autoLaunch {
            launchTask = Task { [weak self] in await self?.launch() }
        }
    }

    var session: SessionServices? {
        if case .signedIn(let session) = phase { return session }
        return nil
    }

    var isCloudAvailable: Bool { cloudAuth != nil }

    // MARK: Auth

    func launch() async {
        #if DEBUG
        // Screenshot/QA helper: `-uiPreview home|plan|understand|progress|profile|week|checkin|workout|onboarding`.
        if let screen = defaults.string(forKey: "uiPreview") {
            // Screenshots skip the consent screen (not stored), except the welcome screen itself.
            hasAcceptedPrivacy = screen != "welcome"
            suppressesIntros = !screen.hasPrefix("intro-")
            suppressesCheckIn = screen != "checkin"
            if screen == "welcome" { replaysIntroAnimation = true; phase = .signedOut; return }
            if screen == "login" { hasCompletedOnboarding = true; wantsSignIn = true; phase = .signedOut; return }
            applyPreview(screen)
            return
        }
        #endif
        if let cloudAuth, let user = await cloudAuth.restoreSession() {
            activate(user)
        } else if let user = await localAuth.restoreSession() {
            activate(user)
        } else {
            phase = .signedOut
        }
        analytics.track(.appOpened)
    }

    func signIn(email: String, password: String) async throws {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let user = try await cloudAuth.signIn(email: email, password: password)
        await localAuth.signOut()
        activate(user)
    }

    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let outcome = try await cloudAuth.signUp(email: email, password: password)
        if case .signedIn(let user) = outcome {
            await localAuth.signOut()
            activate(user)
        }
        return outcome
    }

    func signInWithApple(idToken: String, nonce: String, fullName: String?) async throws {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let user = try await cloudAuth.signInWithApple(idToken: idToken, nonce: nonce, fullName: fullName)
        await localAuth.signOut()
        activate(user)
        adoptName(fullName)
    }

    func signInWithGoogle() async throws {
        guard let cloudAuth else { throw AuthError.notConfigured }
        let result = try await cloudAuth.signInWithGoogle()
        await localAuth.signOut()
        activate(result.user)
        adoptName(result.name)
    }

    /// A name from Apple/Google fills an empty profile name (never overwrites one).
    private func adoptName(_ name: String?) {
        guard let session, let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty,
              (session.profile.displayName ?? "").isEmpty else { return }
        session.updateProfile { $0.displayName = name.split(separator: " ").first.map(String.init) ?? name }
    }

    /// Demo account with sample history.
    func startDemo() {
        activate(localAuth.startDemo())
    }

    /// Personal profile on this device only – no sample data, ideal for your own values.
    func startLocal() {
        activate(localAuth.startLocal())
    }

    func signOut() async {
        if let session {
            if session.workout.isActive { session.workout.discardWorkout() }
            if session.user.isLocalOnly {
                await localAuth.signOut()
            } else {
                await session.sync.syncNow()
                await cloudAuth?.signOut()
            }
        }
        widgetPublisher.publish(.inactive)
        liveActivity.end(finalState: nil)
        resetPresentation()
        phase = .signedOut
    }

    func deleteAccount() async throws {
        guard let session else { return }
        if session.user.isLocalOnly {
            session.store.eraseAllLocalData()
            UserDefaults.standard.removeObject(forKey: "\(DemoDataSeeder.seededKey).\(session.user.id)")
            try await localAuth.deleteAccount()
        } else {
            try await cloudAuth?.deleteAccount()
            session.store.eraseAllLocalData()
        }
        photos.remove(for: session.user.id)
        session.exercisePhotos.removeAll()
        widgetPublisher.publish(.inactive)
        liveActivity.end(finalState: nil)
        resetPresentation()
        phase = .signedOut
    }

    private func resetPresentation() {
        isWorkoutPresented = false
        isProfilePresented = false
        isWeekProgressPresented = false
        isActivityCalendarPresented = false
        selectedTab = .home
    }

    // MARK: Daily check-in

    /// First open of a day: ask how the user feels – once a day, never over a workout, an intro
    /// or another sheet. Dismissing it is fine; the Heute box keeps the entry point.
    func promptCheckInIfNeeded(now: Date = .now) {
        guard !suppressesCheckIn, let session, session.needsCheckIn(now: now), !isWorkoutPresented, sportSession == nil,
              tabIntro == nil, !isProfilePresented, !isEntryPresented, !isStartWorkoutPresented, !isCheckInPresented, startPermission == nil else { return }
        let key = "checkin.prompted.\(session.user.id.uuidString).\(DailyCheckIn.dayKey(now))"
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        isCheckInPresented = true
    }

    // MARK: Tab intros

    func showIntroIfNeeded(for tab: AppTab) {
        guard !suppressesIntros, tabIntro == nil, !defaults.bool(forKey: TabIntro.seenKey(tab)),
              let intro = TabIntro.intro(for: tab) else { return }
        tabIntro = intro
    }

    func finishIntro() {
        if let tab = tabIntro?.tab { defaults.set(true, forKey: TabIntro.seenKey(tab)) }
        tabIntro = nil
    }

    // MARK: Privacy

    /// Records the consent (version + time) on this device.
    func acceptPrivacy(now: Date = .now) {
        defaults.set(PrivacyPolicy.version, forKey: Self.privacyVersionKey)
        defaults.set(now, forKey: Self.privacyDateKey)
        hasAcceptedPrivacy = true
    }

    var privacyAcceptedAt: Date? { defaults.object(forKey: Self.privacyDateKey) as? Date }

    /// The logo animation plays only on the very first launch (screenshots always replay it).
    var hasSeenIntroAnimation: Bool { !replaysIntroAnimation && defaults.bool(forKey: Self.introAnimationKey) }
    @ObservationIgnored private var replaysIntroAnimation = false

    func markIntroAnimationSeen() {
        guard !replaysIntroAnimation else { return }
        defaults.set(true, forKey: Self.introAnimationKey)
    }

    // MARK: Onboarding

    /// Stores the answers; they're applied as soon as an account is active.
    func finishOnboarding(_ draft: OnboardingDraft) {
        draft.save(to: defaults)
        defaults.set(true, forKey: Self.onboardingCompletedKey)
        hasCompletedOnboarding = true
        applyPendingOnboarding()
    }

    /// Keeps the answers without leaving the onboarding: an account that starts next
    /// (Apple, Google, e-mail) applies them; failing sign-ins don't jump to the login screen.
    func stashOnboarding(_ draft: OnboardingDraft) {
        draft.save(to: defaults)
    }

    /// Back from the sign-in screen to the onboarding.
    func restartOnboarding() {
        defaults.set(false, forKey: Self.onboardingCompletedKey)
        hasCompletedOnboarding = false
        wantsSignIn = false
    }

    /// Replay from the profile: applies the new answers to the current account.
    func applyReplayedOnboarding(_ draft: OnboardingDraft) {
        session?.applyReplayedAnswers(draft)
        isOnboardingReplayPresented = false
    }

    private func applyPendingOnboarding() {
        guard let session, let draft = OnboardingDraft.load(from: defaults) else { return }
        session.applyOnboarding(draft)
        OnboardingDraft.clear(from: defaults)
    }

    private func activate(_ user: AuthUser) {
        let session = SessionServices(
            user: user,
            context: container.mainContext,
            supabase: supabase,
            configuration: configuration,
            analytics: analytics,
            liveActivity: liveActivity,
            widgetPublisher: widgetPublisher,
            health: health
        )
        phase = .signedIn(session)
        photos.adoptPending(for: user.id)
        if !hasCompletedOnboarding {
            // Signed in without onboarding (returning user): don't force it again.
            defaults.set(true, forKey: Self.onboardingCompletedKey)
            hasCompletedOnboarding = true
        }
        applyPendingOnboarding()
        isWorkoutPresented = session.workout.isActive
        Task { await session.sync.syncNow() }
    }

    #if DEBUG
    /// `-uiPreview workout-listening|workout-camera|workout-consent|workout-proposal|workout-notfound`: the exercise block's change states
    /// (`workout-next` scrolls to "Nächste Übung", `workout-switch` opens the alternatives).
    static func previewChangePhase(for exercise: ExerciseDefinition) -> ExerciseChangeFlow.Phase? {
        switch UserDefaults.standard.string(forKey: "uiPreview") {
        case "workout-listening": return .listening
        case "workout-camera": return .camera
        case "workout-consent": return .photoConsent
        case "workout-proposal":
            guard let target = ExerciseLibrary.exercise(named: "Machine Chest Press") else { return nil }
            return .proposal(ExerciseChangeProposal(exercise: target, weight: 50, reps: 10, setup: "Life Fitness · Sitz 4", source: .label))
        case "workout-notfound":
            return .notFound("Die Maschine kenne ich noch nicht. Sprich ein, was du machst – das Foto bleibt dabei.")
        default: return nil
        }
    }

    private func applyPreview(_ screen: String) {
        if screen.hasPrefix("onboarding") {
            hasCompletedOnboarding = false
            onboardingPreviewStage = screen.split(separator: "-").dropFirst().first.map(String.init)
            phase = .signedOut
            return
        }
        activate(localAuth.startDemo())
        // A workout left over from a `-uiPreview workout` run would cover every other screen.
        if !screen.hasPrefix("workout"), let workout = session?.workout {
            for _ in 0..<10 {
                if !workout.isActive { workout.restoreActiveWorkout() }
                guard workout.isActive else { break }
                workout.discardWorkout()
            }
            isWorkoutPresented = false
        }
        switch screen {
        case "plan": selectedTab = .plan
        case "permission-live", "permission-notifications":
            startPermission = screen == "permission-live" ? .liveActivity : .notifications
        case "plan-why":
            selectedTab = .plan
            opensPlanExplanation = true
        case "understand": selectedTab = .understand
        case let name where name.hasPrefix("article-"):
            selectedTab = .understand
            articlePreview = String(name.dropFirst("article-".count))
        case let name where name.hasPrefix("understand-"):
            let parts = name.split(separator: "-").dropFirst().map(String.init)
            let names = parts.filter { $0 != "edit" }
            bodyMapPreview = (names.first, names.dropFirst().first, parts.contains("edit"))
            selectedTab = .understand
        case "progress": selectedTab = .progress
        case "profile": isProfilePresented = true
        case let name where name.hasPrefix("profile-"):
            profilePreviewPage = String(name.dropFirst("profile-".count))
            isProfilePresented = true
        case "week": isWeekProgressPresented = true
        case "checkin": isCheckInPresented = true
        case "home-day":
            if let session {
                session.saveCheckIn(feeling: .strong, food: .onTrack)
                session.setManualSleep(7.5)
            }
            scrollsToDayCard = true
        case "calendar": isActivityCalendarPresented = true
        case "intro-plan": selectedTab = .plan; tabIntro = TabIntro.intro(for: .plan)
        case "intro-understand": selectedTab = .understand; tabIntro = TabIntro.intro(for: .understand)
        case "intro-progress": selectedTab = .progress; tabIntro = TabIntro.intro(for: .progress)
        case "week-adjust", "week-adjust-preview", "plan-adapted":
            selectedTab = .plan
            preparePlanScenario(applyHoliday: screen == "plan-adapted", scrolls: screen == "week-adjust-preview")
        case "workout": startTodaysWorkout()
        case "workout-advance":
            // The planned sets of the first exercise done → the workout has moved on by itself.
            startTodaysWorkout()
            if let workout = session?.workout, let entry = workout.currentEntry {
                for _ in 0..<entry.plannedSets where workout.currentEntryId == entry.id { workout.completeSet() }
            }
        case let name where name.hasPrefix("workout-"): startTodaysWorkout()
        case "entry":
            entryPreviewText = "Bankdrücken 3 mal 10 mit 80, dann Latzug 3 mal 12 mit 55 und Seitheben 3 Sätze 12 Wiederholungen 10 kg"
            isEntryPresented = true
        case "plan-sports", "plan-setup", "sport-session":
            selectedTab = .plan
            let plan = prepareSportPlan()
            if screen == "plan-setup" { opensPlanSetup = true }
            if screen == "sport-session" {
                sportSession = plan?.days.first { $0.workout.title == "Intervall-Lauf" }?.workout
                    ?? plan?.days.first { $0.workout.isSession }?.workout
            }
        default: selectedTab = .home
        }
    }

    /// Hyrox first, strength second: 4 days with SkiErg, sled and wall balls in the gym.
    @discardableResult
    private func prepareSportPlan() -> TrainingPlan? {
        guard let session else { return nil }
        session.updateProfile { $0.endurance = EnduranceBenchmarks(fiveKSeconds: 1_470, maxPushUps: 30) }
        return session.createPlan(from: PlanRequest(
            location: .gym, equipment: AvailableEquipment.typicalGym.union([.skiErg, .sled, .medicineBall]),
            weekdays: [1, 2, 4, 6], sessionMinutes: 60, experience: session.profile.experience ?? .oneToThreeYears,
            goal: session.profile.goalPhase, subGoals: [.endurance], disciplines: [.hyrox, .running, .strength],
            easyPaceSecondsPerKm: EnduranceBenchmarks(fiveKSeconds: 1_470).easyPaceSecondsPerKm
        ), replacing: session.plans.currentPlan())
    }

    /// Arnold split 3× gym with upper-body focus + strength – then "Urlaub: 2× Gym, sonst Calisthenics".
    private func preparePlanScenario(applyHoliday: Bool, scrolls: Bool) {
        guard let session else { return }
        let current = session.plans.currentPlan()
        session.updateProfile { $0.subGoals = [.upperBody, .strength] }
        var plan = session.createPlan(from: PlanRequest(
            name: "Arnold-Split", location: .gym, equipment: TrainingLocation.gym.defaultEquipment, weekdays: [1, 3, 5],
            sessionMinutes: 60, experience: session.profile.experience ?? .oneToThreeYears, goal: session.profile.goalPhase,
            subGoals: [.upperBody, .strength], split: .arnold
        ), replacing: current)
        plan.setOverride(nil, forWeekOf: .now)
        plan = session.plans.save(plan)
        guard applyHoliday else {
            weekAdjustPreview = ("Nächste Woche Urlaub: nur 2× ins Gym, sonst Calisthenics. Im Park gibt es eine Klimmzugstange.", scrolls)
            return
        }
        let text = "Urlaub: nur 2× ins Gym, sonst Calisthenics. Im Park gibt es eine Klimmzugstange."
        let wish = WeekWishParser.parse(text)
        let editable = session.editableWeekdays(weekOf: .now)
        let request = session.weekRequest(plan: plan, weekOf: .now, availability: wish.availability(planWeekdays: plan.weekdays, editable: editable),
                                          bodyweightEquipment: wish.equipment, sessionMinutes: plan.sessionMinutes)
        session.saveWeek(request, result: session.adaptWeek(request), weekOf: .now, reason: wish.reason)
    }
    #endif

    // MARK: Routing

    func handle(url: URL) {
        guard url.scheme == SharedConfiguration.urlScheme else { return }
        switch url.host {
        case "workout", "start":
            if session?.workout.isActive == true {
                isWorkoutPresented = true
            } else {
                startTodaysWorkout()
            }
        case "checkin":
            selectedTab = .home
            if session?.checkIn() == nil, session?.workout.isActive != true { isCheckInPresented = true }
        case "today":
            selectedTab = .home
        case "progress":
            selectedTab = .progress
        case "article":
            selectedTab = .understand
            articlePreview = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "slug" }?.value
        default:
            break
        }
    }

    /// "LOS": today's planned workout (on a rest day the next one, like the LOS button),
    /// started in one step with everything pre-filled. Without a plan: the focus picker.
    func startTodaysWorkout() {
        guard let session else { return }
        if session.workout.isActive {
            isWorkoutPresented = true
            return
        }
        let today = TrainingPlan.weekday(of: .now)
        if let plan = session.plans.currentPlan()?.forWeek(of: .now),
           let day = plan.day(for: today) ?? plan.days.first(where: { $0.weekday > today }) ?? plan.days.first {
            start(day.workout)
        } else {
            isStartWorkoutPresented = true
        }
    }

    func start(_ workout: PlannedWorkout) {
        guard let session else { return }
        if !session.workout.isActive, !suppressesCheckIn, !UserDefaults.standard.bool(forKey: Self.askedStartPermissionsKey) {
            pendingStart = workout
            startPermission = .liveActivity
            return
        }
        if workout.isSession && !session.workout.isActive {
            sportSession = workout
            return
        }
        if !session.workout.isActive { session.workout.startWorkout(planned: workout) }
        isWorkoutPresented = true
    }

    /// One answer in the two-step question; after the second the workout starts either way.
    func answerStartPermission(_ yes: Bool) {
        switch startPermission {
        case .liveActivity:
            UserDefaults.standard.set(yes, forKey: LiveActivityController.enabledKey)
            startPermission = .notifications
        case .notifications:
            UserDefaults.standard.set(true, forKey: Self.askedStartPermissionsKey)
            startPermission = nil
            Task {
                if yes, let session {
                    _ = await session.notifications.enable()
                    session.rescheduleNotifications()
                }
                // After the iOS alert (if any) is gone: start what the user tapped.
                if let workout = pendingStart {
                    pendingStart = nil
                    start(workout)
                }
            }
        case nil:
            break
        }
    }

    func handleQuickAction(_ action: WorkoutQuickAction) async {
        await launchTask?.value
        guard let session else { return }
        if !session.workout.isActive { session.workout.restoreActiveWorkout() }
        if action == .openWorkout {
            if session.workout.isActive { isWorkoutPresented = true } else { startTodaysWorkout() }
            return
        }
        session.workout.handle(action)
    }

    func sceneBecameActive() {
        guard let session else { return }
        if !session.workout.isActive { session.workout.restoreActiveWorkout() }
        session.sync.scheduleSync(after: .milliseconds(300))
        session.rescheduleNotifications()
    }

    /// Leaving the app: plan the reminders from the final state of the day.
    func sceneWentToBackground() {
        session?.rescheduleNotifications()
    }
}

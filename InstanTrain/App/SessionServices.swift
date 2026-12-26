import Foundation
import Observation
import SwiftData
import Supabase
import InstanTrainKit

/// Everything that belongs to one signed-in user. Created on sign-in, dropped on sign-out,
/// so no data or state of another account can leak into the UI.
@MainActor
@Observable
final class SessionServices {
    let user: AuthUser
    let store: LocalStore
    let workoutRepository: LocalWorkoutRepository
    let profiles: ProfileRepository
    let plans: PlanRepository
    let workout: WorkoutService
    let sync: SyncEngine
    let articles: ArticleStore
    /// Photos of exercises / machines – on this device only.
    let exercisePhotos: ExercisePhotoStore
    @ObservationIgnored let gemini: GeminiService
    @ObservationIgnored let health: HealthDataService
    @ObservationIgnored let analytics: ProductAnalytics
    @ObservationIgnored let notifications: NotificationScheduler

    private(set) var profile: UserProfile
    @ObservationIgnored let defaults: UserDefaults
    /// Bumped when a first step (article, muscle) is marked done.
    var firstStepsRevision = 0

    init(
        user: AuthUser,
        context: ModelContext,
        supabase: SupabaseClient?,
        configuration: AppConfiguration,
        analytics: ProductAnalytics,
        liveActivity: LiveActivityControlling,
        widgetPublisher: WidgetSnapshotPublishing,
        health: HealthDataService,
        defaults: UserDefaults = .standard
    ) {
        let cloud = supabase != nil && !user.isLocalOnly
        let store = LocalStore(context: context, userId: user.id, isSyncEnabled: cloud)
        if user.hasSampleData {
            DemoDataSeeder.seedIfNeeded(store: store, defaults: defaults)
        }

        let profiles = ProfileRepository(store: store)
        profiles.ensureProfile(email: user.email)
        let repository = LocalWorkoutRepository(store: store)

        self.user = user
        self.store = store
        self.workoutRepository = repository
        self.profiles = profiles
        self.plans = PlanRepository(store: store)
        self.articles = ArticleStore(client: supabase)
        self.notifications = NotificationScheduler(defaults: defaults)
        self.exercisePhotos = ExercisePhotoStore(userId: user.id)
        self.analytics = analytics
        self.health = health
        self.profile = profiles.profile()
        self.defaults = defaults
        self.sync = SyncEngine(store: store, remote: cloud ? supabase.map { SupabaseSyncClient(client: $0) } : nil, defaults: defaults)
        if cloud, let supabase {
            self.gemini = SupabaseGeminiService(client: supabase, functionName: configuration.geminiFunctionName, analytics: analytics)
        } else {
            self.gemini = UnavailableGeminiService()
        }
        self.workout = WorkoutService(
            repository: repository,
            analytics: analytics,
            liveActivity: liveActivity,
            widgetPublisher: widgetPublisher
        )
        workout.unit = profile.units
        workout.profileInputs = { [weak self] in self?.strengthInputs ?? StrengthProfileInputs() }
        workout.goalPhase = { [weak self] in self?.profile.goalPhase ?? .maintenance }
        workout.weeklyGoal = { [weak self] in max(1, self?.plans.currentPlan()?.days(forWeekOf: .now).count ?? 3) }
        workout.refreshStrengthProfile()

        store.onLocalChange = { [weak self] in self?.sync.scheduleSync() }
        sync.onRemoteChanges = { [weak self] in self?.refreshAfterRemoteChanges() }
    }

    var weightDisplay: WeightDisplay { WeightDisplay(unit: profile.units) }

    var latestBodyWeight: Double? {
        profiles.bodyWeights().max { $0.measuredAt < $1.measuredAt }?.weightKg
    }

    var strengthInputs: StrengthProfileInputs {
        StrengthProfileInputs(
            benchmarks: profile.strengthBenchmarks ?? [],
            endurance: profile.endurance,
            bodyWeight: latestBodyWeight,
            sex: profile.sex,
            experience: profile.experience,
            age: profile.age()
        )
    }

    var bioAgeStore: BioAgeStore { BioAgeStore(userId: user.id, defaults: defaults) }

    func updateProfile(_ change: (inout UserProfile) -> Void) {
        var updated = profile
        change(&updated)
        profile = profiles.save(updated)
        workout.unit = profile.units
        workout.refreshStrengthProfile()
    }

    // MARK: Daily check-in, streak and regeneration

    /// Today's (or any day's) check-in.
    func checkIn(on day: Date = .now) -> DailyCheckIn? {
        let _ = store.revision
        return store.value(DailyCheckIn.self, id: DailyCheckIn.id(userId: user.id, day: DailyCheckIn.dayKey(day)))
    }

    /// The first open of a day asks how the user feels – never during a workout.
    func needsCheckIn(now: Date = .now) -> Bool { checkIn(on: now) == nil && !workout.isActive }

    /// Saves the check-in (one row per day; a second answer updates it). Local first, synced.
    @discardableResult
    func saveCheckIn(feeling: Feeling, food: FoodStatus? = nil, on day: Date = .now) -> DailyCheckIn {
        var entry = checkIn(on: day) ?? DailyCheckIn(userId: user.id, day: day, feeling: feeling)
        entry.feeling = feeling
        if let food { entry.food = food }
        return store.save(entry)
    }

    /// "Essen heute" from the Heute box (a check-in must exist; otherwise it is created as "normal").
    @discardableResult
    func saveFood(_ food: FoodStatus, on day: Date = .now) -> DailyCheckIn {
        var entry = checkIn(on: day) ?? DailyCheckIn(userId: user.id, day: day, feeling: .normal)
        entry.food = food
        return store.save(entry)
    }

    /// Days in a row that counted: planned training fully logged (or "krank"), free days with the
    /// check-in. An open today doesn't break it.
    func dailyStreak(now: Date = .now) -> Streak {
        let data = streakData()
        return DailyStreak.streak(today: now) { data.day($0) }
    }

    /// How today stands for the streak (planned? trained fully? checked in?).
    func streakDay(_ day: Date = .now) -> DailyStreak.Day { streakData().day(day) }

    /// Read once per data change – the streak badge, Heute and the calendar ask many times per render.
    @ObservationIgnored private var streakCache: (revision: Int, data: StreakData)?

    private func streakData() -> StreakData {
        let revision = store.revision
        if let streakCache, streakCache.revision == revision { return streakCache.data }
        let data = buildStreakData()
        streakCache = (revision, data)
        return data
    }

    private func buildStreakData() -> StreakData {
        let calendar = Calendar.current
        return StreakData(
            calendar: calendar,
            plan: plans.currentPlan(),
            sessions: Dictionary(grouping: workoutRepository.completedWorkouts()) { calendar.startOfDay(for: $0.startedAt) },
            activities: Dictionary(grouping: workoutRepository.sportActivities()) { calendar.startOfDay(for: $0.startedAt) },
            checkIns: Dictionary(store.all(DailyCheckIn.self).compactMap { item in item.date(calendar: calendar).map { ($0, item) } },
                                 uniquingKeysWith: { first, _ in first }),
            entries: Dictionary(grouping: workoutRepository.allEntries(), by: \.workoutId),
            sets: Dictionary(grouping: workoutRepository.allSets().filter(\.completed), by: \.workoutExerciseId)
        )
    }

    /// Everything the streak needs, read once (a long streak would otherwise fetch per day).
    struct StreakData {
        let calendar: Calendar
        let plan: TrainingPlan?
        let sessions: [Date: [WorkoutSession]]
        let activities: [Date: [SportActivity]]
        let checkIns: [Date: DailyCheckIn]
        let entries: [UUID: [WorkoutExerciseEntry]]
        let sets: [UUID: [SetLog]]

        func day(_ date: Date) -> DailyStreak.Day {
            let start = calendar.startOfDay(for: date)
            let planned = plan?.day(on: start, calendar: calendar)?.workout
            let daySessions = sessions[start] ?? []
            let dayActivities = activities[start] ?? []
            var full = false
            if let planned {
                if planned.isSession {
                    full = dayActivities.contains { ($0.blocksCompleted ?? 0) >= ($0.blocksPlanned ?? 0) }
                } else {
                    let logged = daySessions.flatMap { entries[$0.id] ?? [] }.map { entry in
                        TrainingCompletion.Logged(exerciseId: entry.resolvedExerciseId, sourceExerciseId: entry.sourceExerciseId,
                                                  sets: sets[entry.id]?.count ?? 0)
                    }
                    full = TrainingCompletion.isComplete(planned: planned, logged: logged)
                }
            }
            return DailyStreak.Day(planned: planned != nil, trainedFully: full,
                                   trainedAny: !daySessions.isEmpty || !dayActivities.isEmpty,
                                   feeling: checkIns[start]?.feeling)
        }
    }

    /// Sleep typed by hand when Apple Health has none (hours, this device only – like Health data).
    func manualSleep(on day: Date = .now) -> Double? {
        let _ = store.revision
        let value = defaults.double(forKey: manualSleepKey(day))
        return value > 0 ? value : nil
    }

    func setManualSleep(_ hours: Double?, on day: Date = .now) {
        if let hours, hours > 0 { defaults.set(min(hours, 16), forKey: manualSleepKey(day)) } else { defaults.removeObject(forKey: manualSleepKey(day)) }
        firstStepsRevision += 1
    }

    private func manualSleepKey(_ day: Date) -> String { "sleep.manual.\(user.id.uuidString).\(DailyCheckIn.dayKey(day))" }

    /// Hard sets in the last 48 hours (for the regeneration hint).
    func hardSetsLast48h(now: Date = .now) -> Int {
        let since = now.addingTimeInterval(-48 * 3600)
        return workoutRepository.allSets().filter { $0.completed && $0.performedAt >= since }.count
    }

    /// "Kraftentwicklung" in the Heute bar: change of the trained families over the last 4 weeks.
    func strengthTrend(now: Date = .now) -> Double? {
        let inputs = strengthInputs
        return StrengthTrend.change(library: workout.catalog.all, performances: workout.history, benchmarks: inputs.benchmarks,
                                    endurance: inputs.endurance, bodyWeight: inputs.bodyWeight, sex: inputs.sex,
                                    experience: inputs.experience, age: inputs.age, now: now)
    }

    // MARK: Adapted weeks (holiday, travel, little time) – the goals stay

    /// Weekdays of the week of `date` that already have a finished workout.
    func trainedWeekdays(weekOf date: Date = .now) -> Set<Int> {
        let calendar = Calendar.current
        let start = TrainingPlan.weekStart(of: date, calendar: calendar)
        guard let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
        let dates = workoutRepository.completedWorkouts().map(\.startedAt)
            + workoutRepository.sportActivities().filter { $0.deletedAt == nil }.map(\.startedAt)
        return Set(dates.filter { $0 >= start && $0 < end }.map { TrainingPlan.weekday(of: $0, calendar: calendar) })
    }

    /// Days that can still be changed: from today on (this week), or the whole week ahead.
    func editableWeekdays(weekOf date: Date, now: Date = .now) -> [Int] {
        let calendar = Calendar.current
        guard calendar.isDate(TrainingPlan.weekStart(of: date), inSameDayAs: TrainingPlan.weekStart(of: now)) else { return Array(1...7) }
        let today = TrainingPlan.weekday(of: now, calendar: calendar)
        let trained = trainedWeekdays(weekOf: now)
        return (today...7).filter { !trained.contains($0) }
    }

    /// The goals that decide the priorities of an adapted week (plan + profile, never changed).
    func weekGoals(for plan: TrainingPlan) -> [SubGoal] {
        var goals = plan.subGoals
        for goal in profile.subGoals ?? [] where !goals.contains(goal) { goals.append(goal) }
        return goals
    }

    func weekRequest(plan: TrainingPlan, weekOf date: Date, availability: [DayAvailability],
                     bodyweightEquipment: Set<AvailableEquipment>, sessionMinutes: Int, now: Date = .now) -> WeekPlanner.Request {
        let thisWeek = Calendar.current.isDate(TrainingPlan.weekStart(of: date), inSameDayAs: TrainingPlan.weekStart(of: now))
        return WeekPlanner.Request(
            plan: plan, availability: availability, bodyweightEquipment: bodyweightEquipment, sessionMinutes: sessionMinutes,
            experience: profile.experience ?? .underOneYear, goal: profile.goalPhase, subGoals: weekGoals(for: plan),
            injuries: profile.injuries ?? [], completedWeekdays: thisWeek ? trainedWeekdays(weekOf: now) : []
        )
    }

    func adaptWeek(_ request: WeekPlanner.Request) -> WeekPlanner.Result {
        WeekPlanner.adapt(request, library: workout.catalog.all, usage: workout.usage)
    }

    /// Saves the adapted week on the plan (synced with it).
    @discardableResult
    func saveWeek(_ request: WeekPlanner.Request, result: WeekPlanner.Result, weekOf date: Date, reason: WeekReason?,
                  now: Date = .now) -> TrainingPlan {
        var plan = request.plan
        let week = WeekPlanner.week(request, result: result, weekOf: date, reason: reason, now: now)
        plan.setOverride(week, forWeekOf: date, now: now)
        analytics.track(.planAdapted, ["reason": reason?.rawValue ?? "none"])
        return plans.save(plan)
    }

    /// Back to the normal plan for that week.
    func resetWeek(of plan: TrainingPlan, weekOf date: Date, now: Date = .now) {
        var plan = plan
        plan.setOverride(nil, forWeekOf: date, now: now)
        plans.save(plan)
    }

    func logBodyWeight(_ kg: Double) {
        profiles.logBodyWeight(kg)
        workout.refreshStrengthProfile()
    }

    /// Applies the onboarding answers once: profile, body weight, first plan, bio-age answers.
    @discardableResult
    func applyOnboarding(_ draft: OnboardingDraft, now: Date = .now) -> TrainingPlan {
        updateProfile { profile in
            if !draft.name.trimmingCharacters(in: .whitespaces).isEmpty { profile.displayName = draft.name.trimmingCharacters(in: .whitespaces) }
            profile.birthYear = draft.birthYear
            profile.sex = draft.sex
            profile.heightCm = draft.heightCm
            profile.units = draft.units
            profile.experience = draft.experience
            if profile.goalPhase != draft.goal || profile.goalPhaseStartedAt == nil {
                profile.goalPhase = draft.goal
                profile.goalPhaseStartedAt = now
            }
            profile.goalEndDate = Calendar.current.date(byAdding: .weekOfYear, value: draft.programWeeks, to: now)
            profile.injuries = draft.injuries
            profile.subGoals = draft.subGoals
            profile.strengthBenchmarks = draft.benchmarks
            profile.endurance = draft.endurance.isEmpty ? nil : draft.endurance
            profile.disciplines = draft.sports
            if let target = draft.targetWeightKg { profile.targetWeightKg = target }
            profile.onboardingCompletedAt = now
        }
        if let weight = draft.weightKg, abs((latestBodyWeight ?? 0) - weight) > 0.05 {
            logBodyWeight(weight)
        }
        if let answers = draft.bioAge { bioAgeStore.save(answers) }
        for exercise in draft.customExercises ?? [] { profiles.saveCustomExercise(exercise) }
        if !(draft.customExercises ?? []).isEmpty { workout.reloadHistory() }
        let plan: TrainingPlan
        if let days = draft.customPlanDays, CustomPlanBuilder.isComplete(days) {
            // Self-built in the onboarding: saved exactly as chosen.
            plan = plans.save(CustomPlanBuilder.plan(name: draft.customPlanName ?? "", userId: user.id, location: draft.location,
                                                     equipment: draft.equipment, sessionMinutes: draft.sessionMinutes, days: days,
                                                     library: workout.catalog.all, now: now))
            if profile.disciplines != draft.sports { updateProfile { $0.disciplines = draft.sports } }
        } else {
            plan = createPlan(from: draft.planRequest, now: now)
        }
        analytics.track(.workoutStarted, ["mode": "onboarding_plan"])
        return plan
    }

    /// "Fragen neu beantworten" in the profile: the answers update the profile; the current plan keeps its
    /// id, sports, adapted weeks and name. A self-built plan is never regenerated – only a generated one
    /// is rebuilt from the new answers.
    func applyReplayedAnswers(_ draft: OnboardingDraft, now: Date = .now) {
        let current = plans.currentPlan()
        var answers = draft
        answers.disciplines = current?.sports ?? profile.disciplines ?? draft.disciplines
        answers.customPlanDays = nil
        answers.customExercises = nil
        updateProfile { profile in
            if !answers.name.trimmingCharacters(in: .whitespaces).isEmpty { profile.displayName = answers.name.trimmingCharacters(in: .whitespaces) }
            profile.birthYear = answers.birthYear
            profile.sex = answers.sex
            profile.heightCm = answers.heightCm
            profile.units = answers.units
            profile.experience = answers.experience
            if profile.goalPhase != answers.goal || profile.goalPhaseStartedAt == nil {
                profile.goalPhase = answers.goal
                profile.goalPhaseStartedAt = now
            }
            profile.injuries = answers.injuries
            profile.subGoals = answers.subGoals
            profile.strengthBenchmarks = answers.benchmarks
            profile.endurance = answers.endurance.isEmpty ? nil : answers.endurance
        }
        if let weight = answers.weightKg, abs((latestBodyWeight ?? 0) - weight) > 0.05 { logBodyWeight(weight) }
        if let bio = answers.bioAge { bioAgeStore.save(bio) }
        guard let current else {
            createPlan(from: answers.planRequest, now: now)
            return
        }
        if current.isSelfBuilt { return }
        var request = answers.planRequest
        request.name = current.name
        request.split = current.split ?? .automatic
        createPlan(from: request, replacing: current, now: now)
    }

    @discardableResult
    func createPlan(from request: PlanRequest, replacing existing: TrainingPlan? = nil, now: Date = .now) -> TrainingPlan {
        var plan = PlanGenerator.generate(request, userId: user.id, library: workout.catalog.all, usage: workout.usage, now: now)
        if let existing {
            // A new sport mix gets a fitting name ("Mein Laufplan"); otherwise the user's name stays.
            let name = existing.sports == plan.sports ? existing.name : plan.name
            plan = TrainingPlan(id: existing.id, userId: user.id, name: name, location: plan.location,
                                equipment: plan.equipment, sessionMinutes: plan.sessionMinutes, subGoals: plan.subGoals,
                                preferredExerciseIds: plan.preferredExerciseIds, days: plan.days, split: plan.split,
                                disciplines: plan.disciplines, weekOverrides: existing.weekOverrides, isActive: true,
                                startsOn: existing.startsOn, createdAt: existing.createdAt)
        }
        // The profile always knows what the user trains (one source for plan, onboarding and profile).
        if profile.disciplines != request.disciplines {
            updateProfile { $0.disciplines = request.disciplines }
        }
        return plans.save(plan)
    }

    /// The request that built `plan`, with other sports – days, time, place and goals stay.
    func request(for plan: TrainingPlan, sports: [TrainingDiscipline]? = nil) -> PlanRequest {
        let rests = Set(plan.days.flatMap { $0.workout.exercises.map(\.restSeconds) })
        let fixedRest = rests.count == 1 ? rests.first.flatMap { $0 }.flatMap { [60, 120, 180].contains($0) ? $0 : nil } : nil
        return PlanRequest(
            name: plan.name, location: plan.location, equipment: Set(plan.equipment), weekdays: plan.weekdays,
            sessionMinutes: plan.sessionMinutes, experience: profile.experience ?? .underOneYear, goal: profile.goalPhase,
            subGoals: plan.subGoals, injuries: profile.injuries ?? [], preferredExerciseIds: plan.preferredExerciseIds,
            split: plan.split ?? .automatic, restSeconds: fixedRest, disciplines: sports ?? plan.sports,
            easyPaceSecondsPerKm: profile.endurance?.easyPaceSecondsPerKm
        )
    }

    /// Rebuilds the plan for other sports (from the profile) and keeps its id and adapted weeks.
    @discardableResult
    func rebuildPlan(_ plan: TrainingPlan, sports: [TrainingDiscipline]) -> TrainingPlan {
        var request = request(for: plan, sports: sports)
        request.name = PlanRequest(location: plan.location, equipment: [], weekdays: [], sessionMinutes: 60,
                                   experience: .new, goal: .maintenance, disciplines: sports).name
        return createPlan(from: request, replacing: plan)
    }

    private func refreshAfterRemoteChanges() {
        profile = profiles.profile()
        workout.unit = profile.units
        workout.reloadHistory()
        if !workout.isActive { workout.restoreActiveWorkout() }
    }

    // MARK: Notifications

    /// Everything `NotificationPlanner` needs, read from today's data.
    func notificationInput(now: Date = .now) -> NotificationPlanner.Input {
        let plan = plans.currentPlan()
        let calendar = Calendar.current
        let weekStart = TrainingPlan.weekStart(of: now, calendar: calendar)
        let thisWeek = workoutRepository.completedWorkouts().filter { $0.startedAt >= weekStart && $0.startedAt <= now }.count
        let goal = OnboardingGoal(subGoals: profile.subGoals ?? [])
        let article = NotificationPlanner.unreadArticle(articles.articles, read: notifications.readArticles, goal: goal)
        return NotificationPlanner.Input(
            now: now,
            plannedTitle: { day in plan?.forWeek(of: day).day(on: day)?.workout.title },
            today: streakDay(now),
            streak: dailyStreak(now: now),
            workoutsThisWeek: thisWeek,
            unreadArticle: article.map { (slug: $0.slug, title: $0.title) }
        )
    }

    func rescheduleNotifications() {
        notifications.scheduleSoon { [weak self] in self?.notificationInput() }
    }

}

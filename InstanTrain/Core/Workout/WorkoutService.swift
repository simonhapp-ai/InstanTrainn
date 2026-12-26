import Foundation
import Observation
import InstanTrainKit

/// The values prepared for the next set of an exercise.
struct SetDraft: Equatable, Sendable {
    enum Origin: String, Sendable {
        case progression, lastTime, conversion, profile, repeatPrevious, manual, empty
    }

    var weight: Double
    var reps: Int
    var rir: Int?
    var origin: Origin
}

/// Rewards shown after a workout. Derived, deterministic, never blocking.
struct WorkoutCelebration: Equatable, Sendable {
    struct Record: Equatable, Sendable {
        var exerciseName: String
        var record: PersonalRecord
    }

    var records: [Record]
    var milestone: Int?
    var weeklyStreak: Streak
    var sessionsThisWeek: Int
    var weeklyGoal: Int
    var volumeComparison: String?
}

/// An exercise whose planned sets are all done – shown once as a short line on the next exercise.
struct ExerciseFinish: Equatable, Sendable {
    var entryId: UUID
    var title: String
    var sets: Int
    var hadRecord: Bool
    /// Where the workout went on (nil = nothing open any more).
    var nextEntryId: UUID?
}

/// Single source of truth for the active workout.
///
/// SwiftUI, the Live Activity, the widget and App Intents all go through this
/// service. Every mutation is written to the local store synchronously first;
/// syncing happens later in the background.
@MainActor
@Observable
final class WorkoutService {
    // MARK: Dependencies
    @ObservationIgnored let repository: WorkoutRepository
    @ObservationIgnored private let analytics: ProductAnalytics
    @ObservationIgnored private let liveActivity: LiveActivityControlling
    @ObservationIgnored private let widgetPublisher: WidgetSnapshotPublishing
    @ObservationIgnored private let clock: () -> Date
    /// Profile values (benchmarks, body weight …) for the strength profile.
    @ObservationIgnored var profileInputs: () -> StrengthProfileInputs
    /// Bulk · Maingain · Cut – decides when the weight goes up.
    @ObservationIgnored var goalPhase: () -> GoalPhase = { .maintenance }

    // MARK: State
    var unit: WeightUnit = .kg {
        didSet { if oldValue != unit { publish() } }
    }
    private(set) var session: WorkoutSession?
    private(set) var entries: [WorkoutExerciseEntry] = []
    private(set) var setsByEntry: [UUID: [SetLog]] = [:]
    private(set) var currentEntryId: UUID?
    private(set) var drafts: [UUID: SetDraft] = [:]
    /// Why the first draft of an entry looks the way it does (own history vs. estimate).
    private(set) var startingSuggestions: [UUID: StartingSuggestion] = [:]
    private(set) var catalog = ExerciseCatalog()
    private(set) var history: [ExercisePerformance] = []
    /// What the app knows about the user's general strength and endurance.
    private(set) var strengthProfile: StrengthProfile = StrengthProfileBuilder.build(
        performances: [], benchmarks: [], endurance: nil, bodyWeight: nil, sex: nil, experience: nil
    )
    private(set) var lastSummary: WorkoutSummary?
    /// Rewards for the finished workout (PRs, milestone, streak) – shown in the summary.
    private(set) var lastCelebration: WorkoutCelebration?
    /// Personal records set in the running workout, per entry (newest last).
    private(set) var records: [UUID: [PersonalRecord]] = [:]
    /// The set that just set a record – drives the short inline PR animation.
    private(set) var latestRecordSetId: UUID?
    /// The exercise whose planned sets were just finished (and where the workout went on) – a short
    /// "geschafft" line on the next exercise, never a pop-up.
    private(set) var lastFinish: ExerciseFinish?
    /// Exercises whose first set was already calibrated in this workout.
    private(set) var calibratedEntries: Set<UUID> = []
    /// Planned workout the current session was started from, if any.
    private(set) var plannedWorkout: PlannedWorkout?
    private var conversionPreferences: [ConversionPreference] = []
    /// A rest started by hand (lock screen "Pause") – newer than the last set wins.
    private(set) var manualRestStart: Date?

    init(
        repository: WorkoutRepository,
        analytics: ProductAnalytics,
        liveActivity: LiveActivityControlling,
        widgetPublisher: WidgetSnapshotPublishing,
        profileInputs: @escaping () -> StrengthProfileInputs = { StrengthProfileInputs() },
        clock: @escaping () -> Date = { .now }
    ) {
        self.repository = repository
        self.analytics = analytics
        self.liveActivity = liveActivity
        self.widgetPublisher = widgetPublisher
        self.profileInputs = profileInputs
        self.clock = clock
        reloadHistory()
        restoreActiveWorkout()
    }

    // MARK: Derived state

    var isActive: Bool { session?.isActive == true }
    var weightDisplay: WeightDisplay { WeightDisplay(unit: unit) }

    var currentEntry: WorkoutExerciseEntry? {
        guard let currentEntryId else { return nil }
        return entries.first { $0.id == currentEntryId }
    }

    var currentExercise: ExerciseDefinition? { currentEntry.flatMap(exercise(for:)) }

    func exercise(for entry: WorkoutExerciseEntry) -> ExerciseDefinition? {
        catalog.exercise(id: entry.resolvedExerciseId)
    }

    func completedSets(for entryId: UUID) -> [SetLog] {
        (setsByEntry[entryId] ?? []).sorted { $0.setNumber < $1.setNumber }
    }

    var totalCompletedSets: Int { setsByEntry.values.reduce(0) { $0 + $1.count } }

    func lastPerformance(for exerciseId: UUID) -> ExercisePerformance? {
        HistoryEngine.lastPerformance(for: exerciseId, in: history, excludingWorkout: session?.id)
    }

    func bestRecentSet(for exerciseId: UUID) -> LoggedSet? {
        HistoryEngine.bestRecentSet(for: exerciseId, in: history, excludingWorkout: session?.id)
    }

    func progression(for exercise: ExerciseDefinition) -> ProgressionSuggestion? {
        guard let last = lastPerformance(for: exercise.id) else { return nil }
        return ProgressionEngine.suggestNextWeight(lastSets: last.sets, exercise: exercise,
                                                   repRange: plannedRepRange(for: exercise.id))
    }

    /// The rep range of the running plan day for an exercise (nil outside a plan).
    func plannedRepRange(for exerciseId: UUID) -> ClosedRange<Int>? {
        guard let planned = plannedWorkout?.exercises.first(where: { $0.exerciseId == exerciseId }),
              planned.repMin > 0, planned.repMax >= planned.repMin else { return nil }
        return planned.repMin...planned.repMax
    }

    /// Rest after a set: what the plan sets for the exercise, else heavy compounds longer,
    /// isolation and core shorter.
    func restSeconds(for exercise: ExerciseDefinition) -> Int {
        if let planned = plannedWorkout?.exercises.first(where: { $0.exerciseId == exercise.id })?.restSeconds, planned > 0 {
            return planned
        }
        return RestTimer.recommendedSeconds(for: exercise)
    }

    func draft(for entryId: UUID) -> SetDraft? { drafts[entryId] }

    var usage: [UUID: ExerciseUsage] {
        HistoryEngine.usageStats(history.filter { $0.workoutId != session?.id })
    }

    /// Personalised, deterministic suggestions for the current focus.
    func suggestedExercises(limit: Int = 12) -> [ExerciseDefinition] {
        let focus = session?.focus ?? .free
        let inWorkout = Set(entries.map(\.resolvedExerciseId))
        return Array(RecommendationEngine.rankExercises(
            for: focus, library: catalog.all, usage: usage, excluding: inWorkout, now: clock()
        ).prefix(limit))
    }

    var nextSuggestedExercise: ExerciseDefinition? { suggestedExercises(limit: 1).first }

    func alternatives(for exercise: ExerciseDefinition) -> [ExerciseDefinition] {
        RecommendationEngine.alternatives(for: exercise, library: catalog.all, usage: usage)
    }

    /// Preview of what switching to `target` would suggest – without changing anything.
    func startingSuggestion(forSwitchTo target: ExerciseDefinition) -> StartingSuggestion {
        let source = currentExercise
        return ConversionEngine.suggestStart(
            for: target,
            switchingFrom: source,
            sourceSet: source.flatMap(sourceSetForConversion),
            targetLastPerformance: lastPerformance(for: target.id),
            rules: catalog.rules,
            personal: source.flatMap { personalPreference(source: $0.id, target: target.id) },
            profile: strengthProfile
        )
    }

    /// Suggested start for an exercise outside a switch (plan preview, picker):
    /// own history first, otherwise the strength profile.
    func suggestedStart(for exercise: ExerciseDefinition, reps: Int? = nil) -> StartingSuggestion {
        if let last = lastPerformance(for: exercise.id) {
            return ConversionEngine.suggestStart(for: exercise, switchingFrom: nil, sourceSet: nil,
                                                 targetLastPerformance: last, rules: [], profile: nil)
        }
        var target = exercise
        if let reps { target.targetReps = reps }
        return ConversionEngine.profileStart(for: target, profile: strengthProfile)
            ?? StartingSuggestion(weight: nil, reps: nil, basis: .none)
    }

    func canComplete(entryId: UUID) -> Bool {
        guard let draft = drafts[entryId], let entry = entries.first(where: { $0.id == entryId }),
              let exercise = exercise(for: entry) else { return false }
        guard draft.reps > 0 else { return false }
        let needsWeight = exercise.unitType == .weightReps && [.total, .perHand].contains(exercise.loadType)
        return needsWeight ? draft.weight > 0 : true
    }

    // MARK: Sport sessions (running, endurance, Hyrox, mobility, athletics)

    /// Bumped on every logged session so views that list them refresh.
    private(set) var sportRevision = 0

    /// Saves a finished session – local first, synced via the outbox like every set.
    @discardableResult
    func logSportActivity(_ activity: SportActivity) -> SportActivity {
        var activity = activity
        activity.updatedAt = clock()
        let saved = repository.save(activity)
        sportRevision += 1
        analytics.track(.workoutCompleted, ["focus": WorkoutFocus.sport(activity.discipline).rawValue])
        return saved
    }

    func deleteSportActivity(_ activity: SportActivity) {
        repository.delete(activity)
        sportRevision += 1
    }

    /// Finished sessions, newest first.
    func sportActivities() -> [SportActivity] {
        _ = sportRevision
        return repository.sportActivities().filter { $0.deletedAt == nil }.sorted { $0.startedAt > $1.startedAt }
    }

    /// The last session that followed this planned workout (shown as "Letztes Mal").
    func lastSportActivity(for workout: PlannedWorkout) -> SportActivity? {
        sportActivities().first { $0.plannedWorkoutId == workout.id }
            ?? sportActivities().first { $0.discipline == workout.sport && $0.title == workout.title }
    }

    // MARK: Loading

    func reloadHistory() {
        catalog = ExerciseCatalog(custom: repository.customExercises().map(\.definition))
        history = repository.allPerformances()
        conversionPreferences = repository.conversionPreferences()
        refreshStrengthProfile()
    }

    /// Recomputes the strength profile (after new sets, benchmarks or body weight).
    func refreshStrengthProfile() {
        let inputs = profileInputs()
        strengthProfile = StrengthProfileBuilder.build(
            library: catalog.all, performances: history, benchmarks: inputs.benchmarks, endurance: inputs.endurance,
            bodyWeight: inputs.bodyWeight, sex: inputs.sex, experience: inputs.experience, age: inputs.age, now: clock()
        )
    }

    func restoreActiveWorkout() {
        guard let active = repository.activeWorkout() else {
            clearState()
            return
        }
        session = active
        entries = repository.entries(for: active.id)
        let sets = repository.sets(entryIds: entries.map(\.id)).filter(\.completed)
        setsByEntry = Dictionary(grouping: sets, by: \.workoutExerciseId)
        for entry in entries where drafts[entry.id] == nil {
            let initial = initialDraft(for: entry)
            drafts[entry.id] = initial.draft
            if let suggestion = initial.suggestion { startingSuggestions[entry.id] = suggestion }
        }
        if currentEntryId == nil || !entries.contains(where: { $0.id == currentEntryId }) {
            currentEntryId = entries.last?.id
        }
        publish()
    }

    // MARK: Workout lifecycle

    @discardableResult
    func startWorkout(focus: WorkoutFocus) -> WorkoutSession {
        if let session, session.isActive { return session }
        let now = clock()
        let new = repository.save(WorkoutSession(userId: repository.userId, startedAt: now, focus: focus))
        clearState()
        plannedWorkout = nil
        session = new
        lastSummary = nil
        analytics.track(.workoutStarted, ["focus": focus.rawValue])
        publish()
        return new
    }

    func pause() {
        guard var session, session.isActive, session.pausedAt == nil else { return }
        session.pausedAt = clock()
        self.session = repository.save(session)
        publish()
    }

    func resume() {
        guard var session, let pausedAt = session.pausedAt else { return }
        session.pausedSeconds += Int(clock().timeIntervalSince(pausedAt))
        session.pausedAt = nil
        self.session = repository.save(session)
        publish()
    }

    var isPaused: Bool { session?.pausedAt != nil }

    /// Finishes the workout. Returns nil if nothing was logged (use `discardWorkout`).
    @discardableResult
    func finishWorkout() -> WorkoutSummary? {
        guard var session, session.isActive, totalCompletedSets > 0 else { return nil }
        let now = clock()
        let finishedRecords = entries.flatMap { entry -> [(String, PersonalRecord)] in
            guard let exercise = exercise(for: entry), let best = records[entry.id]?.last else { return [] }
            return [(exercise.title, best)]
        }
        let previousWorkoutCount = repository.completedWorkouts().count
        if let pausedAt = session.pausedAt {
            session.pausedSeconds += Int(now.timeIntervalSince(pausedAt))
            session.pausedAt = nil
        }
        session.endedAt = now
        session.durationSeconds = Int(session.elapsed(at: now))
        session = repository.save(session)

        // Drop empty exercises so history stays clean (soft delete, nothing is lost).
        for entry in entries where (setsByEntry[entry.id] ?? []).isEmpty {
            repository.delete(entry)
        }

        reloadHistory()
        let performed: [(exercise: ExerciseDefinition, performance: ExercisePerformance)] = entries.compactMap { entry in
            guard let exercise = exercise(for: entry) else { return nil }
            let sets = completedSets(for: entry.id).map(\.asLoggedSet)
            return (exercise, ExercisePerformance(workoutId: session.id, workoutExerciseId: entry.id,
                                                  exerciseId: exercise.id, date: session.startedAt, sets: sets))
        }
        let summary = WorkoutSummaryBuilder.build(session: session, performed: performed, history: history,
                                                  unit: unit, now: now)
        analytics.track(.workoutCompleted, ["focus": session.focus.rawValue, "count": "\(summary.setCount)"])
        liveActivity.end(finalState: activityState())
        let workoutDates = repository.completedWorkouts().map(\.startedAt)
        lastCelebration = WorkoutCelebration(
            records: finishedRecords.map { WorkoutCelebration.Record(exerciseName: $0.0, record: $0.1) },
            milestone: Milestones.workoutMilestone(previous: previousWorkoutCount, current: workoutDates.count),
            weeklyStreak: StreakCalculator.weeklyStreak(sessionDates: workoutDates, weeklyGoal: weeklyGoal(), now: now),
            sessionsThisWeek: workoutDates.filter { $0 >= StreakCalculator.weekStart(of: now) }.count,
            weeklyGoal: weeklyGoal(),
            volumeComparison: VolumeComparison.text(forKilograms: summary.volume)
        )
        clearState()
        lastSummary = summary
        widgetPublisher.publish(.inactive)
        return summary
    }

    func discardWorkout() {
        guard let session else { return }
        for entry in entries {
            for set in setsByEntry[entry.id] ?? [] { repository.delete(set) }
            repository.delete(entry)
        }
        repository.delete(session)
        liveActivity.end(finalState: nil)
        clearState()
        widgetPublisher.publish(.inactive)
    }

    func dismissSummary() {
        lastSummary = nil
        lastCelebration = nil
    }

    /// Planned sessions per week (from the plan the app knows about, at least 1).
    @ObservationIgnored var weeklyGoal: () -> Int = { 3 }

    // MARK: Exercises

    /// Starts a workout from a plan day: all planned exercises are added in order with
    /// their sets, and every first set is prepared from history or the strength profile.
    @discardableResult
    func startWorkout(planned: PlannedWorkout) -> WorkoutSession {
        if let session, session.isActive { return session }
        let session = startWorkout(focus: planned.focus)
        plannedWorkout = planned
        for item in planned.exercises {
            guard let exercise = catalog.exercise(id: item.exerciseId) else { continue }
            addExercise(exercise, planned: item)
        }
        if let first = entries.first { currentEntryId = first.id }
        publish()
        return session
    }

    @discardableResult
    func addExercise(_ exercise: ExerciseDefinition, planned: PlannedExercise? = nil) -> WorkoutExerciseEntry? {
        guard let session, session.isActive else { return nil }
        if let existing = entries.first(where: { $0.resolvedExerciseId == exercise.id }) {
            currentEntryId = existing.id
            publish()
            return existing
        }
        let last = lastPerformance(for: exercise.id)
        let entry = repository.save(WorkoutExerciseEntry(
            userId: repository.userId,
            workoutId: session.id,
            exercise: exercise,
            position: (entries.map(\.position).max() ?? -1) + 1,
            plannedSets: planned?.sets ?? max(last?.sets.count ?? 3, 1),
            createdAt: clock()
        ))
        entries.append(entry)
        let initial = initialDraft(for: entry, planned: planned)
        drafts[entry.id] = initial.draft
        if let suggestion = initial.suggestion { startingSuggestions[entry.id] = suggestion }
        currentEntryId = entry.id
        analytics.track(.exerciseSelected, ["exercise": exercise.name, "origin": last == nil ? "new" : "history"])
        publish()
        return entry
    }

    func select(entryId: UUID) {
        guard entries.contains(where: { $0.id == entryId }) else { return }
        currentEntryId = entryId
        publish()
    }

    /// Removes an exercise from the workout (soft delete, including its sets).
    func removeEntry(_ entryId: UUID) {
        guard let entry = entries.first(where: { $0.id == entryId }) else { return }
        for set in setsByEntry[entryId] ?? [] { repository.delete(set) }
        repository.delete(entry)
        entries.removeAll { $0.id == entryId }
        setsByEntry[entryId] = nil
        drafts[entryId] = nil
        startingSuggestions[entryId] = nil
        if currentEntryId == entryId { currentEntryId = entries.last?.id }
        publish()
    }

    /// Applies an accepted change ("Änderung einsprechen" / "Maschine fotografieren"): switches the
    /// exercise like "Wechseln" and takes over the weight/reps that were said – nothing invented.
    @discardableResult
    func applyChange(_ proposal: ExerciseChangeProposal) -> WorkoutExerciseEntry? {
        guard let entry = switchExercise(to: proposal.exercise) else { return nil }
        if let weight = proposal.weight, proposal.exercise.usesWeight { setWeight(weight) }
        if let reps = proposal.reps { setReps(reps) }
        return entry
    }

    /// Today's goal for the next set of an entry: the same set of the last workout plus one step
    /// (nil without history – then the start is an estimate and labelled as such).
    func setGoal(for entry: WorkoutExerciseEntry) -> SetGoal? {
        guard let exercise = exercise(for: entry) else { return nil }
        let done = completedSets(for: entry.id)
        // Few sets to failure: after today's top set the back-off follows from it (about −10 %).
        if isToFailure(exercise.id), let top = done.first {
            return SetGoalEngine.backOff(after: LoggedSet(setNumber: 1, weight: top.weight, reps: top.reps),
                                         exercise: exercise, setNumber: done.count + 1)
        }
        guard let last = lastPerformance(for: exercise.id) else { return nil }
        return SetGoalEngine.goal(setNumber: done.count + 1, lastSets: last.sets,
                                  bestRecent: bestRecentSet(for: exercise.id), exercise: exercise,
                                  repRange: plannedRepRange(for: exercise.id), phase: goalPhase())
    }

    /// The plan marks this exercise as "top set to failure + back-off".
    func isToFailure(_ exerciseId: UUID) -> Bool {
        plannedWorkout?.exercises.first(where: { $0.exerciseId == exerciseId })?.isToFailure == true
    }

    /// Puts the goal into the current set (one tap on the goal row).
    func applyGoal(_ goal: SetGoal) {
        setWeight(goal.weight)
        setReps(goal.reps)
    }

    /// The next exercise of this workout that still has open sets (after the current one first).
    var nextOpenEntry: WorkoutExerciseEntry? {
        guard let current = currentEntry else { return nil }
        let open = entries.filter { $0.id != current.id && completedSets(for: $0.id).count < $0.plannedSets }
        return open.first { $0.position > current.position } ?? open.first
    }

    /// Switches the current exercise. Own history of the target wins; otherwise
    /// the starting weight is estimated and clearly marked as such.
    @discardableResult
    func switchExercise(to target: ExerciseDefinition) -> WorkoutExerciseEntry? {
        guard let session, session.isActive else { return nil }
        guard let current = currentEntry, let source = exercise(for: current) else { return addExercise(target) }
        guard source.id != target.id else { return current }
        if let existing = entries.first(where: { $0.resolvedExerciseId == target.id }) {
            currentEntryId = existing.id
            publish()
            return existing
        }

        let suggestion = startingSuggestion(forSwitchTo: target)
        let factor = suggestion.conversionFactor

        // An untouched exercise is replaced; one with logged sets stays in the workout.
        let replacesCurrent = (setsByEntry[current.id] ?? []).isEmpty
        let position = replacesCurrent ? current.position : (entries.map(\.position).max() ?? -1) + 1
        if replacesCurrent {
            repository.delete(current)
            entries.removeAll { $0.id == current.id }
            drafts[current.id] = nil
            startingSuggestions[current.id] = nil
        }

        let entry = repository.save(WorkoutExerciseEntry(
            userId: repository.userId,
            workoutId: session.id,
            exercise: target,
            position: position,
            sourceExerciseId: source.id,
            conversionUsed: suggestion.isEstimate,
            conversionFactor: factor?.value,
            plannedSets: max(lastPerformance(for: target.id)?.sets.count ?? current.plannedSets, 1),
            createdAt: clock()
        ))
        entries.append(entry)
        entries.sort { $0.position < $1.position }
        startingSuggestions[entry.id] = suggestion
        let origin: SetDraft.Origin = switch suggestion.basis {
        case .conversion: .conversion
        case .strengthProfile: .profile
        case .ownHistory: .progression
        case .none: .empty
        }
        drafts[entry.id] = SetDraft(weight: suggestion.weight ?? 0, reps: suggestion.reps ?? target.targetReps, origin: origin)
        currentEntryId = entry.id

        analytics.track(.exerciseSwitched, ["exercise": target.name, "source": source.name])
        if suggestion.isEstimate {
            analytics.track(.conversionUsed, ["exercise": target.name, "source": source.name])
        }
        publish()
        return entry
    }

    /// Goes to the next exercise with open sets (then simply the next one), or adds the top suggestion.
    func advanceToNextExercise() {
        if let next = nextOpenEntry ?? currentEntry.flatMap({ current in entries.first { $0.position > current.position } }) {
            select(entryId: next.id)
        } else if let suggestion = nextSuggestedExercise {
            addExercise(suggestion)
        }
    }

    func addPlannedSet() {
        guard var entry = currentEntry else { return }
        entry.plannedSets += 1
        updateEntry(repository.save(entry))
    }

    func removePlannedSet() {
        guard var entry = currentEntry else { return }
        let done = completedSets(for: entry.id).count
        entry.plannedSets = max(max(done, 1), entry.plannedSets - 1)
        updateEntry(repository.save(entry))
    }

    // MARK: Draft editing

    func setWeight(_ kg: Double) {
        updateDraft { $0.weight = max(0, (kg * 1000).rounded() / 1000); $0.origin = .manual }
    }

    func setReps(_ reps: Int) {
        updateDraft { $0.reps = max(0, min(reps, 1000)); $0.origin = .manual }
    }

    func adjustWeight(steps: Int) {
        guard let exercise = currentExercise else { return }
        let step = weightDisplay.step(for: exercise)
        guard step > 0 else { return }
        updateDraft { draft in
            draft.weight = max(0, ((draft.weight + Double(steps) * step) * 1000).rounded() / 1000)
            draft.origin = .manual
        }
    }

    func adjustWeight(byKilograms delta: Double) {
        updateDraft { $0.weight = max(0, (($0.weight + delta) * 1000).rounded() / 1000); $0.origin = .manual }
    }

    func adjustReps(by delta: Int) {
        updateDraft { $0.reps = max(0, $0.reps + delta); $0.origin = .manual }
    }

    /// Fills the draft with the previous set (today) or the matching set from last time.
    func repeatLastSet() {
        guard let entry = currentEntry, let exercise = exercise(for: entry) else { return }
        let done = completedSets(for: entry.id)
        if let previous = done.last {
            updateDraft { $0 = SetDraft(weight: previous.weight, reps: previous.reps, rir: previous.rir, origin: .repeatPrevious) }
        } else if let last = lastPerformance(for: exercise.id) {
            let match = last.sets.first { $0.setNumber == done.count + 1 } ?? last.topSet
            if let match {
                updateDraft { $0 = SetDraft(weight: match.weight, reps: match.reps, origin: .lastTime) }
            }
        }
    }

    /// Parses quick input like "80 x 10" into the draft. Returns false if it couldn't be read.
    @discardableResult
    func applyQuickInput(_ text: String) -> Bool {
        guard let parsed = SetInputParser.parse(text) else { return false }
        let kg = (parsed.unit ?? unit).toKilograms(parsed.weight)
        updateDraft { $0 = SetDraft(weight: kg, reps: parsed.reps, rir: $0.rir, origin: .manual) }
        return true
    }

    // MARK: Logging

    /// Completes the current set. Local write only – returns immediately.
    @discardableResult
    func completeSet() -> SetLog? {
        guard let entry = currentEntry, let exercise = exercise(for: entry),
              let draft = drafts[entry.id], canComplete(entryId: entry.id) else { return nil }
        let done = completedSets(for: entry.id)
        // Only the planned sets – more only via "Satz dazu" (no drop sets for now).
        guard done.count < entry.plannedSets else { return nil }
        let now = clock()
        let log = repository.save(SetLog(
            userId: repository.userId,
            workoutExerciseId: entry.id,
            setNumber: done.count + 1,
            weight: draft.weight,
            reps: draft.reps,
            rir: draft.rir,
            completed: true,
            performedAt: now
        ))
        let earlier = history.filter { $0.exerciseId == exercise.id && $0.workoutId != session?.id }.flatMap(\.sets)
            + done.map(\.asLoggedSet)
        if let record = PersonalRecordDetector.record(for: log.asLoggedSet, exercise: exercise, previous: earlier) {
            records[entry.id, default: []].append(record)
            latestRecordSetId = log.id
            analytics.track(.personalRecord, ["exercise": exercise.name, "kind": record.kind.rawValue])
        }
        setsByEntry[entry.id, default: []].append(log)

        if done.isEmpty { learnFromConversion(entry: entry, target: exercise, chosenWeight: draft.weight) }

        var next = ProgressionEngine.nextSetDraft(after: log.asLoggedSet, exercise: exercise,
                                                  repRange: plannedRepRange(for: exercise.id))
        next.rir = nil
        drafts[entry.id] = SetDraft(weight: next.weight, reps: next.reps, origin: .repeatPrevious)
        // The last planned set: straight on to the next open exercise (the rest keeps running there).
        if done.count + 1 >= entry.plannedSets {
            let next = nextOpenEntry
            lastFinish = ExerciseFinish(entryId: entry.id, title: exercise.title, sets: done.count + 1,
                                        hadRecord: !(records[entry.id] ?? []).isEmpty, nextEntryId: next?.id)
            if let next { currentEntryId = next.id }
        } else {
            lastFinish = nil
        }
        analytics.track(.setCompleted, ["exercise": exercise.name])
        publish()
        return log
    }

    // MARK: Entering by hand or dictation

    /// Saves a finished training afterwards (yesterday's session, a training on paper). Local first,
    /// synced via the outbox; it counts for "Letztes Mal", curves and the strength profile.
    @discardableResult
    func logManualWorkout(_ items: [DictatedExercise], on date: Date, minutes: Int = 45) -> WorkoutSession? {
        let valid = items.filter { !$0.sets.isEmpty }
        guard !valid.isEmpty else { return nil }
        let start = Calendar.current.isDateInToday(date)
            ? min(clock(), date).addingTimeInterval(-Double(minutes) * 60)
            : (Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date)
        let end = start.addingTimeInterval(Double(minutes) * 60)
        let manual = repository.save(WorkoutSession(userId: repository.userId, startedAt: start, endedAt: end,
                                                    durationSeconds: minutes * 60, focus: .free, notes: "Nachgetragen"))
        for (position, item) in valid.enumerated() {
            let entry = repository.save(WorkoutExerciseEntry(userId: repository.userId, workoutId: manual.id, exercise: item.exercise,
                                                             position: position, plannedSets: item.sets.count, createdAt: start))
            for (index, set) in item.sets.enumerated() {
                repository.save(SetLog(userId: repository.userId, workoutExerciseId: entry.id, setNumber: index + 1,
                                       weight: set.weight ?? 0, reps: set.reps,
                                       performedAt: start.addingTimeInterval(TimeInterval(index * 120))))
            }
        }
        reloadHistory()
        analytics.track(.workoutCompleted, ["focus": WorkoutFocus.free.rawValue, "count": "\(valid.reduce(0) { $0 + $1.sets.count })", "mode": "manual"])
        return manual
    }

    /// Starts a workout with the dictated exercises: sets planned as said, the first set pre-filled
    /// with the dictated weight and reps (exercises without numbers get the usual suggestion).
    @discardableResult
    func startWorkout(dictated items: [DictatedExercise]) -> WorkoutSession? {
        guard !items.isEmpty else { return nil }
        if let session, session.isActive { return session }
        let planned = items.map { item -> PlannedExercise in
            let reps = item.sets.first?.reps ?? item.exercise.targetReps
            return PlannedExercise(exerciseId: item.exercise.id, sets: max(1, item.sets.count == 0 ? 3 : item.sets.count),
                                   repMin: reps, repMax: reps)
        }
        let started = startWorkout(planned: PlannedWorkout(title: "Eigenes Training", focus: .free, exercises: planned))
        for item in items {
            guard let entry = entries.first(where: { $0.resolvedExerciseId == item.exercise.id }), let first = item.sets.first else { continue }
            let weight = first.weight ?? drafts[entry.id]?.weight ?? 0
            drafts[entry.id] = SetDraft(weight: weight, reps: first.reps, origin: .manual)
        }
        if let first = entries.first { currentEntryId = first.id }
        publish()
        return started
    }

    /// Adds dictated exercises to the running workout (sets planned as said, first set pre-filled).
    func addDictated(_ items: [DictatedExercise]) {
        guard isActive else { return }
        for item in items {
            let reps = item.sets.first?.reps ?? item.exercise.targetReps
            let planned = PlannedExercise(exerciseId: item.exercise.id, sets: max(1, item.sets.isEmpty ? 3 : item.sets.count),
                                          repMin: reps, repMax: reps)
            guard let entry = addExercise(item.exercise, planned: planned), let first = item.sets.first else { continue }
            drafts[entry.id] = SetDraft(weight: first.weight ?? drafts[entry.id]?.weight ?? 0, reps: first.reps, origin: .manual)
        }
        publish()
    }

    // MARK: Calibration (new exercises)

    /// Reps left in the tank, as the three keys show them: 0 · 1–2 · 3+.
    enum Reserve: Int, CaseIterable, Sendable {
        case none = 0, some = 1, plenty = 4

        var title: String {
            switch self {
            case .none: "0"
            case .some: "1–2"
            case .plenty: "3+"
            }
        }
    }

    /// A new exercise (no own history) asks once after its first set how many reps were left –
    /// the estimate becomes a measurement right away.
    func needsCalibration(entryId: UUID) -> Bool {
        guard !calibratedEntries.contains(entryId), let entry = entries.first(where: { $0.id == entryId }),
              let exercise = exercise(for: entry), exercise.unitType == .weightReps,
              lastPerformance(for: exercise.id) == nil else { return false }
        let done = completedSets(for: entryId)
        return done.count == 1 && done[0].rir == nil && done[0].weight > 0
    }

    /// Stores the reserve on the first set and corrects the next set: weight × (reps + reserve)
    /// gives the real strength, the next set keeps ≈ 2 reps in reserve. Local write only.
    func calibrate(entryId: UUID, reserve: Reserve) {
        guard let entry = entries.first(where: { $0.id == entryId }), let exercise = exercise(for: entry),
              var first = completedSets(for: entryId).first else { return }
        calibratedEntries.insert(entryId)
        first.rir = reserve.rawValue
        first = repository.save(first)
        setsByEntry[entryId] = completedSets(for: entryId).map { $0.id == first.id ? first : $0 }
        let oneRepMax = WorkoutMath.estimatedOneRepMax(weight: first.weight,
                                                       reps: min(WorkoutMath.maxRepsForEstimate, first.reps + reserve.rawValue))
        let reps = drafts[entryId]?.reps ?? first.reps
        let next = WorkoutMath.weight(forOneRepMax: oneRepMax, reps: reps + 2)
        let weight = max(exercise.minimumLoad, WorkoutMath.roundDownToStep(next, step: exercise.weightStep))
        drafts[entryId] = SetDraft(weight: weight, reps: reps, origin: .profile)
        publish()
    }

    /// Removes a logged set (soft delete) and renumbers the remaining ones.
    func deleteSet(_ setId: UUID) {
        guard let entryId = setsByEntry.first(where: { $0.value.contains { $0.id == setId } })?.key,
              let set = setsByEntry[entryId]?.first(where: { $0.id == setId }) else { return }
        repository.delete(set)
        if latestRecordSetId == setId {
            latestRecordSetId = nil
            records[entryId]?.removeLast()
        }
        var remaining = completedSets(for: entryId).filter { $0.id != setId }
        for index in remaining.indices where remaining[index].setNumber != index + 1 {
            remaining[index].setNumber = index + 1
            remaining[index] = repository.save(remaining[index])
        }
        setsByEntry[entryId] = remaining
        publish()
    }

    func removeLastSet() {
        guard let entry = currentEntry, let last = completedSets(for: entry.id).last else { return }
        drafts[entry.id] = SetDraft(weight: last.weight, reps: last.reps, rir: last.rir, origin: .repeatPrevious)
        deleteSet(last.id)
    }

    // MARK: Quick actions (Live Activity, widget, App Intents)

    func handle(_ action: WorkoutQuickAction) {
        guard isActive else { return }
        switch action {
        case .completeSet:
            // Moves on by itself after the last planned set – the same as in the app.
            completeSet()
        case .startRest:
            startRest()
        case .skipSet:
            skipSet()
        case .adjustWeight(let steps):
            adjustWeight(steps: steps)
        case .adjustReps(let delta):
            adjustReps(by: delta)
        case .repeatLastSet:
            repeatLastSet()
        case .nextExercise:
            advanceToNextExercise()
        case .openWorkout:
            return
        }
        analytics.track(.liveActivityAction, ["action": "\(action)"])
    }

    // MARK: Live Activity / widget state

    func activityState() -> WorkoutActivityState? {
        guard let session else { return nil }
        let timerStart = session.startedAt.addingTimeInterval(TimeInterval(session.pausedSeconds))
        let pausedElapsed = session.pausedAt.map { _ in session.elapsed(at: clock()) } ?? 0
        guard let entry = currentEntry, let exercise = exercise(for: entry), let draft = drafts[entry.id] else {
            return WorkoutActivityState(
                exerciseName: "\(session.focus.displayName)-Training", setNumber: 0, plannedSets: 0,
                lastPerformance: "", weightText: "", unitSymbol: unit.symbol, reps: 0, repsLabel: "",
                timerStart: timerStart, isPaused: session.pausedAt != nil, pausedElapsed: pausedElapsed
            )
        }
        let done = completedSets(for: entry.id).count
        let last = lastPerformance(for: exercise.id)?.topSet.map { weightDisplay.set($0, exercise: exercise) } ?? ""
        let showsWeight = exercise.usesWeight && !(exercise.loadType == .bodyweight && draft.weight == 0)
        let rest = currentRest()
        // Left column of the lock screen: the same set of the last workout (set 2 with set 2).
        let compare: (label: String, text: String)
        if let previous = lastPerformance(for: exercise.id),
           let match = previous.sets.first(where: { $0.setNumber == done + 1 }) ?? previous.sets.last {
            compare = ("Letztes Mal", weightDisplay.set(match, exercise: exercise))
        } else if let earlier = completedSets(for: entry.id).last {
            compare = ("Satz \(earlier.setNumber) heute", weightDisplay.set(earlier.asLoggedSet, exercise: exercise))
        } else {
            compare = ("Start", draft.origin == .conversion ? "umgerechnet" : "geschätzt")
        }
        let isComplete = done >= entry.plannedSets
        return WorkoutActivityState(
            exerciseName: exercise.title,
            setNumber: isComplete ? entry.plannedSets : done + 1,
            plannedSets: max(entry.plannedSets, 1),
            lastPerformance: last,
            weightText: showsWeight ? weightDisplay.text(draft.weight) : "",
            unitSymbol: unit.symbol,
            reps: draft.reps,
            repsLabel: exercise.unitType == .duration ? "s" : "Wdh.",
            timerStart: timerStart,
            isPaused: session.pausedAt != nil,
            pausedElapsed: pausedElapsed,
            completedSets: totalCompletedSets,
            stepText: weightDisplay.stepLabel(for: exercise),
            restStartedAt: rest?.start,
            restSeconds: rest?.seconds,
            hint: isComplete ? "Alles geschafft" : progressionHint(for: exercise),
            plannedRestSeconds: restSeconds(for: exercise),
            compareLabel: compare.label,
            compareText: compare.text
        )
    }

    /// The rest after the latest set (or a rest started by hand), while it is still running.
    func currentRest(at date: Date? = nil) -> (start: Date, seconds: Int)? {
        let now = date ?? clock()
        let last = setsByEntry.values.flatMap({ $0 }).max(by: { $0.performedAt < $1.performedAt })
        let lastExercise = last.flatMap { set in entries.first { $0.id == set.workoutExerciseId } }.flatMap(exercise(for:))
        var start: Date
        var seconds: Int
        if let manual = manualRestStart, manual >= (last?.performedAt ?? .distantPast) {
            start = manual
            seconds = currentExercise.map(restSeconds(for:)) ?? 120
        } else if let last, let lastExercise {
            start = last.performedAt
            seconds = restSeconds(for: lastExercise)
        } else {
            return nil
        }
        guard now < start.addingTimeInterval(TimeInterval(seconds)) else { return nil }
        return (start, seconds)
    }

    /// Where the rest timer of the set block starts: the latest set of this workout – also on the next
    /// exercise after the automatic switch. Long after the rest (10 min) there is no rest any more.
    func restAnchor(at date: Date? = nil) -> (since: Date, seconds: Int)? {
        let now = date ?? clock()
        guard let last = setsByEntry.values.flatMap({ $0 }).max(by: { $0.performedAt < $1.performedAt }),
              let entry = entries.first(where: { $0.id == last.workoutExerciseId }),
              let exercise = exercise(for: entry) else { return nil }
        let seconds = restSeconds(for: exercise)
        guard now.timeIntervalSince(last.performedAt) < TimeInterval(seconds + 600) else { return nil }
        return (last.performedAt, seconds)
    }

    /// Starts the planned rest now (lock screen "Pause").
    func startRest() {
        manualRestStart = clock()
        publish()
    }

    /// Skips the current set without logging it; after the last planned set, the next exercise.
    func skipSet() {
        guard var entry = currentEntry else { return }
        let done = completedSets(for: entry.id).count
        if done + 1 < entry.plannedSets {
            removePlannedSet()
        } else {
            // The open last set is dropped; without any set the exercise stays open for later.
            if done > 0, entry.plannedSets != done {
                entry.plannedSets = done
                updateEntry(repository.save(entry))
            }
            if let next = nextOpenEntry { currentEntryId = next.id }
        }
        publish()
    }

    /// "+2,5 kg" or "+1 Wdh." compared to last time (nil without history).
    func progressionHint(for exercise: ExerciseDefinition) -> String? {
        guard let suggestion = progression(for: exercise) else { return nil }
        switch suggestion.reason {
        case .increaseWeight: return "+\(weightDisplay.text(abs(suggestion.weightChange))) \(unit.symbol)"
        case .addRep: return "+1 Wdh."
        case .reduceWeight: return "\(weightDisplay.text(suggestion.weight)) \(unit.symbol) – leichter"
        case .reduceAssistance: return "weniger Hilfe"
        case .addTime: return "+5 s"
        }
    }

    private func publish() {
        guard let session, session.isActive, let state = activityState() else {
            widgetPublisher.publish(.inactive)
            return
        }
        widgetPublisher.publish(WidgetWorkoutSnapshot(isActive: true, state: state, updatedAt: clock()))
        if currentEntry != nil {
            liveActivity.show(workoutId: session.id, focusName: session.focus.displayName, state: state)
        }
    }

    // MARK: Helpers

    /// First draft of an exercise: today's previous set → progression from last time →
    /// strength profile estimate → empty.
    private func initialDraft(for entry: WorkoutExerciseEntry, planned: PlannedExercise? = nil)
        -> (draft: SetDraft, suggestion: StartingSuggestion?) {
        guard let exercise = exercise(for: entry) else { return (SetDraft(weight: 0, reps: 10, origin: .empty), nil) }
        let done = completedSets(for: entry.id)
        let range = planned.map { $0.repMin...max($0.repMin, $0.repMax) } ?? plannedRepRange(for: exercise.id)
        if let previous = done.last {
            let next = ProgressionEngine.nextSetDraft(after: previous.asLoggedSet, exercise: exercise, repRange: range)
            return (SetDraft(weight: next.weight, reps: next.reps, origin: .repeatPrevious), nil)
        }
        if let last = lastPerformance(for: exercise.id) {
            if let suggestion = ProgressionEngine.suggestNextWeight(lastSets: last.sets, exercise: exercise, repRange: range) {
                return (SetDraft(weight: suggestion.weight, reps: suggestion.reps, origin: .progression), nil)
            }
            if let top = last.topSet {
                return (SetDraft(weight: top.weight, reps: top.reps, origin: .lastTime), nil)
            }
        }
        var target = exercise
        if let planned, exercise.unitType == .weightReps { target.targetReps = planned.repMax }
        if let suggestion = ConversionEngine.profileStart(for: target, profile: strengthProfile) {
            return (SetDraft(weight: suggestion.weight ?? 0, reps: suggestion.reps ?? target.targetReps, origin: .profile), suggestion)
        }
        return (SetDraft(weight: 0, reps: planned?.repMax ?? exercise.targetReps, origin: .empty), nil)
    }

    private func sourceSetForConversion(_ source: ExerciseDefinition) -> LoggedSet? {
        if let entry = currentEntry,
           let top = ExercisePerformance(workoutId: entry.workoutId, exerciseId: source.id, date: clock(),
                                         sets: completedSets(for: entry.id).map(\.asLoggedSet)).topSet {
            return top
        }
        return lastPerformance(for: source.id)?.topSet
    }

    private func personalPreference(source: UUID, target: UUID) -> ConversionPreference? {
        conversionPreferences.first { $0.sourceExercise == source && $0.targetExercise == target }
    }

    private func learnFromConversion(entry: WorkoutExerciseEntry, target: ExerciseDefinition, chosenWeight: Double) {
        guard entry.conversionUsed,
              let suggestion = startingSuggestions[entry.id],
              case .conversion(let sourceId, let sourceSet, _) = suggestion.basis,
              let source = catalog.exercise(id: sourceId),
              let observed = ConversionEngine.observedFactor(sourceSet: sourceSet, source: source,
                                                             chosenWeight: chosenWeight, target: target)
        else { return }
        if let suggested = suggestion.weight, abs(suggested - chosenWeight) > 0.01 {
            analytics.track(.conversionAdjusted, ["exercise": target.name, "source": source.name])
        }
        let updated = ConversionEngine.updatedPreference(
            existing: personalPreference(source: sourceId, target: target.id),
            userId: repository.userId, source: sourceId, target: target.id,
            observedFactor: observed, now: clock()
        )
        let saved = repository.save(updated)
        conversionPreferences.removeAll { $0.id == saved.id }
        conversionPreferences.append(saved)
    }

    private func updateDraft(_ change: (inout SetDraft) -> Void) {
        guard let entry = currentEntry else { return }
        var draft = drafts[entry.id] ?? initialDraft(for: entry).draft
        change(&draft)
        drafts[entry.id] = draft
        publish()
    }

    private func updateEntry(_ entry: WorkoutExerciseEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
        publish()
    }

    private func clearState() {
        session = nil
        plannedWorkout = nil
        entries = []
        records = [:]
        latestRecordSetId = nil
        lastFinish = nil
        setsByEntry = [:]
        currentEntryId = nil
        drafts = [:]
        startingSuggestions = [:]
        calibratedEntries = []
    }
}

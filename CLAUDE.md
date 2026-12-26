# InstanTrain – engineering rules

Product thesis: *You train. We remember everything.* The app must feel like a fast personal
training assistant, never like a database.

**MVP scope (since 2 Dec 2026):** flexible, simple training tracking with a clean structure and the
strength profile. **No calorie tracking in this app** – it becomes the sibling app **InstanTrack** (calorie tracker of the Instan series, later connected to InstanTrain).
The full version with the calorie tracker is archived (`Archiv/InstanTrack-mit-Ernaehrung`, git tag
`archiv/mit-ernaehrung`); the Supabase food tables stay but the app no longer shows them. Sleep, steps,
food and feeling only appear condensed in the "Dein Tag" box on Heute – never as their own feature.

## Non-negotiables

1. **Local first.** A set is saved to SwiftData before anything else. Never `await` the network
   before updating the UI. Sync happens via the outbox (`LocalStore` → `SyncEngine`).
2. **Single source of truth.** All workout mutations go through `WorkoutService`. SwiftUI, the
   Live Activity, the widget and App Intents (`Shared/Intents`, via `WorkoutIntentBridge`) must
   not duplicate workout logic.
3. **Core UX beats features.** Logging a set = 1–2 taps. Last performance is visible without
   navigation. No unnecessary modals, confirmations or spinners in the workout flow.
4. **Conversion is an estimate.** Own history of the target exercise always wins. Estimated
   values are labelled as such and always editable.
5. **No invented data.** Unknown nutrition values stay `nil`/"unknown". Gemini never produces
   nutrition values or training data; its output is validated before use.
6. **AI is optional.** Everything works without Gemini; deterministic rules decide the UI.
7. **The app knows your general strength and endurance.** `StrengthProfileBuilder` (InstanTrainKit)
   turns history, benchmarks and the experience level into a profile and applies it to every
   exercise. Priority for starting weights: own history → conversion from today's set → strength
   profile. Always show the source (aus deinem Training / aus deinen Angaben / geschätzt).
8. **UI language is German.** Exercise names via `ExerciseDefinition.title` (German `display_name`),
   never `.name` (stable English key) in views.
9. **Apple Health: only steps and sleep** for now (asked in onboarding). Ask before adding types.

## Security

* iOS app: Supabase URL + **publishable** key only (in `Config/Base.xcconfig` so Xcode builds `main` from
  git; `Config/Local.xcconfig`, git-ignored, may override).
  Never put `sb_secret_…`/service-role keys or `GEMINI_API_KEY` into Swift, Info.plist, the
  widget, logs or git. `.env` files are git-ignored; `SecurityScanTests` scans the repo.
* Every user table has RLS (`auth.uid() = user_id`) – add policies + RLS tests for new tables.
* HealthKit data stays on device: no upload, no analytics. Analytics properties are allow-listed.
* Logs: no passwords, tokens, e-mails, health/food/body values (`AppLog`, `privacy: .private`).

## Data & sync

* **This Supabase project is shared with InstanTrack** (sibling app, `../InstanTrack`): one Instan account for both
  apps (Apple client IDs and redirect URLs for `instantrain://` and `instantrack://`). InstanTrack's tables live in
  the schema **`track`** (exposed under Data API → Exposed schemas; `config.toml` lists it) and its migrations live
  **here** in `supabase/migrations/` – never in the InstanTrack repo (one migration history per project).
  `track.messages` is a delivery queue (the recipient's app fetches and deletes; photos in the private bucket
  `track-chat`). Groups (`track.groups`, `track.group_members`) are only reachable through RPCs; `track.send_to_group` writes one
  row per member. `track.photo_scans` only counts scans for the edge function `food-photo` (photo or spoken text; Gemma 4 on Cloudflare Workers AI,
  secrets `CLOUDFLARE_ACCOUNT_ID` + `CLOUDFLARE_AI_TOKEN`; photos are never stored or logged). Amounts are measured with `npm run eval:weighed` (30 weighed
  Nutrition5k plates in the git-ignored `food-eval/`): tune the prompt only on the `tune` half, judge it on `check`. `delete_my_account` removes the account in both apps. Unfetched messages go after 7 days by themselves: hourly pg_cron jobs (migration 21) delete the rows and call
  the edge function `track-cleanup` for the photos (token only in the vault). Migration 22: the Track Score (one point per message row with a photo, trigger) and profile pictures (`track.avatars`,
  ≤ 80 000 base64 characters, visible to friends and shared groups, never across a block). RLS tests: `supabase/tests/rls/track*.test.mjs`.

* Domain types in `InstanTrainKit` are also the Supabase row format (snake_case `CodingKeys`).
  Changing a field = change the type, the migration and the RLS tests together.
* Client generates UUIDs; uploads are idempotent upserts on `id`; deletes are soft (`deleted_at`).
* Payloads go through `SyncCoding.encodeRow`, which sends every column (cleared optionals as
  explicit `null` – PostgREST upserts only touch columns present). New row fields need
  `CodingKeys: CaseIterable` entries; `SupabaseRowTests` checks them against the migration.
* **Reads are cached per entity type** in `LocalStore` (decoded once, patched in place on writes); never bypass it
  with raw fetches in views. Dates go through `SyncCoding.format/parse` (hand-written – no `ISO8601DateFormatter` per
  row). `ResponsivenessTests` keep a year of history under one frame per render and a set under 50 ms.
* `updated_at` (client) decides last-write-wins; `synced_at` (server trigger) is the pull cursor.
* Schema changes only as new files in `supabase/migrations/` – never edit applied migrations,
  never create tables in the dashboard. Regenerate the seed with `npm run gen:seed` after editing
  `Resources/exercise_library.json` or `conversion_rules.json`.
* Edge Functions use `npm:@supabase/server@1` with `withSupabase({ auth: 'user' })` – see the
  `supabase-server` skill. No legacy anon/service-role keys.
* Gemini: model + fallback come from secrets (`GEMINI_MODEL`, `GEMINI_FALLBACK_MODEL`); quota
  errors (429) are never retried on the same model. Re-measure latency before changing defaults.
  The model guesses despite "nur Gesagtes": validators get the input and drop fields without evidence
  (`validateOnboardingResult` – evidence words per field, benchmark numbers must have been said).

## Code style

* Swift 6, app targets default to `MainActor` isolation; mark pure/network types `nonisolated`.
* Feature folders, small services behind protocols, dependency injection via `SessionServices`.
  No god objects, no third-party dependencies beyond `supabase-swift` without a strong reason.
* Pure logic goes into `InstanTrainKit` with XCTest coverage.
* UI: native SwiftUI, semantic colors, Dynamic Type, VoiceOver labels, ≥44 pt targets, spring
  animations only where they guide attention, respect Reduce Motion.
* **One coherent look (Duolingo/Yazio-like, see `DesignSystem.swift`):** brand orange from the logo
  + `Theme` tokens only, SF Rounded, flat colours (no gradients, no glow shadows), cards via
  `Card`/`cardSurface()` (2 pt outline), every control is a 3D key with a darker bottom edge:
  `.primary`, `.secondary`, `.success`, `.chunky(…)`, `.tile(selected:)`, `.chunkyCircle()`;
  progress via `ChunkyProgressBar`/`ProgressRing`. No ad-hoc button backgrounds. Animation curves come
  from `Theme.Motion` (`standard`, `focus`, `flip`, `step`), colours/radii from `Theme` – no local magic numbers.
* **Tasteful, non-blocking gamification.** Allowed: the daily streak (training or check-in), volume
  progress rings, subtle PR celebrations (short glow + haptic on a new best), milestone cards in
  the workout summary, the coach/mascot on resting/overview screens (Heute – never in the set logger). Forbidden: blocking popups during a workout, extra mandatory taps, cluttered
  screens. Streak/trend/PR logic is deterministic and lives in `InstanTrainKit`.

## Heute, check-in & streak

* Tab "Heute" (was Home): top bar streak (`StreakBadge` → `StreakCalendarView`; in toolbars via `StreakToolbarItem`
  – its own `.toolbarKey` capsule, never inside the iOS 26 glass pill), strength development
  (`StrengthTrendBadge`, `session.strengthTrend()` – 4-week change of trained families) and the profile; then
  "Hi …" + coach bubble, today's training with LOS, the strength summary and **"Dein Tag"** (`WellbeingCard`, after
  the user's mockup): the coach in today's feeling colour inside a ring of the five signals (feeling, food, weight,
  steps, sleep), the feeling big + "x/5 Signale", one bar per signal (missing = dashed), the `Recovery.level` capsule
  (tap = why), and a 2×2 grid of `DayTile`s (missing ones dashed with "+ Eintragen"/"+ Verbinden"). Sleep can be typed
  by hand when Health has none (`LogSleepView`, device only).
* Icons: colourful 3D `IconTile`s (soft tinted face, darker edge, SF Symbol "extruded" by a darker copy, small
  highlight – flat colours only, stronger edge/extrusion in dark mode) instead of plain glyphs; colours from `Theme`
  (`Theme.night` for sleep). Exercises use `ExerciseIcon` (figure by movement, colour by muscle group, equipment
  badge) unless the user has a photo. No generic/AI-looking icon sets. Rules: `docs/design-prinzipien.md`.
* **Daily check-in** (`DailyCheckInView`) on the first open of a day (`AppModel.promptCheckInIfNeeded`, never
  over a workout/intro/sheet, once per day): big colour slider with five levels (`Feeling`: krank dark red ·
  sehr schlapp orange-red · bisschen müde yellow · normal green · kraftvoll dark green, `Theme.feeling*`) and an
  optional food status (`FoodStatus`). Synced to `daily_checkins` (one row per user and day, id from user + day).
* **Daily streak** (`DailyStreak`, Kit): a planned training day counts once the training is fully logged
  (`TrainingCompletion`: every planned exercise – or the one switched to – with all planned sets); "krank" makes it
  a rest day; free days count with the check-in (or any training). Today open never breaks it.
* **While a workout runs, Heute *is* the workout** (`HomeView` shows `ActiveWorkoutView`, no full-screen cover;
  the tabs stay). `AppModel.isWorkoutPresented` only means "switch to Heute". Three blocks only
  (`ExerciseLogView`): **Übung** (`ExerciseFocusCard`: name, "wo" + setup, plain explanation, the comic
  `MuscleGroupGraphic` of the fine muscles the movement trains; keys Wechseln · Einsprechen · Fotografieren),
  **Satz** (`SetCard`: "Satz n von m" + dots, the same set last time, `SetGoal` "Neuer PR-Vorschlag"/"Ziel heute"
  – tap to take –, steppers with "Vorher", "Satz n abschließen", rest/calibration; extras in "…"), **Nächste Übung**
  (`NextExerciseCard`: next open entry, overview menu, "+ Übung", dictation).
* **Only the planned sets.** `WorkoutService.completeSet` refuses a set beyond `plannedSets`; after the last one the
  workout moves on to `nextOpenEntry` by itself (also from the lock screen), the next exercise shows "✓ X geschafft"
  (`lastFinish`) and the rest keeps running there (`restAnchor`). Nothing open → it stays, "Alles geschafft · Beenden"
  (no auto-added suggestion). One more set only explicitly via "…" → "Satz dazu". No drop sets for now.
* Wechseln shows the alternatives **in the block** as a grid that fills the width and grows downwards
  (`AlternativesGrid`, up to 8 + "Alle Übungen").
* **Nothing said may get lost**: `SpeechOnboardingService` uses Apple's dictation engine on iOS 26 (`DictationSession`), otherwise
  `SFSpeechRecognizer` + `TranscriptAssembler` (Kit; it restarts with an empty text after a pause). `AudioFeed` keeps the audio in
  between; always take the text from `await finish()`/`nextSegment()`, never from `transcript`. Same files as in InstanTrack – change both.
* **Microphone only stops by hand** (no silence timers anywhere); the whole transcript is evaluated, never a
  prefix (`GeminiParserRequest.maxInputLength` 4 000). English gym terms go to the recogniser as
  `contextualStrings` (`SpeechOnboardingService.vocabulary`).
* Voice/photo change (`ExerciseChangeFlow`): voice → one Gemini call `exercise_change` with the **whole text only**
  (never audio); the device matcher (`ExerciseChangeMatcher.fromSpeech`) is the offline/error fallback. No library
  match → the AI answers `NEW` + `new_exercise` (name, muscle, equipment) and the proposal creates the user's own
  exercise on "Übernehmen". Photo: device first (`MachineLabelReader` (Vision OCR) + `fromLabel`). Photo: "Fotografieren" turns the block into a live camera field
  (`MachinePhotoField` + `MachineCamera`, "Aus Fotos" fallback); the photo goes to Gemini (`machine_photo`) **only with
  consent** (`ExerciseChangeFlow.photoConsentKey`, asked once inside the block, toggle in Einstellungen →
  Maschinenfotos) and only prepared by `PhotoPrivacy` (faces pixelated + blurred, ≤ 1 024 px, JPEG ≤ 380 KB, no
  metadata); without consent only the read text. A photo answer never sets weight/reps, confidence < 0.5 is dropped.
  The key must come from the library. Always a proposal in the block, nothing changes before "Übernehmen"
  (`WorkoutService.applyChange`; said weight/reps win). Bump `PrivacyPolicy.version` when this changes (now 1.4).
  Exercise photos and setup notes ("Life Fitness · Sitz 4") live in `ExercisePhotoStore` – **on the device**, one per
  exercise, also shown in the plan.
* Food will later come from the nutrition app / other trackers via an API; until then only the check-in status.
* Colour rule: training = blue (`Theme.training`), brand orange for actions and the streak.

* **Notifications** are local only (`NotificationPlanner` in Kit → `NotificationScheduler`): check-in morning, training on
  plan days, streak only on an open free day, Sunday progress, one unread article a week. Rebuilt when the app becomes
  active/goes to the background so done things are never reminded; opt-in, one toggle per kind.
  The **first LOS** asks two in-app questions before the workout starts (`StartPermissionSheet`): Live Activity
  (`LiveActivityController.enabledKey`, off until yes), then notifications (the iOS alert follows a yes). Asked once.

## Plans & adapted weeks

* **Slim configuration.** One slider **Bulk · Maingain · Cut** (`GoalPhase`, `PhaseSlider`) replaces goal, sub-goals and
  phase – everyone wants to get stronger. Cut = least volume and keeps the weight (reps first), Maingain = middle (reps up
  to the top of the range, then weight), Bulk = most volume and raises the weight earliest (`MuscleVolume.weeklyTarget(for:phase:)`,
  `SetGoalEngine.goal(phase:)`). No wish weight in the onboarding.
* Sports offered: **Gym & Gewichte and Hyrox only** (`TrainingDiscipline.offered`); team sport and running as sports are
  gone (old values stay decodable). Calisthenics is a **place** (`TrainingLocation.park`: pull-up bar + dip bars), not a
  sport. Running, cardio machines and mobility stay **loggable exercises** (`MovementPattern.cardio`/`.mobility`, never
  counted as strength volume). Bring sports back only when users ask.
* **Training style** is a switch in the plan (`TrainingStyle`: Volumen · Wenige Sätze bis zum Versagen), never in the
  onboarding: `plan.applying(_:)`; failure style = warm-up, one top set to failure (squat/deadlift 1 RIR), one back-off
  ~10 % lighter (`SetGoalEngine.backOff`), 2 sets per exercise, half the weekly volume. The set logger shows one hint line.
* Plans can be generated or **self-built** (`PlanBuildMode`, in the onboarding after place and in the plan setup):
  `CustomPlanBuilder` (Kit) saves the days exactly as picked (`CustomPlanBuildStep` + `PlanExercisePicker`, works without
  an account; exercises created there live in `OnboardingDraft.customExercises` until the account exists).
* `PlanGenerator` (InstanTrainKit) builds the plan from goals, days, minutes, equipment, injuries and an optional
  `PlanSplit` (Arnold, PPL, upper/lower, full body; unsuitable splits fall back to the recommendation). Weight training
  only = the classic path; any other mix goes through `SportWeekBuilder` (days per sport by priority, no same family
  twice in a row, long run last; Hyrox = simulation + strength + runs) and `SportSessionBuilder` (blocks with time/
  distance, intensity and paces from the 5-km time). Session days have `PlannedWorkout.blocks` instead of exercises.
* Sessions are run in `SportSessionView` (timed blocks count down, intervals switch to recovery on their own) and saved
  as `SportActivity` (`sport_activities`, via `WorkoutService.logSportActivity`) – they count for calories, calendar
  and the week. Strength and calisthenics stay in `workout_sessions`. A table that is not live yet is skipped by the
  pull (PGRST205) and its rows wait in the outbox.
* `WeekPlanner` re-plans one week (holiday, travel, little time) into `TrainingPlan.weekOverrides`; the goals are never
  changed – they only set priorities. Free text is parsed on device by `WeekWishParser`. Read the plan for a date via
  `plan.forWeek(of:)` / `plan.day(on:)` (display only – always save the base plan).
* Live Activity: weight/reps ± and "Satz fertig" run as `LiveActivityIntent`s through `WorkoutIntentBridge`; the rest
  timer comes from `WorkoutActivityState.restStartedAt/restSeconds`, `staleDate` = end of rest shows "Bereit";
  "Ändern" deep-links to `instantrain://workout/edit`. Keep the lock-screen layout ≤ 160 pt.

## First run & sheets

* First run, in this order: `WelcomeView` (logo slams onto a blurred floor with shadow, dust ring, shake and a
  heavy haptic – only on the very first launch, later the end state; Reduce Motion fades) → "Bereit zum Loslegen" →
  privacy consent as a **system alert** (`PrivacyPolicy.version`; bump after a material change, fill in
  `PrivacyPolicy.controller` before release) → onboarding → profile photo → **account last** ("Sichere deinen
  Fortschritt": Apple, Google, e-mail or "Ohne Konto weiter"). The draft is stashed (`stashOnboarding`) before a
  sign-in so a failed sign-in never jumps to the login screen. No icon bullet lists on these screens.
* The voice onboarding is a guided conversation: `OnboardingQuestion` bundles (basics → goal → training → time &
  equipment → strength → endurance → limitations), each answer parsed with its question as context
  (`GuidedOnboarding`), live green field chips, the microphone runs the whole time (one recognition segment per
  question); only the arrow moves on (a quiet hint after 8 s of silence, never an automatic step). Typing fallback uses the same questions.
* Permissions are explained before iOS asks (microphone + speech before the voice onboarding, camera on the photo
  step). Photos always via `PhotosPicker` (no library permission). Profile photos stay on the device (`ProfilePhotoStore`).
* One-time tab intros: `TabIntro`; first steps: `FirstStep` + `.firstStepBadge(_:)` (derive "done" from data where possible).
* **Every sheet has a button on the right**: viewers get `.doneButton()` ("Fertig"), editors "Abbrechen" left + save right.

## Navigation (from the UI sketch)

Tabs: Heute · Plan · Verstehen · Fortschritt. Heute toolbar: streak + strength development (left), profile
(right). Settings live in the profile. The body map (`MuscleMapView` + `BodyMapShapes.swift`) is a native
2D vector athlete in SwiftUI (no SceneKit) with **21 fine muscles** (`DetailMuscle`: upper/mid/lower chest,
front/side/rear delts, traps, mid back, lats, lower back, forearms …) in **9 grid areas** (`BodyZone`).
Top bar "Gesamt | Oben | Unten"; swiping (or the button) turns the body; a tap on an area zooms in, the
figure slides aside and the area's muscles appear next to it; tapping one shows only that muscle (the others fade),
the chevron goes one level up, a tap beside the body goes back to the whole body. Colours = the strength profile
(no legend, no week colouring – the week's sets show in the muscle detail). Each fine muscle takes its strength from its own movement families.

## One strength source

* Input is always an exercise + a metric (benchmark, logged set) → `StrengthProfileBuilder` → every exercise.
  Every weighted exercise shows **two metrics** (`ExerciseStrength`): the 1RM as one number and the column
  **"8–12 Wdh. ≈ X kg"** (the 12-rep max on a real step – you manage 8–12 for sure); a known best set is shown
  as it is, its 1RM and 8–12 weight are added. Never below `ExerciseDefinition.minimumLoad` (empty bar, 2 kg
  dumbbell, one stack plate). A known lift moves related families strongly and distant ones a little
  (`affinity`, weighted with the experience prior); reps in reserve count as reps. `StrengthRealismTests`
  keep typical people in realistic gym numbers – extend them when touching standards.
* Rules follow current research (ACSM position stand 2026, Pelland 2024 volume, Robinson 2024 RIR, Nuzzo 2024
  reps-at-%1RM): weekly volume `MuscleVolume.weeklyTarget` ≤ 18, leg press reps scaled (`ExerciseDefinition.repScale`).
  `ScienceCheckTests` guard them; `PlanExplanation` (the "?" next to "Deine Woche") explains every plan with sources.
* New exercises calibrate themselves: after the first set the logger shows "0 · 1–2 · 3+ hätte ich noch
  geschafft" (`WorkoutService.calibrate`), stored as `rir` – no pop-up, optional.
* Building a training yourself: `TrainingEntryView` ("Eintragen", Home/Plan/Fortschritt) – dictated or picked,
  parsed on the device by `WorkoutDictation` (no AI), saved via `WorkoutService.logManualWorkout` or started via
  `startWorkout(dictated:)`.
* Lock screen compares **the same set of the last workout** (`compareLabel/compareText`: "Letztes Mal",
  "Satz 1 heute", "Start · geschätzt") → "Heute" with the step to beat it. Body map, bubbles, profile and start weights read the
  same `workout.strengthProfile` – never compute strength anywhere else.
* The voice/typed onboarding parses German number words (`GermanNumbers`) and every value is visible and
  editable on the question card (manual values win). `OnboardingStrengthTransferTests` guards that the
  onboarding preview equals the account.

## UI building blocks

* Screens are `ScrollView` + `CardSection`/`CardRow`, choices are `SegmentTiles`/`TileChoice`/`ChoiceChip`.
  Remaining `List`/`Form` screens use `.themedList()` until they are rebuilt.


Debug screenshots without tapping: launch with `-uiPreview home|plan|understand|progress|profile|week|checkin|calendar|workout|workout-next|workout-advance|workout-switch|workout-listening|workout-camera|workout-consent|workout-proposal|workout-notfound|onboarding|week-adjust|week-adjust-preview|plan-adapted|plan-sports|plan-setup|plan-why|permission-live|permission-notifications|article-<slug>|sport-session|welcome|login|intro-<plan|understand|progress>|entry|home-day`
(onboarding stages: `onboarding-tap|planmode|build|anchors|voice|voicedemo|confirm|final|photo|account`, `tap` starts on the sport step; body map: `understand[-<zone>[-<muscle>]]`, e.g. `understand-chest-upperChest`; profile pages: `profile-goal|personal|settings`).
After every UI change render the affected previews in light **and** dark mode and look at them.

## Verify after every change

```bash
cd Packages/InstanTrainKit && swift test
xcodebuild test -project InstanTrain.xcodeproj -scheme InstanTrain -destination 'platform=iOS Simulator,name=iPhone 17'
npm run test:rls && npm run test:functions
# against the real project (creates + deletes 2 temporary users), after schema/function changes:
npm run test:remote
```

Supabase CLI 3.x: run CLI commands in the user's terminal (login token is in the keychain);
`npx supabase db push --linked --yes`, `npx supabase functions deploy <name> --use-api --yes`.

## To-Do vor Release

Offen (Stand 7 Dec 2026) – erledigte Punkte hier streichen:

- [ ] `PrivacyPolicy.controller` ausfüllen (Verantwortlicher im Datenschutztext).
- [ ] App Store Connect: Datenschutz-URL und Support-URL eintragen.
- [ ] App Store Connect: Privacy-Labels nach `docs/app-store-privacy-labels.md` durchklicken.
- [ ] Build archivieren, hochladen und der Version zuordnen.
- [ ] `food_parse` aus der Edge Function `gemini-parser` entfernen (kein Ernährungs-Feature mehr).
- [ ] UI zum Löschen von Sporteinheiten (`deleteSportActivity`) und Körpergewicht (`deleteBodyWeight`).
- [ ] Sync-Pull vom Main Actor nehmen.
- [ ] Vorschauen nachholen: Schritt „Phase & Stil“ im Plan-Setup und Satz-Logger mit „bis Versagen“
      (eigene `-uiPreview`-Namen anlegen).
- [ ] **Übungen flexibler tauschen** – ohne den Plan neu zu konfigurieren.
- [ ] **Maschinenerkennung verbessern** – hinter einem BETA-Flag.
- [ ] **KI-Trainingsbewertung** (optional, deterministische Regeln bleiben die Basis – Non-negotiable 6).
- [ ] **Reihenfolge und Muskelversagen beachten** – Übungsreihenfolge und Sätze bis zum Versagen in
      Startgewichten, Zielen und Volumen berücksichtigen.

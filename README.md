# InstanTrain

**You train. We remember everything.**

InstanTrain is a native iOS workout tracker built around *training continuity*: open an
exercise and last time is already there – weights, reps and a sensible next step –
no matter which plan, gym, exercise or machine you use today. Logging a set is one tap,
switching exercises gives an honest estimated starting weight, and everything is stored
locally first and synced to Supabase in the background.

This is the first MVP draft. See [Known limitations](#known-limitations).

## What's in the MVP

The UI is German and follows the hand-drawn layout: **Heute · Plan · Verstehen · Fortschritt**,
profile button top right, daily streak and strength development top left.

**MVP focus:** flexible, simple training tracking and the strength profile. Calorie tracking was taken out
on 2 Dec 2026 and will become the sibling app **InstanTrack** (calorie tracker, later connected to InstanTrain); the complete version is archived in
`Archiv/InstanTrack-mit-Ernaehrung` (git tag `archiv/mit-ernaehrung`).

| Area | What works |
|---|---|
| **Strength & endurance profile** (core) | From a few benchmark lifts (or just the experience level) and your logged sets the app estimates your strength per movement family (bench, squat, hinge, rows, …) and applies it to **every** exercise – including ones you never did (e.g. bench 80×8 → incline dumbbell press ≈ 24 kg/hand × 10). Endurance from 5 km time / push-ups / pull-ups / plank (VO2max estimate, easy pace, rep targets). Sources are always shown (history / your input / estimated) |
| Onboarding | Choose: **a guided voice conversation** – question cards from basics (age, sex, height, weight) to goal, training history, time & equipment, lifts, endurance and limitations; the microphone records the whole time (on-device `SFSpeechRecognizer` de-DE), recognised facts turn green live, an arrow swipes to the next card, after 5 s of silence the card hops and a tap moves on; every answer is parsed with its question as context (`GuidedOnboarding`, on device; text only) → "Habe ich dich richtig verstanden?" with editable chips; or **tap 5 steps** (sport · goal & experience · place, equipment, days, limitations · optional strength anchors with live profile · result). Also captured: focus (Oberkörper, Beine & Po, Core, Haltung), equipment at home / on the road, minutes per session and the split – by tap or from the spoken text; the result shows the week the app built. The result shows the strength body map with example start weights, "Woher kommen deine Werte?", optional Apple Health (steps + sleep) and **"Meinen Plan starten"** (local, plan generated, straight to Home) |
| Sports | The plan starts with **"Was willst du trainieren?"**: Kraftsport, Calisthenics, Laufen, Hyrox, Ausdauer (Rad, Rudern, Schwimmen), Mobility, Teamsport-Athletik – several at once, the tap order is the priority. Then place and equipment (strength gear and cardio machines / Hyrox stations). Mixed weeks: weight-training days from the generator, runs as easy / intervals / tempo / long run (paces from the 5-km time), Hyrox simulations with the stations you have, mobility flows, sprints & jumps. Sessions run block by block with countdowns and are saved as `sport_activities` (count for the streak and the week) |
| Plan | Deterministic, evidence-based generator: 1–3 days full body, 4 upper/lower, 5 upper/lower + PPL, 6 PPL×2 – or the user's split (**Arnold split**, PPL, upper/lower, full body); weekly effective sets per muscle inside the experience target (6–10 … 12–16, secondary muscles count ½), junk volume trimmed, compounds before isolation; equipment filter, injuries, preferences, sub-goals. Big LOS button starts today's workout with everything pre-filled |
| Adapted weeks | **"Woche anpassen"**: type or dictate what is different ("Urlaub: nur 2× ins Gym, sonst Calisthenics, Klimmzugstange im Park") or tap Gym / Körpergewicht / Pause per day, this or next week. `WeekPlanner` keeps the goals (e.g. Fokus Oberkörper + Maximalkraft): heavy lifts stay on gym days, focus muscles first and as often as possible, body-weight variants of the same movement, extra focus work where time is left, low-priority work dropped first. Preview: share of the usual volume for the focus, sets per muscle before → this week, the new days with swaps and why. Stored on the plan (synced), used by LOS, Home and the month calendar |
| Workout core | Last performance + "Heute empfohlen" (double progression with the planned rep range) without navigation, **one tap = the prepared set** (button shows the values), inline steppers, quick text entry, rest timer with target (non-blocking, haptic when ready), inline **PR badge** + haptic, "Gerät besetzt?" alternatives with converted start weight inline (1 tap), one-tap finish → rewarding summary (PRs, week ring, streak, volume comparison, milestones) |
| Heute & check-in | Top: daily streak 🔥 (training days count with the fully logged training, free days with the check-in, "krank" keeps it), strength development (+x % in 4 weeks) and the profile. Then "Hi …" with the coach, today's training with LOS, the strength summary and **"Dein Tag"**: sleep as a blue bar, food status, steps, weight and feeling → one regeneration level. The **daily check-in** on the first open of a day: a big colour slider krank · sehr schlapp · bisschen müde · normal · kraftvoll (+ optional food status), synced to `daily_checkins` |
| Verstehen | Native **2D vector body map** with **21 fine muscles** (upper/mid/lower chest, front/side/rear delts, traps, mid back, lats, lower back, forearms …) in **9 grid areas**: "Gesamt | Oben | Unten", swipe to turn the body, tap an area to zoom in – the figure slides aside and the muscles appear next to it with strength as % of the biological limit, the main exercises with **10 reps + 1RM** (own best sets as they are) and an edit button. Colours show the strength profile (default) or this week's sets. Search with articles and a short Gemini answer (with account); 12 articles with illustrations and interactive mini diagrams |
| Fortschritt | Multi-exercise charts (top weight / est. 1RM / volume), **manual history entry** for past training, body weight with 7-day average, workout history; 7-day sheet |
| Profile | Current program (goal, until date), personal data, strength & endurance, bio-age calculator, settings, privacy, sign out, delete account |
| First run | A one-time **logo animation** (the logo slams onto a blurred floor with shadow and a heavy haptic, "Willkommen bei InstanTrain", "Tracken war noch nie so flexibel und schnell.") → "Bereit zum Loslegen" → **privacy consent as a system alert** (versioned) → onboarding → profile photo → **saving the progress with an account comes last** (Apple, Google, e-mail or without account); one-time intros for Plan, Verstehen and Fortschritt; "Deine ersten Schritte" on Home with a **red "!"** on every action not tried yet (first workout, a muscle, an article, a profile photo – also on LOS, tabs and the avatar) |
| Data | SwiftData local cache + outbox, Supabase Postgres with RLS, last-write-wins sync, offline-first; local profile without account |
| System | Live Activity + Dynamic Island: workout timer, **rest countdown** ("Bereit für Satz N" when it ends), weight ± and reps ±, "Satz fertig", next exercise and **"Ändern" (opens the app at the set)** – all through App Intents into the one `WorkoutService`; home-screen widget, HealthKit **steps + sleep only** (read), daily reminder |
| AI | `gemini-parser` Edge Function: onboarding, exercise alternatives, short explanations – structured output, validated on server *and* client |

## Architecture

```
InstanTrain/                  iOS app (SwiftUI, Swift 6, iOS 17+)
  App/                        entry point, AppModel (auth phase, routing), SessionServices (per-user DI)
  Core/Persistence/           SwiftData cache (CachedRecord), outbox (SyncQueueItem), LocalStore, demo seed
  Core/Workout/               WorkoutService (single source of truth), repositories, insights
  Core/DesignSystem, Utilities
  Features/                   Onboarding, Auth, Home (Heute, check-in), Plan, Workout, Exercise, Understand, Progress, Profile
  Services/                   Supabase auth, Sync, Gemini, HealthKit, LiveActivity, Analytics, Notifications, Speech, Photos
InstanTrainWidgets/           widget + Live Activity (WidgetKit/ActivityKit)
Shared/Intents/               App Intents compiled into app *and* widget; they forward to WorkoutService
Packages/InstanTrainKit/      pure domain logic + models + exercise library (testable with `swift test`)
supabase/                     migrations, RLS tests, gemini-parser Edge Function
scripts/                      seed generator
```

Key decisions:

* **Local-first.** Every tap writes to SwiftData synchronously and returns. The outbox
  uploads later; nothing waits for the network.
* **One record table locally.** `CachedRecord` stores the exact Postgres row JSON of every
  entity (plus indexed columns). Uploads send the current row; pulls store server rows as-is.
* **Single source of truth.** `WorkoutService` is used by SwiftUI, the Live Activity, the
  widget and App Intents (`WorkoutIntentBridge`). There is no workout logic in the extension.
* **Deterministic engines** (history, progression, conversion, recommendation, nutrition,
  rolling average) live in `InstanTrainKit` and have no UI or network dependencies.
* **AI is optional.** Rules decide the UI; Gemini only interprets ambiguous text, its output
  is validated twice, and the app keeps working when it's unavailable.

## Setup

### Requirements

* Xcode 27 (Swift 6.4) – the project uses file-system synchronized groups (Xcode 16+)
* Node 22.18+ (for tooling and tests); no Docker needed

### 1. App configuration

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Fill in `SUPABASE_URL` and the **publishable** key (`sb_publishable_…`), and your Apple
team id for device builds. `Config/Local.xcconfig` is git-ignored. Leave it empty to run
the app in Demo mode only. The app refuses `sb_secret_` keys at runtime.

App name, bundle id, App Group and URL scheme live in `Config/Base.xcconfig` only.

**Xcode / Xcode Cloud** build `main` straight from git: URL, publishable key and team are in `Config/Base.xcconfig` (the publishable key is public by design).

### 2. Supabase

The project needs the migrations applied and the Edge Function deployed. With the
Supabase CLI via `npx` (no global install):

```bash
npx supabase login
```

```bash
npx supabase link --project-ref YOUR-PROJECT-REF
```

```bash
npx supabase db push --linked
```

(Supabase CLI 3.x: plain `db push` targets a local stack; `--remote` currently can't read the
keychain login, `--linked` works.) Alternatively paste the files in `supabase/migrations/` (in order) into the SQL editor.

Migrations:

| File | Content |
|---|---|
| `…01_core_schema.sql` | tables, indexes, sync trigger (server `synced_at` cursor + last-write-wins + conflict log) |
| `…02_row_level_security.sql` | grants + RLS policies (SELECT/INSERT/UPDATE/DELETE, `auth.uid() = user_id`, parent ownership checks) |
| `…03_exercise_library_seed.sql` | first library seed (generated) |
| `…04_account_lifecycle.sql` | profile on sign-up, `delete_my_account()` |
| `…05_service_role_grants.sql` | table grants for `service_role` (newer projects don't grant them by default) |
| `…06_fitness_profile_and_plans.sql` | onboarding fields on `profiles`, `training_plans` (+ RLS) |
| `…07_content_update.sql` | **generated**: German exercise names, equipment needs, 10 home exercises, `articles` |
| `…08_content_update.sql` | **generated**: cleaned-up library (`is_retired`, muscle mapping, rep targets), conservative conversion rules (German), 12 rewritten articles |
| `…09_target_weight.sql` | desired body weight on `profiles` |
| `…10_plan_split_and_weeks.sql` | split choice and adapted weeks (`week_overrides`) on `training_plans` |
| `…11_content_update.sql` | **generated**: library and articles update |
| `…12_sports_and_activities.sql` | `disciplines` on `profiles` + `training_plans`, `sport_activities` (runs, rides, Hyrox, mobility; + RLS) |
| `…13_daily_checkins.sql` | `daily_checkins` (feeling 1–5, food status, one row per user and day; + RLS) |

Tables: `profiles`, `exercises`, `custom_exercises`, `workout_sessions`, `workout_exercises`,
`set_logs`, `food_products`, `food_entries`, `body_weight_entries`, `conversion_rules`,
`user_conversion_preferences`, `training_plans`, `sport_activities`, `daily_checkins`, `articles`, `sync_metadata`, `sync_conflicts`.

Content (exercise library, conversion rules, articles) lives in
`Packages/InstanTrainKit/Sources/InstanTrainKit/Resources/*.json`. After editing, generate a **new**
migration – applied migrations never change:

```bash
npm run gen:seed -- supabase/migrations/<yyyymmddhhmmss>_content_update.sql
```

### 3. Gemini Edge Function

```bash
cp supabase/functions/.env.example supabase/functions/.env
```

Put your key from Google AI Studio into `GEMINI_API_KEY`, then:

```bash
npx supabase secrets set --env-file supabase/functions/.env
```

```bash
npx supabase functions deploy gemini-parser --use-api
```

(`--use-api` bundles server-side, so no Docker is needed.)

* Models are configured centrally via secrets – change them without redeploying:
  `GEMINI_MODEL` (default `gemini-3.1-flash-lite`) and `GEMINI_FALLBACK_MODEL` (default
  `gemini-2.5-flash-lite`, used once when the primary is overloaded, out of quota or stalls
  longer than `GEMINI_PRIMARY_TIMEOUT_MS`, default 4.5 s). Measured on 2026-11-30 with a
  free-tier key: `gemini-3.8-flash` (newest stable Flash) answered 503 "high demand" / 429 quota,
  `gemini-3.1-flash-lite` ~1.7–3.7 s, `gemini-2.5-flash-lite` ~0.6–0.8 s. `thinkingLevel` is only
  sent to Gemini 3 models. If key or quota is missing, the app falls back to deterministic parsing.
* Auth via `@supabase/server` (`auth: 'user'`), fixed tasks only (no generic proxy), input ≤ 500
  chars, per-user rate limit, timeout + retry with backoff, JSON schema output, server-side
  validation. The key never leaves the server.

### 4. Capabilities

* **HealthKit** – read **steps and sleep only** (more later). Asked in the onboarding (optional) or from Home/Settings.
* **App Groups** (`group.com.simonhapp.instantrain`) for the widget snapshot.
* **Live Activities** (`NSSupportsLiveActivities`).
* **Sign in with Apple** (`com.apple.developer.applesignin`).
* Camera (barcodes, profile photo), microphone + speech recognition (voice onboarding, asked on an explainer screen first).
  Photos use the system picker – no library permission.

With your own team, Xcode registers these automatically (automatic signing).

### 5. Sign in with Apple & Google (Supabase Auth)

The app signs in natively with Apple (ID token + nonce → `signInWithIdToken`) and with Google through the system
browser sheet (`signInWithOAuth`, PKCE, redirect `instantrain://auth-callback`) – no Google SDK. Server side, once:

**Apple**
1. Apple Developer → Certificates, Identifiers & Profiles → Identifiers → the App ID `com.simonhapp.instantrain` →
   enable **Sign in with Apple** (automatic signing does this too when the team is set in `Config/Local.xcconfig`).
2. Supabase Dashboard → Authentication → Sign In / Providers → **Apple** → enable, *Client IDs*: `com.simonhapp.instantrain`.
   The secret key is only needed for web sign-in, not for the native iOS flow.

**Google**
1. Google Cloud Console → APIs & Services → OAuth consent screen (External, app name, support e-mail, scopes
   `openid`, `email`, `profile`).
2. Credentials → Create OAuth client ID → **Web application**, authorised redirect URI
   `https://<project-ref>.supabase.co/auth/v1/callback`.
3. Supabase → Providers → **Google** → enable, paste client ID + client secret.

**Both:** Supabase → Authentication → URL Configuration → add `instantrain://auth-callback` to the redirect URLs.
Until a provider is enabled the app says "Diese Anmeldung ist auf dem Server noch nicht eingerichtet".

### App icon & logo

The icon is a layered Icon Composer document (`InstanTrain/Resources/AppIcon.icon`, Liquid Glass on
iOS 26+; Xcode derives the flat icons for iOS 17/18). It is generated from one geometry together with
the flat logo (`design/app-icon/InstanTrain-logo.svg`) and the SwiftUI `LogoMark`:

```bash
npm run gen:icon
```

Previews of all variants (light, dark, tinted, clear) are in `design/app-icon/`; render them with
Xcode's `ictool` (`Icon Composer.app/Contents/Executables/ictool … --export-image`).

## Build & test

```bash
xcodebuild -project InstanTrain.xcodeproj -scheme InstanTrain -destination 'platform=iOS Simulator,name=iPhone 17' build
```

```bash
xcodebuild test -project InstanTrain.xcodeproj -scheme InstanTrain -destination 'platform=iOS Simulator,name=iPhone 17'
```

```bash
cd Packages/InstanTrainKit && swift test
```

```bash
npm install && npm run test:rls && npm run test:functions
```

`npm run test:remote` talks to the project in `.env` and creates (then deletes) two
temporary users – run it deliberately after schema or function changes.

| Suite | Count | Covers |
|---|---|---|
| `InstanTrainKitTests` (`swift test`) | 194 | lastPerformance, suggestNextWeight, calculateVolume, convertWeight, rankExercises, calculateDailyNutrition, calculateRollingAverage, Gemini validation (valid/malformed/missing/invalid), parsers, library, row encoding vs. SQL columns, secret scan |
| `InstanTrainTests` (simulator) | 59 | WorkoutService, outbox/offline/retry/coalescing/LWW, analytics privacy, **full acceptance flow** (bench → switch with conversion → finish → sync → next workout) |
| RLS (`npm run test:rls`) | 23 | real migrations in embedded Postgres (PGlite): own data only, no cross-user reads/writes, parent ownership, LWW, service role, account deletion, plans, sports, `sport_activities` and `daily_checkins` |
| Edge Function (`npm run test:functions`) | 18 | request validation, schema, result validation, rate limit, retry/timeout, model fallback, thinking-level handling, key handling |
| Remote smoke (`npm run test:remote`) | 11 | **against the real project**: creates 2 temporary confirmed users, app-format upserts, idempotency, null clearing, LWW, cursor pull, RLS between users, `gemini-parser` with a real JWT, account deletion – then removes both users |

## Security

* The app contains only the Supabase URL and **publishable** key; RLS does access control.
* `SUPABASE_SECRET_KEY` and `GEMINI_API_KEY` live only in git-ignored `.env` files / function secrets.
* HealthKit values are never uploaded and never used for analytics; analytics is local and DEBUG-only
  with an allow-list of property keys.
* Logs never contain passwords, tokens, e-mail addresses, health or food values.

## Known limitations

* Without `GEMINI_API_KEY` (or when Gemini is overloaded) `gemini-parser` answers `ai_unavailable` and
  the app falls back to deterministic parsing – AI is always optional.
* Magic links are not implemented. Apple/Google sign-in need the provider setup above.
* A local profile ("Ohne Konto starten") is not merged into a cloud account created later.
* The profile photo stays on the device (not synced yet).
* Pull uses a `synced_at` cursor with `gt` – rows sharing the exact microsecond across a page
  boundary could be skipped (very unlikely; fine for the MVP).
* Interactive Live Activity buttons may require unlocking, as documented by Apple.
* The body map is a stylised 2D vector athlete (front/back), not a medical anatomy chart; forearms and
  adductors are drawn but have no `MuscleGroup` of their own.
* Voice onboarding: without an account there is no user JWT, so the first run parses speech on the
  device (`OnboardingTextParser`); the AI task `onboarding_profile` is used when signed in.
* Strength standards and the bio-age calculator are rough population heuristics – always shown as estimates.
* UI is German only (no localisation catalog yet); weights use the German decimal comma ("82,5").
* Units: weights are stored in kg; pounds are display/input conversion only.
* Food status on Heute is a self-report from the check-in until a nutrition app / tracker delivers data via an API.
* The `gemini-parser` per-user rate limit is per function instance (best effort).

## Next steps

1. Run the onboarding with real values and the cloud acceptance flow on a device.
2. Sign in with Apple.
3. Workout templates / repeat last workout in one tap.
4. Conversion rules tuned with real usage data (`user_conversion_preferences`).
5. TipKit hints in the workout screen, Siri shortcuts for "log 80 by 10".

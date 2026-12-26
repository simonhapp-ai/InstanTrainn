// Remote smoke test against the REAL Supabase project from .env.
//
//   npm run test:remote
//
// It creates two temporary, pre-confirmed users via the Auth admin API (no e-mail
// is sent), exercises sync payloads exactly as the iOS app sends them, checks RLS
// between the two users and the gemini-parser function, and deletes both users
// again – also when a check fails. Passwords are random and never printed.
import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { randomBytes, randomUUID } from 'node:crypto'

const env = Object.fromEntries(
  readFileSync(new URL('../../../.env', import.meta.url), 'utf8')
    .split('\n')
    .filter((line) => /^[A-Z_]+=/.test(line))
    .map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1).trim()]),
)
const URL_ = env.SUPABASE_URL
const PUBLISHABLE = env.SUPABASE_PUBLISHABLE_KEY
const SECRET = env.SUPABASE_SECRET_KEY
assert.ok(URL_ && PUBLISHABLE && SECRET, '.env must contain SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY and SUPABASE_SECRET_KEY')

const BENCH = 'E1000000-0000-4000-8000-000000000001' // uppercase, like Swift's UUID encoding
// Calisthenics variant from content update 0011 (holiday weeks).
const ARCHER = 'E1000000-0000-4000-8000-000000000055'
const users = {}

// ---- helpers ---------------------------------------------------------------

const iso = (date = new Date()) => date.toISOString() // same shape as SyncCoding (ms + Z)
const id = () => randomUUID().toUpperCase()

async function admin(path, init = {}) {
  return fetch(`${URL_}/auth/v1/admin/${path}`, {
    ...init,
    headers: { apikey: SECRET, Authorization: `Bearer ${SECRET}`, 'Content-Type': 'application/json', ...init.headers },
  })
}

async function createUser(label) {
  const email = `instantrain-smoke-${label}-${randomBytes(4).toString('hex')}@example.com`
  const password = randomBytes(18).toString('base64url')
  const created = await admin('users', { method: 'POST', body: JSON.stringify({ email, password, email_confirm: true }) })
  assert.equal(created.status, 200, `admin create user ${label}: ${created.status}`)
  const { id: userId } = await created.json()
  const signIn = await fetch(`${URL_}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: { apikey: PUBLISHABLE, 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password }),
  })
  assert.equal(signIn.status, 200, `sign in ${label}: ${signIn.status}`)
  const { access_token: token } = await signIn.json()
  return { id: userId, upperId: userId.toUpperCase(), token }
}

/** PostgREST call as a user – same headers the Swift SDK sends (apikey + user JWT). */
async function rest(user, path, { method = 'GET', body, prefer } = {}) {
  const headers = { apikey: PUBLISHABLE, Authorization: `Bearer ${user.token}`, 'Content-Type': 'application/json' }
  if (prefer) headers.Prefer = prefer
  const response = await fetch(`${URL_}/rest/v1/${path}`, { method, headers, body: body && JSON.stringify(body) })
  const text = await response.text()
  return { status: response.status, json: text ? JSON.parse(text) : null }
}

/** Upsert exactly like SupabaseSyncClient: on_conflict=id, merge duplicates, minimal return. */
const upsert = (user, table, row) =>
  rest(user, `${table}?on_conflict=id`, { method: 'POST', body: row, prefer: 'resolution=merge-duplicates,return=minimal' })

async function serviceSelect(path) {
  const response = await fetch(`${URL_}/rest/v1/${path}`, { headers: { apikey: SECRET, Authorization: `Bearer ${SECRET}` } })
  return response.json()
}

// ---- lifecycle -------------------------------------------------------------

before(async () => {
  users.a = await createUser('a')
  users.b = await createUser('b')
})

after(async () => {
  for (const user of Object.values(users)) {
    if (!user?.id) continue
    const check = await admin(`users/${user.id}`)
    if (check.status === 200) await admin(`users/${user.id}`, { method: 'DELETE' })
  }
})

// ---- data written like the app ---------------------------------------------

const now = new Date()
const ids = { session: id(), entry: id(), sets: [id(), id(), id()], product: id(), food: id(), weight: id(), pref: id(), plan: id(),
  run: id() }

test('sign-up trigger created a profile for each user', async () => {
  const { status, json } = await rest(users.a, 'profiles?select=id,email')
  assert.equal(status, 200)
  assert.equal(json.length, 1)
  assert.equal(json[0].id, users.a.id)
})

test('app payloads (uppercase UUIDs, explicit nulls) upsert into every synced table', async () => {
  const a = users.a.upperId
  const stamp = { created_at: iso(now), updated_at: iso(now) }
  const writes = [
    ['profiles', { id: a, email: null, display_name: 'Smoke', units: 'kg', goal_phase: 'bulk', goal_phase_started_at: iso(now),
      calorie_target: 2600, protein_target: 170, ...stamp }],
    ['workout_sessions', { id: ids.session, user_id: a, started_at: iso(now), ended_at: null, duration_seconds: null,
      paused_at: iso(now), paused_seconds: 0, focus: 'push', notes: null, deleted_at: null, ...stamp }],
    ['workout_exercises', { id: ids.entry, user_id: a, workout_id: ids.session, exercise_id: BENCH, custom_exercise_id: null,
      position: 0, source_exercise_id: null, conversion_used: false, conversion_factor: null, planned_sets: 3, deleted_at: null, ...stamp }],
    ...[[82.5, 10], [82.5, 9], [80, 10]].map(([weight, reps], i) => ['set_logs', {
      id: ids.sets[i], user_id: a, workout_exercise_id: ids.entry, set_number: i + 1, weight, reps, rir: null,
      completed: true, performed_at: iso(now), deleted_at: null, ...stamp }]),
    ['food_products', { id: ids.product, user_id: a, barcode: '4006381333931', name: 'Skyr', brand: null,
      calories_per_100g: 63, protein_per_100g: 11, carbs_per_100g: 4, fat_per_100g: null, serving_size: '150 g',
      serving_grams: 150, source: 'open_food_facts', image_url: null, deleted_at: null, ...stamp }],
    ['food_entries', { id: ids.food, user_id: a, food_product_id: ids.product, name: 'Skyr', amount: 250, unit: 'g',
      calories: 157.5, protein: 27.5, carbs: 10, fat: null, consumed_at: iso(now), deleted_at: null, ...stamp }],
    ['body_weight_entries', { id: ids.weight, user_id: a, weight_kg: 80.6, measured_at: iso(now), deleted_at: null, ...stamp }],
    ['user_conversion_preferences', { id: ids.pref, user_id: a, source_exercise: BENCH,
      target_exercise: 'E1000000-0000-4000-8000-000000000003', personal_factor: 0.65, sample_count: 1, deleted_at: null, ...stamp }],
  ]
  for (const [table, row] of writes) {
    const { status, json } = await upsert(users.a, table, row)
    assert.ok(status === 201 || status === 200 || status === 204, `${table}: ${status} ${JSON.stringify(json)}`)
  }
  const meta = await upsert(users.a, 'sync_metadata', { id: id(), user_id: a, device_id: 'smoke-test', last_push_at: iso(),
    last_pull_at: iso(), app_version: '0.1.0', pending_count: 0, updated_at: iso() })
  assert.ok([200, 201, 204].includes(meta.status), `sync_metadata: ${meta.status}`)
})

test('retried uploads are idempotent', async () => {
  const later = new Date(now.getTime() + 1000)
  await upsert(users.a, 'set_logs', { id: ids.sets[0], user_id: users.a.upperId, workout_exercise_id: ids.entry, set_number: 1,
    weight: 82.5, reps: 10, rir: null, completed: true, performed_at: iso(now), deleted_at: null, created_at: iso(now), updated_at: iso(later) })
  const { json } = await rest(users.a, 'set_logs?select=id')
  assert.equal(json.length, 3)
})

test('explicit null clears a value on the server (resume after pause)', async () => {
  const later = new Date(now.getTime() + 2000)
  await upsert(users.a, 'workout_sessions', { id: ids.session, user_id: users.a.upperId, started_at: iso(now), ended_at: null,
    duration_seconds: null, paused_at: null, paused_seconds: 60, focus: 'push', notes: null, deleted_at: null,
    created_at: iso(now), updated_at: iso(later) })
  const { json } = await rest(users.a, `workout_sessions?select=paused_at,paused_seconds&id=eq.${ids.session}`)
  assert.equal(json[0].paused_at, null)
  assert.equal(json[0].paused_seconds, 60)
})

test('stale writes lose (last write wins) and are logged for the owner only', async () => {
  const older = new Date(now.getTime() - 60_000)
  await upsert(users.a, 'body_weight_entries', { id: ids.weight, user_id: users.a.upperId, weight_kg: 70, measured_at: iso(now),
    deleted_at: null, created_at: iso(now), updated_at: iso(older) })
  const { json } = await rest(users.a, `body_weight_entries?select=weight_kg&id=eq.${ids.weight}`)
  assert.equal(Number(json[0].weight_kg), 80.6)
  const conflicts = await rest(users.a, 'sync_conflicts?select=table_name')
  assert.ok(conflicts.json.some((row) => row.table_name === 'body_weight_entries'))
  assert.equal((await rest(users.b, 'sync_conflicts?select=id')).json.length, 0)
})

test('pull by synced_at cursor returns rows the app can decode', async () => {
  const { status, json } = await rest(users.a, 'set_logs?select=*&order=synced_at.asc&limit=500')
  assert.equal(status, 200)
  assert.equal(json.length, 3)
  for (const row of json) {
    assert.match(row.synced_at, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d+\+00:00$/)
    assert.equal(typeof row.weight, 'number')
  }
  const cursor = json[1].synced_at
  const next = await rest(users.a, `set_logs?select=id&synced_at=gt.${encodeURIComponent(cursor)}&order=synced_at.asc`)
  assert.equal(next.json.length, 1)
})

test('onboarding fields and training plans sync in app format', async () => {
  const a = users.a.upperId
  const later = new Date(now.getTime() + 3000)
  const profile = await upsert(users.a, 'profiles', { id: a, email: null, display_name: 'Smoke', units: 'kg', goal_phase: 'bulk',
    goal_phase_started_at: iso(now), calorie_target: 2600, protein_target: 150, goal_end_date: iso(later), sex: 'male',
    birth_year: 1994, height_cm: 182, experience: 'one_to_three_years', injuries: ['knee'], sub_goals: ['core_strength'],
    strength_benchmarks: [{ exercise_id: BENCH, weight: 80, reps: 8 }], endurance: { five_k_seconds: 1500, max_push_ups: 30 },
    target_weight_kg: 83, disciplines: ['hyrox', 'strength'], onboarding_completed_at: iso(later), created_at: iso(now),
    updated_at: iso(later) })
  assert.ok([200, 201, 204].includes(profile.status), `profile: ${profile.status} ${JSON.stringify(profile.json)}`)
  const plan = await upsert(users.a, 'training_plans', { id: ids.plan, user_id: a, name: 'Gym-Plan', location: 'gym',
    equipment: ['barbell', 'bench'], session_minutes: 60, sub_goals: ['muscle'], preferred_exercise_ids: [BENCH],
    days: [{ weekday: 1, workout: { id: id(), title: 'Push – Drücken', focus: 'push',
      exercises: [{ exercise_id: BENCH, sets: 3, rep_min: 6, rep_max: 10 }] } }],
    split: 'arnold', disciplines: ['hyrox', 'strength'],
    week_overrides: [{ id: id(), week_start: iso(now), reason: 'vacation', availability: [{ weekday: 3, setting: 'bodyweight' }],
      bodyweight_equipment: ['pull_up_bar'], session_minutes: 60, created_at: iso(now),
      days: [{ weekday: 3, workout: { id: id(), title: 'Calisthenics · Oberkörper', focus: 'upper',
        exercises: [{ exercise_id: ARCHER, sets: 3, rep_min: 5, rep_max: 8 }] } }] }],
    is_active: true, starts_on: iso(now), deleted_at: null, created_at: iso(now), updated_at: iso(now) })
  assert.ok([200, 201, 204].includes(plan.status), `plan: ${plan.status} ${JSON.stringify(plan.json)}`)
  const { json } = await rest(users.a, 'profiles?select=experience,strength_benchmarks,endurance,target_weight_kg,disciplines')
  assert.equal(json[0].experience, 'one_to_three_years')
  assert.deepEqual(json[0].disciplines, ['hyrox', 'strength'])
  assert.equal(Number(json[0].target_weight_kg), 83)
  assert.equal(json[0].strength_benchmarks[0].weight, 80)
  const plans = await rest(users.a, 'training_plans?select=id,days,split,week_overrides,disciplines')
  assert.equal(plans.json.length, 1)
  assert.deepEqual(plans.json[0].disciplines, ['hyrox', 'strength'])
  assert.equal(plans.json[0].days[0].workout.exercises[0].rep_max, 10)
  assert.equal(plans.json[0].split, 'arnold')
  assert.equal(plans.json[0].week_overrides[0].reason, 'vacation')
  assert.equal(plans.json[0].week_overrides[0].days[0].workout.exercises[0].exercise_id.toLowerCase(), ARCHER.toLowerCase())
})

test('sport sessions (runs, Hyrox) sync in app format and keep sessions in plan days', async () => {
  const a = users.a.upperId
  const run = await upsert(users.a, 'sport_activities', { id: ids.run, user_id: a, discipline: 'running',
    title: 'Intervall-Lauf', started_at: iso(now), duration_seconds: 2400, distance_meters: 7200, effort: 7,
    planned_workout_id: id(), blocks_completed: 3, blocks_planned: 3, notes: null, deleted_at: null,
    created_at: iso(now), updated_at: iso(now) })
  assert.ok([200, 201, 204].includes(run.status), `run: ${run.status} ${JSON.stringify(run.json)}`)
  const { json } = await rest(users.a, `sport_activities?select=distance_meters,synced_at&id=eq.${ids.run}`)
  assert.equal(json[0].distance_meters, 7200)
  assert.ok(json[0].synced_at)
  const bad = await upsert(users.a, 'sport_activities', { id: id(), user_id: a, discipline: 'darts', title: 'x',
    started_at: iso(now), duration_seconds: 60, created_at: iso(now), updated_at: iso(now) })
  assert.equal(bad.status, 400, 'unknown sports are rejected')
  // A plan day with blocks instead of exercises (running session) round-trips.
  const later = new Date(now.getTime() + 5000)
  const plan = await upsert(users.a, 'training_plans', { id: ids.plan, user_id: a, name: 'Mein Laufplan', location: 'gym',
    equipment: [], session_minutes: 45, sub_goals: [], preferred_exercise_ids: [], split: null, week_overrides: null,
    disciplines: ['running'], days: [{ weekday: 2, workout: { id: id(), title: 'Intervall-Lauf', focus: 'sport:running',
      discipline: 'running', exercises: [], blocks: [{ id: id(), title: 'Intervalle', minutes: 3, repeats: 6,
        recovery_minutes: 2, intensity: 'hard', note: '≈ 5:00 min/km' }] } }],
    is_active: true, starts_on: iso(now), deleted_at: null, created_at: iso(now), updated_at: iso(later) })
  assert.ok([200, 201, 204].includes(plan.status), `plan: ${plan.status} ${JSON.stringify(plan.json)}`)
  const plans = await rest(users.a, `training_plans?select=days,disciplines&id=eq.${ids.plan}`)
  assert.equal(plans.json[0].days[0].workout.blocks[0].recovery_minutes, 2)
  assert.deepEqual(plans.json[0].disciplines, ['running'])
})

test('daily check-ins upsert in app format (one row per day)', async () => {
  const a = users.a.upperId
  const row = { id: id(), user_id: a, day: '2026-12-02', feeling: 4, food: null, deleted_at: null, created_at: iso(now), updated_at: iso(now) }
  const first = await upsert(users.a, 'daily_checkins', row)
  assert.ok([200, 201, 204].includes(first.status), `checkin: ${first.status} ${JSON.stringify(first.json)}`)
  const later = new Date(now.getTime() + 2000)
  await upsert(users.a, 'daily_checkins', { ...row, feeling: 2, food: 'on_track', updated_at: iso(later) })
  const { json } = await rest(users.a, `daily_checkins?select=feeling,food&id=eq.${row.id}`)
  assert.deepEqual(json[0], { feeling: 2, food: 'on_track' })
})

test('articles and German exercise names are public content', async () => {
  const response = await fetch(`${URL_}/rest/v1/articles?select=slug,title`, { headers: { apikey: PUBLISHABLE } })
  assert.equal(response.status, 200)
  assert.ok((await response.json()).length >= 8)
  const bench = await fetch(`${URL_}/rest/v1/exercises?select=display_name,needs&id=eq.${BENCH.toLowerCase()}`, { headers: { apikey: PUBLISHABLE } })
  assert.deepEqual((await bench.json())[0], { display_name: 'Bankdrücken', needs: ['barbell', 'bench'] })
  const archer = await fetch(`${URL_}/rest/v1/exercises?select=display_name,needs&id=eq.${ARCHER.toLowerCase()}`, { headers: { apikey: PUBLISHABLE } })
  assert.deepEqual((await archer.json())[0], { display_name: 'Archer-Liegestütz', needs: [] })
})

// ---- RLS between two real users ----------------------------------------------

test('user B sees none of user A\'s rows', async () => {
  for (const table of ['workout_sessions', 'workout_exercises', 'set_logs', 'food_products', 'food_entries',
    'body_weight_entries', 'user_conversion_preferences', 'sync_metadata', 'training_plans', 'sport_activities', 'daily_checkins']) {
    const { status, json } = await rest(users.b, `${table}?select=id`)
    assert.equal(status, 200, table)
    assert.equal(json.length, 0, `${table} leaked to user B`)
  }
  const profiles = await rest(users.b, 'profiles?select=id')
  assert.deepEqual(profiles.json.map((p) => p.id), [users.b.id])
})

test('user B cannot change or delete user A\'s rows', async () => {
  const patch = await rest(users.b, `set_logs?id=eq.${ids.sets[0]}`, { method: 'PATCH', body: { weight: 1 }, prefer: 'return=representation' })
  assert.deepEqual(patch.json, [])
  const del = await rest(users.b, `workout_sessions?id=eq.${ids.session}`, { method: 'DELETE', prefer: 'return=representation' })
  assert.deepEqual(del.json, [])
  const { json } = await rest(users.a, 'set_logs?select=weight&order=set_number.asc')
  assert.deepEqual(json.map((r) => Number(r.weight)), [82.5, 82.5, 80])
})

test('user B cannot change user A\'s sport sessions', async () => {
  const patch = await rest(users.b, `sport_activities?id=eq.${ids.run}`, { method: 'PATCH', body: { distance_meters: 1 }, prefer: 'return=representation' })
  assert.deepEqual(patch.json, [])
  const { json } = await rest(users.a, `sport_activities?select=distance_meters&id=eq.${ids.run}`)
  assert.equal(json[0].distance_meters, 7200)
})

test('user B cannot write into user A\'s workout or as user A', async () => {
  const foreignChild = await upsert(users.b, 'set_logs', { id: id(), user_id: users.b.upperId, workout_exercise_id: ids.entry,
    set_number: 4, weight: 100, reps: 5, rir: null, completed: true, performed_at: iso(), deleted_at: null, created_at: iso(), updated_at: iso() })
  assert.ok([401, 403].includes(foreignChild.status), `foreign parent accepted: ${foreignChild.status}`)
  const impersonation = await upsert(users.b, 'workout_sessions', { id: id(), user_id: users.a.upperId, started_at: iso(),
    ended_at: null, duration_seconds: null, paused_at: null, paused_seconds: 0, focus: 'legs', notes: null, deleted_at: null,
    created_at: iso(), updated_at: iso() })
  assert.ok([401, 403].includes(impersonation.status), `impersonation accepted: ${impersonation.status}`)
})

// ---- gemini-parser ---------------------------------------------------------

test('gemini-parser accepts the signed-in user and validates input', async () => {
  const call = (body) => fetch(`${URL_}/functions/v1/gemini-parser`, {
    method: 'POST',
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${users.a.token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  const invalid = await call({ task: 'proxy', input: 'x' })
  assert.equal(invalid.status, 400)
  assert.equal((await invalid.json()).error.code, 'invalid_request')

  const explain = await call({ task: 'explain', input: 'Was ist RIR?', candidates: ['RIR: Wie nah ans Muskelversagen?'] })
  const explained = await explain.json()
  console.log(`  explain: HTTP ${explain.status}, related ${JSON.stringify(explained.result?.related ?? explained.error)}`)
  assert.ok(explain.status === 200 || explain.status === 503, `explain: ${explain.status}`)

  const real = await call({ task: 'food_parse', input: '250g Skyr und eine Banane' })
  const body = await real.json()
  console.log(`  gemini-parser: HTTP ${real.status}, model ${body.model ?? '-'}, items ${JSON.stringify(body.result?.items ?? body.error)}`)
  if (real.status === 200) {
    assert.equal(body.success, true)
    assert.ok(body.result.items.length >= 1)
    assert.ok(body.result.items.every((item) => !('calories' in item)), 'no nutrition values from AI')
  } else {
    // Without GEMINI_API_KEY the function must fail gracefully, not crash.
    assert.equal(real.status, 503)
    assert.equal(body.error.code, 'ai_unavailable')
  }
})

// A 32 × 32 grey JPEG – a stand-in for a machine photo, nothing personal on it.
const GREY_JPEG = '/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAAABAAEAAKACAAQAAAABAAAAIKADAAQAAAABAAAAIAAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8AAEQgAIAAgAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMABAQEBAQEBgQEBgkGBgYJDAkJCQkMDwwMDAwMDxIPDw8PDw8SEhISEhISEhUVFRUVFRkZGRkZHBwcHBwcHBwcHP/bAEMBBAUFBwcHDAcHDB0UEBQdHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHf/dAAQAAv/aAAwDAQACEQMRAD8AKKKKACiiigD/0CiiigAooooA/9k='

test('gemini-parser: onboarding, exercise change and machine photo stay inside the library', async () => {
  const call = (body) => fetch(`${URL_}/functions/v1/gemini-parser`, {
    method: 'POST',
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${users.a.token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  const keys = ['Leg Press', 'Bench Press', 'Lat Pulldown', 'Seated Cable Row']
  // Accepted outcomes besides 200: no key / quota (503, 429) or an answer the server rejected (502) – never a crash.
  const graceful = (status) => [429, 502, 503].includes(status)

  // Input rules of the new tasks (no AI call).
  assert.equal((await call({ task: 'exercise_change', input: 'Beinpresse', candidates: keys, image: GREY_JPEG })).status, 400, 'image only for machine_photo')
  assert.equal((await call({ task: 'machine_photo', input: 'x', candidates: keys, image: 'iVBORw0KGgo=' })).status, 400, 'JPEG only')
  assert.equal((await call({ task: 'machine_photo', input: 'x', candidates: keys })).status, 400, 'photo required')
  assert.equal((await call({ task: 'exercise_change', input: 'Beinpresse', candidates: [] })).status, 400, 'keys required')

  const change = await call({ task: 'exercise_change', input: 'Ich mache jetzt Beinpresse, Sitz 4, mit 120 Kilo', candidates: keys })
  const changed = await change.json()
  console.log(`  exercise_change: HTTP ${change.status}, ${JSON.stringify(changed.result ?? changed.error)}`)
  if (change.status === 200) {
    assert.ok(keys.includes(changed.result.exercise_key), 'key from the list only')
  } else {
    assert.ok(graceful(change.status), `exercise_change: ${change.status}`)
  }

  const photo = await call({ task: 'machine_photo', input: 'Kein lesbarer Text', candidates: keys, image: GREY_JPEG })
  const seen = await photo.json()
  console.log(`  machine_photo: HTTP ${photo.status}, ${JSON.stringify(seen.result ?? seen.error)}`)
  if (photo.status === 200) {
    assert.ok(keys.includes(seen.result.exercise_key), 'key from the list only')
    assert.ok(seen.result.confidence >= 0 && seen.result.confidence <= 1, 'confidence 0–1')
    assert.ok(!('weight' in seen.result) && !('reps' in seen.result), 'a photo never sets weight or reps')
  } else {
    assert.ok(graceful(photo.status), `machine_photo: ${photo.status}`)
  }

  const onboarding = await call({ task: 'onboarding_profile', input: 'Ich bin 30, wiege 80 Kilo und mache Bankdrücken mit 80 kg 8 mal', candidates: keys })
  const profile = await onboarding.json()
  console.log(`  onboarding_profile: HTTP ${onboarding.status}, ${JSON.stringify(profile.result ?? profile.error).slice(0, 200)}`)
  if (onboarding.status === 200) {
    for (const field of ['goal', 'experience_level', 'training_location', 'days_per_week']) {
      assert.ok(!(field in profile.result), `"${field}" was never said – no guess`)
    }
  } else {
    assert.ok(graceful(onboarding.status), `onboarding_profile: ${onboarding.status}`)
  }
})

// ---- InstanTrack (schema `track`): friends, delivery queue, chat photos -----------

/** PostgREST in the `track` schema (supabase-swift: client.schema("track")). */
async function trackRest(user, path, { method = 'GET', body, prefer } = {}) {
  const headers = { apikey: PUBLISHABLE, Authorization: `Bearer ${user.token}`, 'Content-Type': 'application/json',
    'Accept-Profile': 'track', 'Content-Profile': 'track' }
  if (prefer) headers.Prefer = prefer
  const response = await fetch(`${URL_}/rest/v1/${path}`, { method, headers, body: body && JSON.stringify(body) })
  const text = await response.text()
  return { status: response.status, json: text ? JSON.parse(text) : null }
}

const storage = (user, path, init = {}) => fetch(`${URL_}/storage/v1/object/${path}`, {
  ...init, headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${user.token}`, ...init.headers },
})

test('InstanTrack: friend code, message with photo, fetch-and-delete (skipped until `track` is exposed)', async (t) => {
  const probe = await trackRest(users.a, 'profiles?select=id')
  if (probe.status === 406 || probe.json?.code === 'PGRST106') {
    t.skip('schema track is not exposed yet (Dashboard → Data API → Exposed schemas)')
    return
  }
  assert.equal(probe.status, 200, JSON.stringify(probe.json))
  for (const [key, name] of [['a', 'Smoke A'], ['b', 'Smoke B']]) {
    const created = await trackRest(users[key], 'profiles?select=friend_code', { method: 'POST', body: { id: users[key].upperId, display_name: name },
      prefer: 'return=representation' })
    assert.equal(created.status, 201, JSON.stringify(created.json))
    users[key].code = created.json[0].friend_code
    assert.match(users[key].code, /^[A-Z2-9]{8}$/)
  }
  const added = await trackRest(users.a, 'rpc/add_friend', { method: 'POST', body: { code: users.b.code.toLowerCase() } })
  assert.equal(added.status, 200, JSON.stringify(added.json))
  assert.equal(added.json[0].display_name, 'Smoke B')

  // A sends a check-in with a photo, exactly like the app (lowercase path, upsert ignore-duplicates).
  const message = id()
  const path = `${users.a.id.toLowerCase()}/${message.toLowerCase()}.jpg`
  const jpeg = Buffer.from('/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=', 'base64')
  const upload = await storage(users.a, `track-chat/${path}`, { method: 'POST', body: jpeg, headers: { 'Content-Type': 'image/jpeg', 'x-upsert': 'true' } })
  assert.equal(upload.status, 200, await upload.text())
  const forged = await storage(users.a, `track-chat/${users.b.id}/x.jpg`, { method: 'POST', body: jpeg, headers: { 'Content-Type': 'image/jpeg' } })
  assert.ok(forged.status >= 400, 'upload into someone else\'s folder')
  const row = { id: message, sender_id: users.a.upperId, recipient_id: users.b.upperId, kind: 'check_in',
    body: { slot: 'morning', title: 'Skyr', emojis: '🥣', kcal: 320, day_progress: 0.2 }, photo_path: path, sent_at: iso() }
  for (let i = 0; i < 2; i++) {
    const sent = await trackRest(users.a, 'messages?on_conflict=id', { method: 'POST', body: row, prefer: 'resolution=ignore-duplicates,return=minimal' })
    assert.equal(sent.status, 201, JSON.stringify(sent.json))
  }

  // B fetches, downloads the photo, deletes both.
  const inbox = await trackRest(users.b, `messages?select=id,sender_id,kind,body,photo_path,sent_at&recipient_id=eq.${users.b.id}`)
  assert.equal(inbox.status, 200)
  assert.equal(inbox.json.length, 1)
  assert.equal(inbox.json[0].body.kcal, 320)
  const download = await storage(users.b, `authenticated/track-chat/${path}`)
  assert.equal(download.status, 200)
  const removed = await storage(users.b, 'track-chat', { method: 'DELETE', body: JSON.stringify({ prefixes: [path] }), headers: { 'Content-Type': 'application/json' } })
  assert.equal(removed.status, 200)
  assert.equal((await removed.json()).length, 1, 'recipient may delete the delivered photo')
  assert.equal((await trackRest(users.b, `messages?id=eq.${message}`, { method: 'DELETE' })).status, 204)
  assert.deepEqual((await trackRest(users.a, 'messages?select=id')).json, [])

  // Track Score: one photo to one person = one point, also after the message is gone (and the retry above counts once).
  const mine = await trackRest(users.a, 'rpc/my_profile', { method: 'POST', body: {} })
  if (mine.status === 404) return console.log('  migration 22 (Track Score, profile pictures) is not live yet')
  assert.equal([mine.json].flat()[0].score, 1, JSON.stringify(mine.json))
  // Profile picture: the friend sees it, and the version tells their app when to load it again.
  const saved = await trackRest(users.a, 'avatars?on_conflict=user_id', { method: 'POST',
    body: { user_id: users.a.upperId, image: jpeg.toString('base64') }, prefer: 'resolution=merge-duplicates,return=minimal' })
  assert.equal(saved.status, 201, JSON.stringify(saved.json))
  const friend = (await trackRest(users.b, 'rpc/my_friends', { method: 'POST', body: {} })).json[0]
  assert.equal(friend.score, 1)
  assert.ok(friend.avatar_at)
  const seen = await trackRest(users.b, `avatars?select=image&user_id=eq.${users.a.id}`)
  assert.equal(seen.json[0].image, jpeg.toString('base64'))
})

test('InstanTrack: food-photo checks the input and answers or fails calmly (skipped until deployed)', async (t) => {
  const call = (body, token = users.a.token) => fetch(`${URL_}/functions/v1/food-photo`, {
    method: 'POST',
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  const invalid = await call({ image: 'iVBORw0KGgo=' })
  if (invalid.status === 404) {
    t.skip('food-photo is not deployed yet')
    return
  }
  assert.equal(invalid.status, 400, 'JPEG only')
  assert.equal((await call({ image: GREY_JPEG, prompt: 'x' })).status, 400, 'fixed prompt')
  assert.equal((await call({ image: GREY_JPEG }, PUBLISHABLE)).status, 401, 'signed-in users only')

  const photo = await call({ image: GREY_JPEG })
  const seen = await photo.json()
  console.log(`  food-photo: HTTP ${photo.status}, ${JSON.stringify(seen.foods ?? seen.error)}`)
  if (photo.status === 200) {
    assert.ok(seen.foods.length <= 1, 'a grey square is no meal')
    const scans = await trackRest(users.a, 'photo_scans?select=count')
    assert.deepEqual(scans.json, [{ count: 1 }])
  } else {
    assert.ok([429, 502, 503, 504].includes(photo.status), `food-photo: ${photo.status}`)
  }

  const spoken = await call({ text: 'Heute Morgen zwei Scheiben Vollkornbrot mit Frischkäse und mittags 300 Gramm Reis.' })
  if (spoken.status === 400) return console.log('  food-photo: the deployed version does not know texts yet')
  const heard = await spoken.json()
  console.log(`  food-photo (text): HTTP ${spoken.status}, ${JSON.stringify(heard.foods?.map((food) => `${food.name} ${food.grams}`) ?? heard.error)}`)
  if (spoken.status === 200) {
    for (const food of [/brot/i, /käse/i, /reis/i]) assert.ok(heard.foods.some((seen) => food.test(seen.name)), String(food))
    assert.equal(heard.foods.find((seen) => /reis/i.test(seen.name)).grams, 300, 'a said amount is taken as said')
  } else {
    assert.ok([429, 502, 503, 504].includes(spoken.status), `food-photo text: ${spoken.status}`)
  }
})

test('InstanTrack: track-cleanup only listens to the token from the vault (skipped until deployed)', async (t) => {
  const call = (headers = {}, method = 'POST') => fetch(`${URL_}/functions/v1/track-cleanup`, { method, headers })
  const plain = await call()
  if (plain.status === 404) {
    t.skip('track-cleanup is not deployed yet')
    return
  }
  assert.equal(plain.status, 401)
  assert.equal((await call({ apikey: PUBLISHABLE, Authorization: `Bearer ${users.a.token}` })).status, 401, 'signed in is not enough')
  // 401 (not 503) proves that the function reaches the check in the database.
  assert.equal((await call({ 'x-cleanup-token': '0'.repeat(64) })).status, 401, 'guessed token')
  assert.equal((await call({}, 'GET')).status, 405)
  for (const rpc of ['clean_up_messages', 'orphaned_photos', 'check_cleanup_token']) {
    const body = rpc === 'orphaned_photos' ? { max_count: 1 } : rpc === 'check_cleanup_token' ? { token: 'x' } : {}
    assert.ok((await trackRest(users.a, `rpc/${rpc}`, { method: 'POST', body })).status >= 401, rpc)
  }
})

// ---- account deletion (also the cleanup) -------------------------------------

test('InstanTrack: group chat and reaction (skipped until migration 20 is live)', async (t) => {
  const group = id()
  const created = await trackRest(users.a, 'rpc/create_group', { method: 'POST', body: { gid: group, group_name: 'Smoke', people: [users.b.upperId] } })
  if (created.json?.code === 'PGRST202' || created.json?.code === 'PGRST106') {
    t.skip('groups are not live yet (npx supabase db push)')
    return
  }
  assert.equal(created.status, 204, JSON.stringify(created.json))
  const mine = await trackRest(users.b, 'rpc/my_groups', { method: 'POST', body: {} })
  assert.equal(mine.json.length, 1)
  assert.deepEqual(mine.json[0].members.map((m) => m.display_name).sort(), ['Smoke A', 'Smoke B'])

  const message = id()
  const send = (user, mid, kind, body) => trackRest(user, 'rpc/send_to_group', { method: 'POST',
    body: { gid: group, mid, message_kind: kind, message_body: body, photo: null, sent: iso() } })
  for (let i = 0; i < 2; i++) {
    const sent = await send(users.a, message, 'check_in', { slot: 'midday', kcal: 640, items: [{ emoji: '🥗', name: 'Bowl', amount: '420 g', kcal: 640 }] })
    assert.equal(sent.status, 204, JSON.stringify(sent.json))
  }
  const inbox = await trackRest(users.b, `messages?select=*&recipient_id=eq.${users.b.id}`)
  assert.equal(inbox.json.length, 1, 'a retry arrives once')
  assert.equal(inbox.json[0].message_id.toLowerCase(), message.toLowerCase())
  assert.equal(inbox.json[0].body.items[0].name, 'Bowl')
  assert.equal((await send(users.b, id(), 'reaction', { target: message, emoji: '🔥', author: users.a.upperId })).status, 204)
  const reactions = await trackRest(users.a, `messages?select=kind,body&recipient_id=eq.${users.a.id}`)
  assert.equal(reactions.json[0].body.emoji, '🔥')
  for (const user of [users.a, users.b]) {
    assert.equal((await trackRest(user, 'rpc/leave_group', { method: 'POST', body: { gid: group } })).status, 204)
  }
  assert.deepEqual((await trackRest(users.a, 'rpc/my_groups', { method: 'POST', body: {} })).json, [])
})

test('delete_my_account removes the user and all of their data', async () => {
  for (const key of ['a', 'b']) {
    const { status } = await rest(users[key], 'rpc/delete_my_account', { method: 'POST', body: {} })
    assert.ok(status === 204 || status === 200, `delete ${key}: ${status}`)
    assert.equal((await admin(`users/${users[key].id}`)).status, 404)
  }
  for (const table of ['workout_sessions', 'set_logs', 'food_entries', 'profiles', 'sync_conflicts', 'training_plans',
    'sport_activities', 'daily_checkins']) {
    const column = table === 'profiles' ? 'id' : 'user_id'
    const rows = await serviceSelect(`${table}?select=${column}&${column}=in.(${users.a.id},${users.b.id})`)
    assert.deepEqual(rows, [], `${table} still has rows of deleted users`)
  }
})

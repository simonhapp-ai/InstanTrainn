// Row level security tests, run against the real migrations in an embedded
// Postgres (PGlite) – no Docker or Supabase CLI needed.
//
//   npm run test:rls
//
// The bootstrap below recreates the parts of Supabase the migrations rely on:
// the anon/authenticated roles, auth.users and auth.uid() (reading the JWT
// claims the same way PostgREST sets them).
import { test, before } from 'node:test'
import assert from 'node:assert/strict'
import { createDb, as as asUser, rejects } from './harness.mjs'

const USER_A = '0a000000-0000-4000-8000-00000000000a'
const USER_B = '0b000000-0000-4000-8000-00000000000b'
const BENCH = 'e1000000-0000-4000-8000-000000000001'

let db
const as = (uid, sql, params) => asUser(db, uid, sql, params)

before(async () => {
  db = await createDb()
  await db.query(`insert into auth.users (id, email, raw_user_meta_data) values
    ($1, 'a@example.test', '{"display_name":"A"}'), ($2, 'b@example.test', '{}')`, [USER_A, USER_B])

  // User A logs a workout: session → exercise → 3 sets.
  await as(USER_A, `insert into public.workout_sessions (id, user_id, started_at, focus, updated_at)
    values ('aa000000-0000-4000-8000-000000000001', $1, now() - interval '1 hour', 'push', now())`, [USER_A])
  await as(USER_A, `insert into public.workout_exercises (id, user_id, workout_id, exercise_id, position)
    values ('aa000000-0000-4000-8000-000000000002', $1, 'aa000000-0000-4000-8000-000000000001', $2, 0)`, [USER_A, BENCH])
  for (const [n, w, r] of [[1, 80, 10], [2, 80, 9], [3, 75, 10]]) {
    await as(USER_A, `insert into public.set_logs (id, user_id, workout_exercise_id, set_number, weight, reps, performed_at)
      values (gen_random_uuid(), $1, 'aa000000-0000-4000-8000-000000000002', $2, $3, $4, now())`, [USER_A, n, w, r])
  }
})

test('migrations seed the exercise library and conversion rules', async () => {
  const { rows } = await db.query('select count(*)::int as n from public.exercises')
  assert.ok(rows[0].n >= 30)
  const rules = await db.query('select count(*)::int as n from public.conversion_rules')
  assert.ok(rules.rows[0].n > 0)
})

test('system exercises are readable by anon and signed-in users', async () => {
  assert.ok((await as(null, 'select id from public.exercises')).rows.length >= 30)
  assert.ok((await as(USER_B, 'select id from public.conversion_rules')).rows.length > 0)
})

test('system data cannot be modified by users', async () => {
  await rejects(as(USER_A, `update public.exercises set name = 'Hacked' where id = $1`, [BENCH]), /permission denied/)
  await rejects(as(USER_A, `delete from public.conversion_rules`), /permission denied/)
})

test('sign-up creates a profile', async () => {
  const { rows } = await as(USER_A, 'select id, display_name from public.profiles')
  assert.deepEqual(rows, [{ id: USER_A, display_name: 'A' }])
})

test('user A can read own workouts and sets', async () => {
  assert.equal((await as(USER_A, 'select id from public.workout_sessions')).rows.length, 1)
  assert.equal((await as(USER_A, 'select id from public.set_logs')).rows.length, 3)
})

test('user B cannot read user A data', async () => {
  for (const table of ['workout_sessions', 'workout_exercises', 'set_logs', 'profiles']) {
    const { rows } = await as(USER_B, `select * from public.${table} where ${table === 'profiles' ? 'id' : 'user_id'} = $1`, [USER_A])
    assert.equal(rows.length, 0, `${table} leaked`)
  }
})

test('anon cannot read any user data', async () => {
  await rejects(as(null, 'select * from public.workout_sessions'), /permission denied/)
  await rejects(as(null, 'select * from public.set_logs'), /permission denied/)
})

test('user B cannot update or delete user A data', async () => {
  const update = await as(USER_B, `update public.set_logs set weight = 1 where user_id = $1`, [USER_A])
  assert.equal(update.affectedRows, 0)
  const del = await as(USER_B, `delete from public.workout_sessions where user_id = $1`, [USER_A])
  assert.equal(del.affectedRows, 0)
  const { rows } = await as(USER_A, 'select weight from public.set_logs order by set_number')
  assert.deepEqual(rows.map((r) => Number(r.weight)), [80, 80, 75])
})

test('users cannot write rows owned by someone else', async () => {
  await rejects(as(USER_B, `insert into public.workout_sessions (id, user_id, started_at, focus)
    values (gen_random_uuid(), $1, now(), 'push')`, [USER_A]), /row-level security/)
  await rejects(as(USER_A, `update public.workout_sessions set user_id = $1`, [USER_B]), /row-level security/)
})

test('users cannot attach children to someone else\'s parent rows', async () => {
  // B owns the set row but points it at A's workout exercise.
  await rejects(as(USER_B, `insert into public.set_logs (id, user_id, workout_exercise_id, set_number, weight, reps, performed_at)
    values (gen_random_uuid(), $1, 'aa000000-0000-4000-8000-000000000002', 4, 100, 5, now())`, [USER_B]), /row-level security/)
  await rejects(as(USER_B, `insert into public.workout_exercises (id, user_id, workout_id, exercise_id, position)
    values (gen_random_uuid(), $1, 'aa000000-0000-4000-8000-000000000001', $2, 1)`, [USER_B, BENCH]), /row-level security/)
})

test('food entries cannot reference another user\'s product', async () => {
  await as(USER_A, `insert into public.food_products (id, user_id, name, source) values
    ('aa000000-0000-4000-8000-0000000000f1', $1, 'Skyr', 'manual')`, [USER_A])
  await rejects(as(USER_B, `insert into public.food_entries (id, user_id, food_product_id, name, amount, unit, consumed_at)
    values (gen_random_uuid(), $1, 'aa000000-0000-4000-8000-0000000000f1', 'Skyr', 250, 'g', now())`, [USER_B]), /row-level security/)
  assert.equal((await as(USER_B, 'select * from public.food_products')).rows.length, 0)
})

test('upserts are idempotent and stale writes lose (last write wins)', async () => {
  const id = 'aa000000-0000-4000-8000-0000000000b1'
  const upsert = (weight, updatedAt) => as(USER_A, `insert into public.body_weight_entries (id, user_id, weight_kg, measured_at, updated_at)
    values ($1, $2, $3, now(), $4)
    on conflict (id) do update set weight_kg = excluded.weight_kg, updated_at = excluded.updated_at`, [id, USER_A, weight, updatedAt])

  await upsert(80.4, '2026-11-30T10:00:00Z')
  await upsert(80.4, '2026-11-30T10:00:00Z') // retry of the same outbox item: no duplicate
  await upsert(80.9, '2026-11-30T11:00:00Z') // newer edit wins
  await upsert(79.0, '2026-11-30T09:00:00Z') // stale edit from another device is rejected

  const { rows } = await as(USER_A, 'select weight_kg, synced_at from public.body_weight_entries where id = $1', [id])
  assert.equal(rows.length, 1)
  assert.equal(Number(rows[0].weight_kg), 80.9)
  assert.ok(rows[0].synced_at instanceof Date)
  const conflicts = await as(USER_A, 'select table_name from public.sync_conflicts where row_id = $1', [id])
  assert.deepEqual(conflicts.rows, [{ table_name: 'body_weight_entries' }])
  assert.equal((await as(USER_B, 'select * from public.sync_conflicts')).rows.length, 0)
})

test('clients cannot forge the sync cursor', async () => {
  await as(USER_A, `update public.workout_sessions set synced_at = '2000-01-01', updated_at = now()
    where id = 'aa000000-0000-4000-8000-000000000001'`)
  const { rows } = await as(USER_A, `select synced_at from public.workout_sessions where id = 'aa000000-0000-4000-8000-000000000001'`)
  assert.ok(rows[0].synced_at.getFullYear() > 2000)
})

test('service_role (server-side secret key) can read and maintain all rows', async () => {
  const { rows } = await as('service', 'select count(*)::int as n from public.set_logs')
  assert.equal(rows[0].n, 3)
  const update = await as('service', `update public.profiles set display_name = 'Admin fix' where id = $1`, [USER_A])
  assert.equal(update.affectedRows, 1)
  assert.ok((await as('service', 'select id from public.sync_metadata')).rows)
})

test('fitness profile fields are writable by the owner only', async () => {
  await as(USER_A, `update public.profiles set sex = 'male', birth_year = 1994, height_cm = 182, experience = 'one_to_three_years',
    injuries = array['knee'], sub_goals = array['core_strength'],
    strength_benchmarks = '[{"exercise_id":"E1000000-0000-4000-8000-000000000001","weight":80,"reps":8}]'::jsonb,
    endurance = '{"five_k_seconds":1500}'::jsonb, updated_at = now() where id = $1`, [USER_A])
  const { rows } = await as(USER_A, 'select experience, strength_benchmarks from public.profiles')
  assert.equal(rows[0].experience, 'one_to_three_years')
  assert.equal(rows[0].strength_benchmarks[0].weight, 80)
  const foreign = await as(USER_B, `update public.profiles set experience = 'new' where id = $1`, [USER_A])
  assert.equal(foreign.affectedRows, 0)
  await rejects(as(USER_A, `update public.profiles set experience = 'pro' where id = $1`, [USER_A]), /check constraint/)
})

test('the desired body weight is private and plausible', async () => {
  await as(USER_A, `update public.profiles set target_weight_kg = 75.5, updated_at = now() where id = $1`, [USER_A])
  assert.equal(Number((await as(USER_A, 'select target_weight_kg from public.profiles')).rows[0].target_weight_kg), 75.5)
  assert.equal((await as(USER_B, `update public.profiles set target_weight_kg = 50 where id = $1`, [USER_A])).affectedRows, 0)
  assert.equal((await as(USER_B, `select target_weight_kg from public.profiles where id = $1`, [USER_A])).rows.length, 0)
  await rejects(as(USER_A, `update public.profiles set target_weight_kg = 5 where id = $1`, [USER_A]), /check constraint/)
})

test('training plans are private to their owner', async () => {
  const plan = 'aa000000-0000-4000-8000-0000000000c1'
  await as(USER_A, `insert into public.training_plans (id, user_id, name, location, equipment, session_minutes, sub_goals,
    preferred_exercise_ids, days) values ($1, $2, 'Gym-Plan', 'gym', array['barbell'], 60, array['muscle'],
    array['e1000000-0000-4000-8000-000000000001']::uuid[],
    '[{"weekday":1,"workout":{"id":"aa000000-0000-4000-8000-0000000000c2","title":"Push","focus":"push","exercises":[]}}]'::jsonb)`, [plan, USER_A])
  assert.equal((await as(USER_A, 'select id from public.training_plans')).rows.length, 1)
  assert.equal((await as(USER_B, 'select id from public.training_plans')).rows.length, 0)
  assert.equal((await as(USER_B, `update public.training_plans set name = 'x' where id = $1`, [plan])).affectedRows, 0)
  await rejects(as(USER_B, `insert into public.training_plans (id, user_id, name, location, session_minutes)
    values (gen_random_uuid(), $1, 'x', 'gym', 60)`, [USER_A]), /row-level security/)
  await rejects(as(null, 'select * from public.training_plans'), /permission denied/)
})

test('split and adapted weeks belong to the plan owner and are validated', async () => {
  const plan = 'aa000000-0000-4000-8000-0000000000c1'
  const week = '[{"id":"aa000000-0000-4000-8000-0000000000c3","week_start":"2026-11-30T00:00:00Z","reason":"vacation","availability":[{"weekday":3,"setting":"bodyweight"}],"bodyweight_equipment":["pull_up_bar"],"session_minutes":60,"days":[],"created_at":"2026-12-01T00:00:00Z"}]'
  await as(USER_A, `update public.training_plans set split = 'arnold', week_overrides = $2::jsonb, updated_at = now() where id = $1`, [plan, week])
  const row = (await as(USER_A, 'select split, week_overrides from public.training_plans where id = $1', [plan])).rows[0]
  assert.equal(row.split, 'arnold')
  assert.equal(row.week_overrides[0].reason, 'vacation')
  assert.equal((await as(USER_B, `update public.training_plans set week_overrides = null where id = $1`, [plan])).affectedRows, 0)
  await rejects(as(USER_A, `update public.training_plans set split = 'bro_split' where id = $1`, [plan]), /check constraint/)
  await rejects(as(USER_A, `update public.training_plans set week_overrides = '{}'::jsonb where id = $1`, [plan]), /check constraint/)
  // Cleared again (the app sends explicit nulls).
  await as(USER_A, `update public.training_plans set split = null, week_overrides = null, updated_at = now() where id = $1`, [plan])
})

test('sports on the profile and plan are owner-only and validated', async () => {
  const plan = 'aa000000-0000-4000-8000-0000000000c1'
  await as(USER_A, `update public.profiles set disciplines = array['hyrox', 'running'], updated_at = now() where id = $1`, [USER_A])
  assert.deepEqual((await as(USER_A, 'select disciplines from public.profiles')).rows[0].disciplines, ['hyrox', 'running'])
  assert.equal((await as(USER_B, `update public.profiles set disciplines = array['running'] where id = $1`, [USER_A])).affectedRows, 0)
  await rejects(as(USER_A, `update public.profiles set disciplines = array['darts'] where id = $1`, [USER_A]), /check constraint/)
  await as(USER_A, `update public.training_plans set disciplines = array['running', 'strength'], updated_at = now() where id = $1`, [plan])
  assert.deepEqual((await as(USER_A, 'select disciplines from public.training_plans where id = $1', [plan])).rows[0].disciplines,
    ['running', 'strength'])
  await rejects(as(USER_A, `update public.training_plans set disciplines = array['chess'] where id = $1`, [plan]), /check constraint/)
  await as(USER_A, `update public.training_plans set disciplines = null, updated_at = now() where id = $1`, [plan])
})

test('sport activities (runs, rides, Hyrox) are private, validated and synced', async () => {
  const run = 'aa000000-0000-4000-8000-0000000000d1'
  await as(USER_A, `insert into public.sport_activities (id, user_id, discipline, title, started_at, duration_seconds,
    distance_meters, effort, blocks_completed, blocks_planned) values ($1, $2, 'running', 'Lockerer Lauf', now(), 1800, 5200, 4, 1, 1)`,
  [run, USER_A])
  const row = (await as(USER_A, 'select distance_meters, synced_at from public.sport_activities where id = $1', [run])).rows[0]
  assert.equal(row.distance_meters, 5200)
  assert.ok(row.synced_at)
  assert.equal((await as(USER_B, 'select id from public.sport_activities')).rows.length, 0)
  assert.equal((await as(USER_B, `update public.sport_activities set title = 'x' where id = $1`, [run])).affectedRows, 0)
  assert.equal((await as(USER_B, `delete from public.sport_activities where id = $1`, [run])).affectedRows, 0)
  await rejects(as(USER_B, `insert into public.sport_activities (id, user_id, discipline, title, started_at, duration_seconds)
    values (gen_random_uuid(), $1, 'running', 'x', now(), 60)`, [USER_A]), /row-level security/)
  await rejects(as(null, 'select * from public.sport_activities'), /permission denied/)
  await rejects(as(USER_A, `insert into public.sport_activities (id, user_id, discipline, title, started_at, duration_seconds)
    values (gen_random_uuid(), $1, 'darts', 'x', now(), 60)`, [USER_A]), /check constraint/)
  await rejects(as(USER_A, `insert into public.sport_activities (id, user_id, discipline, title, started_at, duration_seconds, effort)
    values (gen_random_uuid(), $1, 'running', 'x', now(), 60, 11)`, [USER_A]), /check constraint/)
  // Soft delete like every synced table.
  await as(USER_A, `update public.sport_activities set deleted_at = now(), updated_at = now() where id = $1`, [run])
})

test('daily check-ins are private, one per day and validated', async () => {
  const id = 'aa000000-0000-4000-8000-0000000000e1'
  await as(USER_A, `insert into public.daily_checkins (id, user_id, day, feeling, food) values ($1, $2, '2026-12-02', 3, null)`, [id, USER_A])
  await as(USER_A, `insert into public.daily_checkins (id, user_id, day, feeling, food, updated_at) values ($1, $2, '2026-12-02', 4, 'on_track', now() + interval '1 second')
    on conflict (id) do update set feeling = excluded.feeling, food = excluded.food, updated_at = excluded.updated_at`, [id, USER_A])
  const row = (await as(USER_A, 'select feeling, food, synced_at from public.daily_checkins where id = $1', [id])).rows[0]
  assert.equal(row.feeling, 4)
  assert.equal(row.food, 'on_track')
  assert.ok(row.synced_at)
  assert.equal((await as(USER_B, 'select id from public.daily_checkins')).rows.length, 0)
  assert.equal((await as(USER_B, `update public.daily_checkins set feeling = 1 where id = $1`, [id])).affectedRows, 0)
  await rejects(as(USER_B, `insert into public.daily_checkins (id, user_id, day, feeling) values (gen_random_uuid(), $1, '2026-12-03', 3)`, [USER_A]),
    /row-level security/)
  await rejects(as(null, 'select * from public.daily_checkins'), /permission denied/)
  await rejects(as(USER_A, `insert into public.daily_checkins (id, user_id, day, feeling) values (gen_random_uuid(), $1, '2026-12-02', 3)`, [USER_A]),
    /duplicate key/, 'one row per user and day')
  await rejects(as(USER_A, `insert into public.daily_checkins (id, user_id, day, feeling) values (gen_random_uuid(), $1, '2026-12-04', 6)`, [USER_A]),
    /check constraint/)
  await rejects(as(USER_A, `insert into public.daily_checkins (id, user_id, day, feeling) values (gen_random_uuid(), $1, 'morgen', 3)`, [USER_A]),
    /check constraint/)
  await rejects(as(USER_A, `insert into public.daily_checkins (id, user_id, day, feeling, food) values (gen_random_uuid(), $1, '2026-12-05', 3, 'pizza')`, [USER_A]),
    /check constraint/)
})

test('articles and the exercise library (German names) are public, read-only content', async () => {
  const articles = await as(null, 'select slug, title from public.articles')
  assert.ok(articles.rows.length >= 8)
  const bench = await as(null, `select display_name, needs from public.exercises where id = 'e1000000-0000-4000-8000-000000000001'`)
  assert.deepEqual(bench.rows[0], { display_name: 'Bankdrücken', needs: ['barbell', 'bench'] })
  assert.ok((await as(null, 'select count(*)::int as n from public.exercises')).rows[0].n >= 62)
  const archer = await as(null, `select display_name, needs from public.exercises where name = 'Archer Push-Up'`)
  assert.deepEqual(archer.rows[0], { display_name: 'Archer-Liegestütz', needs: [] })
  await rejects(as(USER_A, `update public.articles set title = 'x'`), /permission denied/)
})

test('anon cannot delete accounts; a user deletes only their own account', async () => {
  await rejects(as(null, 'select public.delete_my_account()'), /permission denied/)
  await as(USER_B, `insert into public.workout_sessions (id, user_id, started_at, focus) values (gen_random_uuid(), $1, now(), 'legs')`, [USER_B])

  await as(USER_A, 'select public.delete_my_account()')

  const remainingA = await db.query('select count(*)::int as n from public.set_logs where user_id = $1', [USER_A])
  assert.equal(remainingA.rows[0].n, 0)
  const users = await db.query('select id from auth.users order by email')
  assert.deepEqual(users.rows.map((r) => r.id), [USER_B])
  assert.equal((await as(USER_B, 'select * from public.workout_sessions')).rows.length, 1)
})

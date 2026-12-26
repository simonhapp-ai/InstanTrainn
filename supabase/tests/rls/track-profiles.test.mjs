// RLS tests for Track Score and profile pictures (migration 22).
import { test, before } from 'node:test'
import assert from 'node:assert/strict'
import { createDb, as as asUser, rejects } from './harness.mjs'

const id = (letter, n = 1) => `${letter.repeat(8)}-0000-4000-8000-00000000000${n}`
const [A, B, C, D] = ['a', 'b', 'c', 'd'].map((letter) => id(letter))
const GROUP = id('e')
const JPEG = '/9j/' + 'A'.repeat(200)

let db
const as = (uid, sql, params) => asUser(db, uid, sql, params)
const score = async (uid) => (await as(uid, 'select score from track.my_profile()')).rows[0].score
const send = (uid, to, n, photo = true) => as(uid, `insert into track.messages (id, sender_id, recipient_id, kind, photo_path, sent_at)
  values ($1, $2, $3, 'check_in', $4, now()) on conflict (id) do nothing`, [id('f', n), uid, to, photo ? `${uid}/${id('f', n)}.jpg` : null])

before(async () => {
  db = await createDb()
  for (const [uid, name] of [[A, 'Anna'], [B, 'Ben'], [C, 'Cem'], [D, 'Dana']]) {
    await db.query('insert into auth.users (id, email) values ($1, $2)', [uid, `${name}@example.test`])
    await as(uid, 'insert into track.profiles (id, display_name) values ($1, $2)', [uid, name])
  }
  for (const [me, other] of [[A, B], [B, C]]) {
    const code = (await as(other, 'select friend_code from track.my_profile()')).rows[0].friend_code
    await as(me, 'select * from track.add_friend($1)', [code])
  }
})

test('every photo and person is one point, retries and texts are none', async () => {
  assert.equal(await score(A), 0)
  await send(A, B, 1)
  await send(A, B, 1)
  await send(A, B, 2, false)
  assert.equal(await score(A), 1)
  // Fetched and deleted: the point stays.
  await as(B, 'delete from track.messages where recipient_id = $1', [B])
  assert.equal(await score(A), 1)
  // To a group with two others: two points.
  await as(B, 'select track.create_group($1, $2, $3)', [GROUP, 'Crew', [A, C]])
  await as(A, `select track.send_to_group($1, $2, 'check_in', '{}'::jsonb, $3, now())`, [GROUP, id('f', 5), `${A}/${id('f', 5)}.jpg`])
  assert.equal(await score(A), 3)
  assert.equal((await as(B, 'select score from track.my_friends() where id = $1', [A])).rows[0].score, 3)
})

test('nobody sets a score, not even their own', async () => {
  await rejects(as(A, 'update track.profiles set score = 999 where id = $1', [A]), /permission denied/)
  await rejects(as(A, 'select track.count_photos()'), /permission denied|trigger/)
})

test('pictures: only your own, only small JPEGs', async () => {
  const upsert = (uid, owner, image) => as(uid, `insert into track.avatars (user_id, image) values ($1, $2)
    on conflict (user_id) do update set user_id = excluded.user_id, image = excluded.image returning updated_at`, [owner, image])
  const first = (await upsert(A, A, JPEG)).rows[0].updated_at
  const second = (await upsert(A, A, JPEG + 'BB')).rows[0].updated_at
  assert.ok(second > first, 'a new version')
  await rejects(upsert(B, A, JPEG), /row-level security/)
  for (const bad of ['iVBORw0' + 'A'.repeat(200), '/9j/<script>' + 'A'.repeat(200), '/9j/' + 'A'.repeat(80_000)]) await rejects(upsert(B, B, bad), /check constraint/)
  await rejects(as(A, 'update track.avatars set updated_at = now() where user_id = $1', [A]), /permission denied/)
})

test('friends and shared groups see it, strangers and anon do not', async () => {
  const sees = async (uid) => (await as(uid, 'select user_id from track.avatars where user_id = $1', [A])).rows.length
  assert.equal(await sees(B), 1, 'friend')
  assert.equal(await sees(C), 1, 'same group')
  assert.equal(await sees(D), 0, 'stranger')
  await rejects(as(null, 'select * from track.avatars'), /permission denied/)
  await rejects(as(null, 'select * from track.my_profile()'), /permission denied/)
  assert.ok((await as(B, 'select avatar_at from track.my_friends() where id = $1', [A])).rows[0].avatar_at)
  const member = async (uid) => (await as(uid, 'select members from track.my_groups()')).rows[0].members.find((m) => m.id === A)
  assert.ok((await member(C)).avatar_at)
  // Blocked in either direction: no picture any more, also in the group.
  await as(A, 'select track.block_user($1)', [C])
  assert.equal(await sees(C), 0)
  assert.equal((await member(C)).avatar_at, null)
})

test('picture and score leave with the account', async () => {
  await db.query('delete from auth.users where id = $1', [A])
  assert.equal((await db.query('select 1 from track.avatars where user_id = $1', [A])).rows.length, 0)
})

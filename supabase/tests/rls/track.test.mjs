// RLS tests for InstanTrack's schema `track` (friends, message delivery queue, chat photos).
//
//   npm run test:rls
import { test, before } from 'node:test'
import assert from 'node:assert/strict'
import { createDb, as as asUser, rejects } from './harness.mjs'

const A = '0a000000-0000-4000-8000-0000000000a1'
const B = '0b000000-0000-4000-8000-0000000000b1'
const C = '0c000000-0000-4000-8000-0000000000c1'
const MSG = 'ad000000-0000-4000-8000-000000000001'
const PHOTO = `${A}/${MSG}.jpg`

let db
const as = (uid, sql, params) => asUser(db, uid, sql, params)
const code = async (uid) => (await as(uid, 'select friend_code from track.profiles where id = $1', [uid])).rows[0].friend_code

before(async () => {
  db = await createDb()
  await db.query(`insert into auth.users (id, email) values ($1, 'a@example.test'), ($2, 'b@example.test'), ($3, 'c@example.test')`,
    [A, B, C])
})

test('the chat bucket is private and only takes small JPEGs', async () => {
  const { rows } = await db.query(`select public, file_size_limit, allowed_mime_types from storage.buckets where id = 'track-chat'`)
  assert.deepEqual(rows[0], { public: false, file_size_limit: 524288, allowed_mime_types: ['image/jpeg'] })
})

test('everyone creates their own profile and gets a friend code', async () => {
  for (const [uid, name] of [[A, 'Anna'], [B, 'Ben'], [C, 'Cem']]) {
    await as(uid, 'insert into track.profiles (id, display_name) values ($1, $2)', [uid, name])
  }
  const codeA = await code(A)
  assert.match(codeA, /^[A-HJKMNP-Z2-9]{8}$/)
  assert.notEqual(codeA, await code(B))
  await rejects(as(B, 'insert into track.profiles (id, display_name) values ($1, $2)', [C, 'Fake']), /row-level security|duplicate key/)
  await rejects(as(A, `update track.profiles set friend_code = 'AAAAAAAA' where id = $1`, [A]), /permission denied/)
  await rejects(as(A, `insert into track.profiles (id, display_name) values ($1, '')`, [A]), /check constraint|duplicate key/)
  assert.equal((await as(A, `update track.profiles set display_name = 'Anna B.', updated_at = now() where id = $1`, [A])).affectedRows, 1)
  assert.equal((await as(B, `update track.profiles set display_name = 'x' where id = $1`, [A])).affectedRows, 0)
})

test('strangers and anon see no profiles; codes cannot be listed', async () => {
  assert.deepEqual((await as(B, 'select id from track.profiles')).rows.map((r) => r.id), [B])
  await rejects(as(null, 'select * from track.profiles'), /permission denied/)
  await rejects(as(null, 'select * from track.messages'), /permission denied/)
})

test('a friend code adds the friendship for both sides', async () => {
  const added = (await as(A, 'select * from track.add_friend($1)', [` ${(await code(B)).toLowerCase()} `])).rows
  assert.equal(added.length, 1)
  assert.equal(added[0].id, B)
  assert.equal(added[0].display_name, 'Ben')
  // Twice is fine (idempotent), from the other side too.
  assert.equal((await as(B, 'select * from track.add_friend($1)', [await code(A)])).rows[0].id, A)
  assert.deepEqual((await as(A, 'select id, display_name from track.my_friends()')).rows, [{ id: B, display_name: 'Ben' }])
  assert.deepEqual((await as(B, 'select id from track.my_friends()')).rows, [{ id: A }])
  assert.equal((await as(C, 'select id from track.my_friends()')).rows.length, 0)
  // Friends see each other's profile now, C still sees nobody.
  assert.equal((await as(B, 'select display_name from track.profiles where id = $1', [A])).rows[0].display_name, 'Anna B.')
  assert.equal((await as(C, 'select id from track.profiles where id = $1', [A])).rows.length, 0)
  await rejects(as(A, 'select * from track.add_friend($1)', ['ZZZZZZZZ']), /friend code not found/)
  await rejects(as(A, 'select * from track.add_friend($1)', [await code(A)]), /your own code/)
  await rejects(as(null, `select * from track.add_friend('AAAAAAAA')`), /permission denied/)
  await rejects(as(C, 'insert into track.friendships (user_a, user_b) values ($1, $2)', [A < C ? A : C, A < C ? C : A]), /permission denied/)
})

test('messages go only to friends, from yourself', async () => {
  await as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, photo_path, sent_at)
    values ($1, $2, $3, 'check_in', '{"slot":"morning","title":"Skyr","kcal":320}', $4, now())`, [MSG, A, B, PHOTO])
  await rejects(as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', '{"text":"hi"}', now())`, [A, C]), /row-level security/)
  await rejects(as(C, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', '{"text":"fake"}', now())`, [A, B]), /row-level security/)
  await rejects(as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'video', '{}', now())`, [A, B]), /check constraint/)
  await rejects(as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, photo_path, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', '{}', $3, now())`, [A, B, `${B}/x.jpg`]), /check constraint/)
  await rejects(as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', $3, now())`, [A, B, JSON.stringify({ text: 'x'.repeat(5000) })]), /check constraint/)
})

test('only sender and recipient see a message; nobody can edit it', async () => {
  assert.equal((await as(B, 'select id from track.messages where recipient_id = $1', [B])).rows.length, 1)
  assert.equal((await as(A, 'select id from track.messages')).rows.length, 1)
  assert.equal((await as(C, 'select id from track.messages')).rows.length, 0)
  await rejects(as(B, `update track.messages set body = '{}' where id = $1`, [MSG]), /permission denied/)
  assert.equal((await as(C, 'delete from track.messages where id = $1', [MSG])).affectedRows, 0)
})

test('chat photos: own folder to upload, sender + recipient read and delete, strangers nothing', async () => {
  await as(A, `insert into storage.objects (bucket_id, name) values ('track-chat', $1)`, [PHOTO])
  await rejects(as(A, `insert into storage.objects (bucket_id, name) values ('track-chat', $1)`, [`${B}/forged.jpg`]),
    /row-level security/)
  const visible = async (uid) => (await as(uid, `select name from storage.objects where bucket_id = 'track-chat'`)).rows.length
  assert.equal(await visible(A), 1)
  assert.equal(await visible(B), 1)
  assert.equal(await visible(C), 0)
  assert.equal((await as(C, `delete from storage.objects where name = $1`, [PHOTO])).affectedRows, 0)
})

test('the recipient fetches, then deletes photo and message (delivery queue)', async () => {
  assert.equal((await as(B, `delete from storage.objects where bucket_id = 'track-chat' and name = $1`, [PHOTO])).affectedRows, 1)
  assert.equal((await as(B, 'delete from track.messages where id = $1', [MSG])).affectedRows, 1)
  assert.equal((await as(A, 'select id from track.messages')).rows.length, 0)
})

test('expired messages disappear for the recipient; the sender cleans them up', async () => {
  const old = 'ad000000-0000-4000-8000-000000000002'
  await as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values ($1, $2, $3, 'text', '{"text":"alt"}', now())`, [old, A, B])
  await db.query(`update track.messages set expires_at = now() - interval '1 minute' where id = $1`, [old])
  assert.equal((await as(B, 'select id from track.messages')).rows.length, 0)
  assert.equal((await as(A, 'select id from track.messages where expires_at < now()')).rows.length, 1)
  assert.equal((await as(A, 'delete from track.messages where id = $1', [old])).affectedRows, 1)
})

test('photo scans: only the edge function counts, per user and for everyone', async () => {
  const claim = async (uid, user, total) =>
    (await as('service', 'select track.claim_photo_scan($1, $2, $3) as r', [uid, user, total])).rows[0].r
  assert.equal(await claim(A, 2, 10), 'ok')
  assert.equal(await claim(A, 2, 10), 'ok')
  assert.equal(await claim(A, 2, 10), 'user_limit')
  assert.equal(await claim(B, 2, 3), 'ok')
  assert.equal(await claim(B, 2, 3), 'total_limit')
  // Everyone sees only their own counter and cannot change it or book for others.
  assert.deepEqual((await as(A, 'select user_id, count from track.photo_scans')).rows, [{ user_id: A, count: 2 }])
  await rejects(as(A, 'update track.photo_scans set count = 0'), /permission denied/)
  await rejects(as(A, 'delete from track.photo_scans'), /permission denied/)
  await rejects(as(A, `insert into track.photo_scans (user_id, day, count) values ($1, '2020-01-01', 0)`, [A]), /permission denied/)
  await rejects(as(A, 'select track.claim_photo_scan($1, 99, 99)', [A]), /permission denied/)
  await rejects(as(null, 'select * from track.photo_scans'), /permission denied/)
  // Old days are cleaned up.
  await as('service', `insert into track.photo_scans (user_id, day, count) values ($1, current_date - 30, 5)`, [B])
  await claim(B, 5, 100)
  assert.equal((await as(B, 'select * from track.photo_scans')).rows.length, 1)
})

test('ending a friendship stops new messages; account deletion removes everything', async () => {
  assert.equal((await as(B, 'delete from track.friendships')).affectedRows, 1)
  await rejects(as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', '{"text":"hi"}', now())`, [A, B]), /row-level security/)
  assert.equal((await as(A, 'select id from track.profiles where id = $1', [B])).rows.length, 0)

  await as(A, 'select * from track.add_friend($1)', [await code(B)])
  await as(A, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', '{"text":"bye"}', now())`, [A, B])
  await as(A, 'select public.delete_my_account()')
  for (const table of ['track.profiles', 'track.friendships', 'track.messages']) {
    const { rows } = await db.query(`select count(*)::int as n from ${table}`)
    assert.equal(rows[0].n, table === 'track.profiles' ? 2 : 0, `${table} after delete`)
  }
  assert.equal((await db.query('select 1 from track.photo_scans where user_id = $1', [A])).rows.length, 0)
})

test('blocking ends the friendship and stops codes both ways, silently', async () => {
  // B and C are friends; C blocks B.
  await as(B, 'select * from track.add_friend($1)', [await code(C)])
  await as(B, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'text', '{"text":"spam"}', now())`, [B, C])
  await as(C, 'select track.block_user($1)', [B])
  assert.equal((await as(C, 'select id from track.my_friends()')).rows.length, 0)
  assert.equal((await as(C, 'select id from track.messages')).rows.length, 0, 'waiting text from B dropped')
  await rejects(as(B, 'select * from track.add_friend($1)', [await code(C)]), /friend code not found/)
  await rejects(as(C, 'select * from track.add_friend($1)', [await code(B)]), /friend code not found/)
  assert.equal((await as(B, 'select * from track.blocks')).rows.length, 0, 'the blocked person does not see the block')
  assert.equal((await as(C, 'select blocked_id from track.blocks')).rows[0].blocked_id, B)
  await rejects(as(C, 'insert into track.blocks (blocker_id, blocked_id) values ($1, $2)', [C, A]), /permission denied/)
  await rejects(as(C, 'select track.block_user($1)', [C]), /invalid user/)
  // Lifting the block makes the code work again.
  assert.equal((await as(C, 'delete from track.blocks where blocked_id = $1', [B])).affectedRows, 1)
  assert.equal((await as(B, 'select * from track.add_friend($1)', [await code(C)])).rows[0].id, C)
})

test('service_role maintains the track schema', async () => {
  assert.equal((await as('service', 'select count(*)::int as n from track.profiles')).rows[0].n, 2)
})

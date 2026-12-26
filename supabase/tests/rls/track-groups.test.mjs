// RLS tests for InstanTrack's group chats and reactions (schema `track`, migration 20).
import { test, before } from 'node:test'
import assert from 'node:assert/strict'
import { createDb, as as asUser, rejects } from './harness.mjs'

const uid = (n) => `${String(n).padStart(2, '0')}000000-0000-4000-8000-0000000000aa`
const [A, B, C, D] = [1, 2, 3, 4].map(uid)
const G = '9a000000-0000-4000-8000-000000000001'
const M = 'ad000000-0000-4000-8000-000000000011'
const PHOTO = `${A}/${M}.jpg`

let db
const as = (user, sql, params) => asUser(db, user, sql, params)
const count = async (sql, params) => (await db.query(sql, params)).rows[0].n
const send = (user, mid, kind = 'text', body = { text: 'hi' }, photo = null, gid = G) =>
  as(user, 'select track.send_to_group($1, $2, $3, $4, $5, now())', [gid, mid, kind, JSON.stringify(body), photo])
const befriend = (a, b) => db.query('insert into track.friendships (user_a, user_b) values (least($1::uuid, $2::uuid), greatest($1::uuid, $2::uuid)) on conflict do nothing', [a, b])

before(async () => {
  db = await createDb()
  for (const [id, name] of [[A, 'Anna'], [B, 'Ben'], [C, 'Cem'], [D, 'Dana']]) {
    await db.query('insert into auth.users (id) values ($1)', [id])
    await db.query('insert into track.profiles (id, display_name) values ($1, $2)', [id, name])
  }
  // A knows B and C; B and C do not know each other. D knows only B.
  await befriend(A, B)
  await befriend(A, C)
  await befriend(B, D)
})

test('a group takes only friends, and a retry creates it once', async () => {
  await rejects(as(A, 'select track.create_group($1, $2, $3)', [G, 'Team', [B, D]]), /only friends/)
  await rejects(as(A, 'select track.create_group($1, $2, $3)', [G, 'Team', []]), /needs people/)
  await rejects(as(A, 'select track.create_group($1, $2, $3)', [G, '  ', [B]]), /check constraint/)
  await rejects(as(null, 'select track.create_group($1, $2, $3)', [G, 'Team', [B]]), /permission denied/)
  assert.equal(await count('select count(*)::int as n from track.groups'), 0)
  for (let i = 0; i < 2; i++) await as(A, 'select track.create_group($1, $2, $3)', [G, ' Team ', [B, C, C]])
  await rejects(as(D, 'select track.create_group($1, $2, $3)', [G, 'Kapern', [B]]), /group exists/)
  const mine = (await as(C, 'select * from track.my_groups()')).rows
  assert.equal(mine.length, 1)
  assert.equal(mine[0].name, 'Team')
  assert.equal(mine[0].owner_id, A)
  assert.deepEqual(mine[0].members.map((m) => m.display_name).sort(), ['Anna', 'Ben', 'Cem'])
  assert.equal((await as(D, 'select * from track.my_groups()')).rows.length, 0)
})

test('the tables and helpers are closed: only the functions work', async () => {
  for (const table of ['groups', 'group_members']) {
    await rejects(as(A, `select * from track.${table}`), /permission denied/)
    await rejects(as(A, `delete from track.${table}`), /permission denied/)
  }
  await rejects(as(D, 'insert into track.group_members (group_id, user_id) values ($1, $2)', [G, D]), /permission denied/)
  await rejects(as(D, 'select track.join_people($1, $2)', [G, [D]]), /permission denied/)
  await rejects(as(D, 'select track.add_to_group($1, $2)', [G, [B]]), /not a member/)
  await rejects(as(D, 'select track.rename_group($1, $2)', [G, 'x']), /not a member/)
  await rejects(as(null, 'select * from track.my_groups()'), /permission denied/)
})

test('a message reaches every other member once, strangers cannot send', async () => {
  await rejects(send(D, M), /not a member/)
  await rejects(send(A, M, 'video'), /check constraint/)
  await rejects(send(A, M, 'check_in', {}, `${B}/${M}.jpg`), /check constraint/)
  for (let i = 0; i < 2; i++) await send(A, M, 'check_in', { slot: 'morning', kcal: 320 }, PHOTO)
  for (const user of [B, C]) {
    const inbox = (await as(user, 'select group_id, message_id, sender_id, photo_path from track.messages where recipient_id = $1', [user])).rows
    assert.deepEqual(inbox, [{ group_id: G, message_id: M, sender_id: A, photo_path: PHOTO }])
  }
  assert.equal((await as(D, 'select id from track.messages')).rows.length, 0)
  // Nobody forges a group row directly – not even to a friend.
  await rejects(as(D, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at, group_id, message_id)
    values (gen_random_uuid(), $1, $2, 'text', '{}', now(), $3, gen_random_uuid())`, [D, B, G]), /row-level security/)
})

test('one photo for everyone: it stays until the last member fetched it', async () => {
  await as(A, `insert into storage.objects (bucket_id, name) values ('track-chat', $1)`, [PHOTO])
  const seen = async (user) => (await as(user, `select name from storage.objects where bucket_id = 'track-chat'`)).rows.length
  assert.deepEqual([await seen(B), await seen(C), await seen(D)], [1, 1, 0])
  const remove = async (user) => (await as(user, 'delete from storage.objects where name = $1', [PHOTO])).affectedRows
  assert.equal(await remove(D), 0, 'stranger')
  assert.equal(await remove(B), 0, 'C still needs it')
  await as(B, 'delete from track.messages where recipient_id = $1', [B])
  assert.equal(await seen(B), 0)
  assert.equal(await remove(C), 1)
  await as(C, 'delete from track.messages where recipient_id = $1', [C])
  assert.equal(await count('select count(*)::int as n from track.messages'), 0)
})

test('reactions travel like messages, directly and in a group', async () => {
  const body = { target: M, emoji: '🔥', author: A }
  await send(B, 'ad000000-0000-4000-8000-000000000012', 'reaction', body)
  assert.equal((await as(A, 'select body from track.messages where recipient_id = $1', [A])).rows[0].body.emoji, '🔥')
  assert.equal((await as(C, 'select kind from track.messages where recipient_id = $1', [C])).rows[0].kind, 'reaction')
  await as(B, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'reaction', $3, now())`, [B, A, JSON.stringify(body)])
  await rejects(as(B, `insert into track.messages (id, sender_id, recipient_id, kind, body, sent_at)
    values (gen_random_uuid(), $1, $2, 'reaction', $3, now())`, [B, C, JSON.stringify(body)]), /row-level security/)
  await db.query('delete from track.messages')
})

test('blocking inside a group stops messages both ways and is never revealed', async () => {
  await send(B, 'ad000000-0000-4000-8000-000000000013')
  await as(C, 'select track.block_user($1)', [B])
  assert.equal((await as(C, 'select id from track.messages where recipient_id = $1', [C])).rows.length, 0, 'waiting one dropped')
  await db.query('delete from track.messages')
  await send(B, 'ad000000-0000-4000-8000-000000000014')
  await send(C, 'ad000000-0000-4000-8000-000000000015')
  const { rows } = await db.query('select sender_id, recipient_id from track.messages order by sender_id')
  assert.deepEqual(rows, [{ sender_id: B, recipient_id: A }, { sender_id: C, recipient_id: A }])
  await db.query('delete from track.messages')
  // Nobody brings the two together in a new group.
  await rejects(as(A, 'select track.create_group($1, $2, $3)', ['9a000000-0000-4000-8000-000000000002', 'Neu', [B, C]]), /cannot be added/)
})

test('members add their own friends, up to 10 people', async () => {
  await rejects(as(A, 'select track.add_to_group($1, $2)', [G, [D]]), /only friends/)
  await as(B, 'select track.add_to_group($1, $2)', [G, [D]])
  assert.equal((await as(D, 'select * from track.my_groups()')).rows[0].members.length, 4)
  const extra = Array.from({ length: 7 }, (_, i) => uid(20 + i))
  for (const id of extra) {
    await db.query('insert into auth.users (id) values ($1)', [id])
    await db.query('insert into track.profiles (id, display_name) values ($1, $2)', [id, 'Extra'])
    await befriend(A, id)
  }
  await rejects(as(A, 'select track.add_to_group($1, $2)', [G, extra]), /group is full/)
  assert.equal(await count('select count(*)::int as n from track.group_members where group_id = $1', [G]), 4, 'all or nothing')
  await as(A, 'select track.add_to_group($1, $2)', [G, extra.slice(0, 6)])
  assert.equal(await count('select count(*)::int as n from track.group_members where group_id = $1', [G]), 10)
  for (const id of extra) await db.query('delete from auth.users where id = $1', [id])
})

test('leaving, removing, owner handover and account deletion', async () => {
  await rejects(as(B, 'select track.leave_group($1, $2)', [G, D]), /only the owner/)
  await send(A, 'ad000000-0000-4000-8000-000000000016')
  await as(A, 'select track.leave_group($1, $2)', [G, D])
  assert.equal((await as(D, 'select id from track.messages')).rows.length, 0, 'waiting messages leave with the member')
  await as(B, 'select track.rename_group($1, $2)', [G, 'Dream-Team'])
  // The owner deletes the account: the group lives on with the longest member.
  await as(A, 'select public.delete_my_account()')
  const group = (await as(B, 'select * from track.my_groups()')).rows[0]
  assert.equal(group.name, 'Dream-Team')
  assert.notEqual(group.owner_id, A)
  assert.ok([B, C].includes(group.owner_id))
  assert.deepEqual(group.members.map((m) => m.id).sort(), [B, C])
  await as(B, 'select track.leave_group($1)', [G])
  await as(C, 'select track.leave_group($1)', [G])
  assert.equal(await count('select count(*)::int as n from track.groups'), 0, 'an empty group is gone')
})

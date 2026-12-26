// Clean-up of InstanTrack's delivery queue (migration 21).
import { test, before } from 'node:test'
import assert from 'node:assert/strict'
import { createDb, as as asUser, rejects } from './harness.mjs'

const A = '0a000000-0000-4000-8000-0000000000a1'
const B = '0b000000-0000-4000-8000-0000000000b1'
const id = (n) => `ad000000-0000-4000-8000-0000000000${n}`
const photo = (n) => `${A}/${id(n)}.jpg`
let db
const as = (uid, sql, params) => asUser(db, uid, sql, params)

before(async () => {
  db = await createDb()
  await db.query('insert into auth.users (id) values ($1), ($2)', [A, B])
  // 10 waits for days, 11 has 90 minutes left, 12 is over; 13 is a photo without a message, 14 a fresh upload.
  for (const [n, left] of [[10, '5 days'], [11, '90 minutes'], [12, '-1 minute']]) {
    await db.query(`insert into track.messages (id, sender_id, recipient_id, kind, photo_path, sent_at, expires_at)
      values ($1, $2, $3, 'check_in', $4, now(), now() + $5::interval)`, [id(n), A, B, photo(n), left])
  }
  for (const [n, age] of [[10, '2 days'], [11, '7 days'], [12, '7 days'], [13, '3 hours'], [14, '5 minutes']]) {
    await db.query(`insert into storage.objects (bucket_id, name, created_at, updated_at)
      values ('track-chat', $1, now() - $2::interval, now() - $2::interval)`, [photo(n), age])
  }
})

test('rows go before 7 days are over, waiting ones stay', async () => {
  assert.equal((await as('service', 'select track.clean_up_messages() as n')).rows[0].n, 2)
  assert.deepEqual((await db.query('select id from track.messages')).rows, [{ id: id(10) }])
})

test('only photos without a message are listed, fresh uploads are left alone', async () => {
  const { rows } = await as('service', 'select track.orphaned_photos(100) as name')
  assert.deepEqual(rows.map((r) => r.name).sort(), [photo(11), photo(12), photo(13)])
  assert.equal((await as('service', 'select track.orphaned_photos(1) as name')).rows.length, 1)
})

test('people cannot call any of it', async () => {
  for (const uid of [A, null]) {
    await rejects(as(uid, 'select track.clean_up_messages()'), /permission denied/)
    await rejects(as(uid, 'select track.orphaned_photos(10)'), /permission denied/)
    await rejects(as(uid, `select track.check_cleanup_token('x')`), /permission denied/)
  }
})

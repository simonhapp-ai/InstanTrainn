import { test } from 'node:test'
import assert from 'node:assert/strict'
import { cleanUp, LIMITS, looksLikeToken } from './cleanup.ts'

test('only the 64 hex characters of the vault token are looked up', () => {
  assert.ok(looksLikeToken('0af9'.repeat(16)))
  for (const token of [null, '', 'abc', '0af9'.repeat(17), 'Z'.repeat(64)]) assert.equal(looksLikeToken(token), false)
})

test('deletes batch by batch until nothing is left', async () => {
  let files = Array.from({ length: 250 }, (_, i) => `a/${i}.jpg`)
  const removed = await cleanUp({
    find: async (max) => files.slice(0, max),
    remove: async (paths) => { files = files.filter((f) => !paths.includes(f)); return paths.length },
  })
  assert.equal(removed, 250)
  assert.equal(files.length, 0)
})

test('never loops when storage refuses, and stops after a fixed number of rounds', async () => {
  let calls = 0
  const full = Array.from({ length: LIMITS.batch }, (_, i) => `a/${i}.jpg`)
  assert.equal(await cleanUp({ find: async () => full, remove: async () => { calls++; return 0 } }), 0)
  assert.equal(calls, 1)
  assert.equal(await cleanUp({ find: async () => full, remove: async (p) => p.length }), LIMITS.batch * LIMITS.rounds)
})

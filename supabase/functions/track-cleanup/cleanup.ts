// Pure part of track-cleanup (tested in Node).

export interface PhotoStorage {
  /** Paths of photos no waiting message needs, at most `max`. */
  find(max: number): Promise<string[]>
  /** Deletes them, returns how many are really gone. */
  remove(paths: string[]): Promise<number>
}

export const LIMITS = { batch: 100, rounds: 10 }

/** 64 hex characters (see migration 21) – anything else never reaches the database. */
export function looksLikeToken(token: string | null): token is string {
  return token !== null && /^[0-9a-f]{64}$/.test(token)
}

/** Deletes in batches; stops when nothing is left or nothing could be deleted (the next hour tries again). */
export async function cleanUp(storage: PhotoStorage): Promise<number> {
  let total = 0
  for (let round = 0; round < LIMITS.rounds; round++) {
    const paths = await storage.find(LIMITS.batch)
    if (paths.length === 0) break
    const removed = await storage.remove(paths)
    total += removed
    if (removed === 0 || paths.length < LIMITS.batch) break
  }
  return total
}

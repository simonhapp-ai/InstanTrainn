// track-cleanup – deletes chat photos no waiting message needs any more (InstanTrack).
//
// Called every hour by pg_cron (migration 21) with a random token from the vault in `x-cleanup-token`.
// No user and no API key is involved, so `auth: 'none'` + our own check of that token. It takes no input
// and only says how many files it deleted; paths (they contain user ids) are never logged.

import { withSupabase } from 'npm:@supabase/server@1'
import { cleanUp, looksLikeToken } from './cleanup.ts'

const BUCKET = 'track-chat'

export default {
  fetch: withSupabase({ auth: 'none', errors: { detailed: false } }, async (req, ctx) => {
    if (req.method !== 'POST') return Response.json({ success: false }, { status: 405 })
    const token = req.headers.get('x-cleanup-token')
    if (!looksLikeToken(token)) return Response.json({ success: false }, { status: 401 })

    const track = ctx.supabaseAdmin.schema('track')
    const check = await track.rpc('check_cleanup_token', { token })
    if (check.error) {
      console.error('track-cleanup: token check failed', check.error.code)
      return Response.json({ success: false }, { status: 503 })
    }
    if (check.data !== true) return Response.json({ success: false }, { status: 401 })

    try {
      const removed = await cleanUp({
        async find(max) {
          const { data, error } = await track.rpc('orphaned_photos', { max_count: max })
          if (error) throw new Error(`find ${error.code}`)
          return (data ?? []) as string[]
        },
        async remove(paths) {
          const { data, error } = await ctx.supabaseAdmin.storage.from(BUCKET).remove(paths)
          if (error) throw new Error('remove')
          return data?.length ?? 0
        },
      })
      return Response.json({ success: true, removed })
    } catch (error) {
      console.error('track-cleanup:', error instanceof Error ? error.message : 'unknown')
      return Response.json({ success: false }, { status: 500 })
    }
  }),
}

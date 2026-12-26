// food-photo – what is on a food photo, or what somebody said they ate, and roughly how much (InstanTrack).
//
// POST /functions/v1/food-photo   { "image": "<base64 JPEG ≤ 380 KB, no metadata>" } or { "text": "Zwei Brote mit …" }
// -> { "success": true, "model": "…", "foods": [{ "name", "grams", "min", "max", "sure", "kcal", "protein", "carbs", "fat" }] }
// -> { "success": false, "error": { "code": "…", "message": "…" } }
//
// Gemma 4 on Cloudflare Workers AI. Signed-in users only, with their consent (asked in the app). The photo or text is passed
// on and forgotten: nothing is stored or logged, only a counter per user and day. Every failure is fine for the app –
// it says why there is no result. There is no weaker AI behind this one.

import { fromSupabaseUrl, withSupabase } from 'npm:@supabase/server@1'
import { AIError, loadConfiguration, recognize } from './cloudflare.ts'
import { LIMITS, validateFoods, validateRequest } from './validate.ts'

const config = loadConfiguration((key) => Deno.env.get(key))

function failure(status: number, code: string, message: string): Response {
  return Response.json({ success: false, error: { code, message } }, { status })
}

export default {
  fetch: withSupabase(
    {
      auth: 'user',
      issuer: fromSupabaseUrl(Deno.env.get('SUPABASE_URL')!),
      errors: { detailed: false },
    },
    async (req, ctx) => {
      if (req.method !== 'POST') return failure(405, 'method_not_allowed', 'Use POST.')
      const userId = ctx.userClaims?.id
      if (!userId) return failure(401, 'unauthorized', 'Sign in first.')
      if (Number(req.headers.get('content-length') ?? 0) > LIMITS.maxBody) return failure(413, 'invalid_request', 'Request is too large.')

      let body: unknown
      try {
        const text = await req.text()
        if (text.length > LIMITS.maxBody) return failure(413, 'invalid_request', 'Request is too large.')
        body = JSON.parse(text)
      } catch {
        return failure(400, 'invalid_request', 'Body must be JSON.')
      }
      const request = validateRequest(body)
      if (!request.ok) return failure(400, 'invalid_request', request.error)
      if (!config) return failure(503, 'ai_unavailable', 'Photo recognition is not configured.')

      const { data: claim, error } = await ctx.supabaseAdmin.schema('track').rpc('claim_photo_scan', {
        uid: userId,
        user_limit: config.userDailyLimit,
        total_limit: config.totalDailyLimit,
      })
      if (error) {
        console.error('food-photo: quota check failed', error.code)
        return failure(503, 'ai_unavailable', 'Photo recognition is not available.')
      }
      if (claim !== 'ok') return failure(429, 'daily_limit', 'No scans left for today.')

      try {
        const foods = validateFoods(await recognize(request.value, config), 'text' in request.value ? request.value.text : undefined)
        if (!foods.ok) return failure(502, 'ai_invalid_response', foods.error)
        return Response.json({ success: true, model: config.model, foods: foods.value })
      } catch (error) {
        if (error instanceof AIError) return failure(error.status, error.code, error.message)
        console.error('food-photo: unexpected error', error instanceof Error ? error.name : 'unknown')
        return failure(500, 'internal_error', 'Something went wrong.')
      }
    },
  ),
}

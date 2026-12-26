// How good is the photo recognition? Real meals against the deployed `food-photo` – run before and after every prompt or
// model change:   npm run eval:food            (all photos)   |   npm run eval:food -- curry pasta
//
// food-eval/ (git-ignored, private photos): <name>.jpg (≤ 380 KB) and expected.json
//   { "curry": { "kcal": [800, 1000], "foods": ["reis", "hähnchen|ente", "soße|curry"] } }
// Instead of a photo an entry can have "text": what somebody said.
// "foods" are regular expressions, each must match one recognised name. Best with weighed meals.
// Uses one temporary user (deleted at the end); the photos go to our server and Cloudflare like in the app.
import { existsSync, readFileSync } from 'node:fs'
import { randomBytes } from 'node:crypto'

const read = (path) => readFileSync(new URL(`../../../${path}`, import.meta.url))
const env = Object.fromEntries(read('.env').toString().split('\n').filter((line) => /^[A-Z_]+=/.test(line))
  .map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1).trim()]))
const { SUPABASE_URL: base, SUPABASE_PUBLISHABLE_KEY: key, SUPABASE_SECRET_KEY: secret } = env
const expected = JSON.parse(read('food-eval/expected.json'))
const names = process.argv.slice(2).length ? process.argv.slice(2) : Object.keys(expected)
if (names.length > 20) throw new Error('At most 20 meals per run (daily limit of one account).')

const admin = { apikey: secret, Authorization: `Bearer ${secret}`, 'Content-Type': 'application/json' }
const headers = { apikey: key, 'Content-Type': 'application/json' }
const email = `instantrain-smoke-eval-${randomBytes(4).toString('hex')}@example.com`
const password = randomBytes(18).toString('base64url')
const user = await (await fetch(`${base}/auth/v1/admin/users`, { method: 'POST', headers: admin, body: JSON.stringify({ email, password, email_confirm: true }) })).json()

let good = 0
try {
  const signIn = await fetch(`${base}/auth/v1/token?grant_type=password`, { method: 'POST', headers, body: JSON.stringify({ email, password }) })
  const { access_token: token } = await signIn.json()
  const check = async (name) => {
    const text = expected[name]?.text
    if (!expected[name] || (!text && !existsSync(new URL(`../../../food-eval/${name}.jpg`, import.meta.url)))) return `? ${name}: photo or expectation missing`
    const response = await fetch(`${base}/functions/v1/food-photo`, {
      method: 'POST',
      headers: { ...headers, Authorization: `Bearer ${token}` },
      body: JSON.stringify(text ? { text } : { image: read(`food-eval/${name}.jpg`).toString('base64') }),
    })
    const answer = await response.json()
    if (!answer.success) return `✖ ${name}: HTTP ${response.status} ${answer.error?.code ?? ''}`
    const sure = answer.foods.filter((food) => food.sure)
    const kcal = Math.round(sure.reduce((sum, food) => sum + (food.grams * (food.kcal ?? 0)) / 100, 0))
    const [low, high] = expected[name].kcal
    const missing = expected[name].foods.filter((food) => !answer.foods.some((seen) => new RegExp(food, 'i').test(seen.name)))
    const ok = missing.length === 0 && kcal >= low && kcal <= high
    if (ok) good++
    const list = answer.foods.map((food) => `${food.sure ? '' : '(?) '}${food.name} ${food.grams} g × ${food.kcal ?? '?'}`).join(', ')
    return `${ok ? '✔' : '✖'} ${name}: ${kcal} kcal (expected ${low}–${high})${missing.length ? `, missing ${missing.join(', ')}` : ''}\n    ${list}`
  }
  // Three at a time: quick, without hammering the model.
  for (let i = 0; i < names.length; i += 3) console.log((await Promise.all(names.slice(i, i + 3).map(check))).join('\n'))
  console.log(`${good} of ${names.length} right`)
} finally {
  if (user.id) await fetch(`${base}/auth/v1/admin/users/${user.id}`, { method: 'DELETE', headers: admin })
}

// How far off are the amounts? Weighed plates (Nutrition5k, CC BY 4.0, see food-eval/nutrition5k/QUELLE.txt) against the
// deployed `food-photo`:   npm run eval:weighed -- <label> [tune|check|all] [rounds]
//
// food-eval/nutrition5k/ (git-ignored): n5k-01.jpg … and truth.json (kcal, grams, macros, parts). Prompt changes may only look at
// "tune"; "check" shows whether they really help. Answers are kept in result-<label>.json; compare two runs with
//   npm run eval:weighed -- --compare <label> <label>
// PARALLEL=1 measures the answer time one person sees (ten at once make each other wait).
// One temporary user per 15 photos (deleted at the end); the photos go to our server and Cloudflare like in the app.
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { randomBytes } from 'node:crypto'

const root = new URL('../../../', import.meta.url)
const folder = new URL('food-eval/nutrition5k/', root)
const truth = JSON.parse(readFileSync(new URL('truth.json', folder)))
const file = (label) => new URL(`result-${label.replace(/[^\w-]/g, '')}.json`, folder)

const median = (list) => { const s = [...list].sort((a, b) => a - b); return s.length ? (s[(s.length - 1) >> 1] + s[s.length >> 1]) / 2 : NaN }
const percent = (value) => `${value >= 0 ? '+' : ''}${Math.round(value * 100)} %`

/** Like the app: only what the AI is sure about counts. */
function sums(foods) {
  const sure = foods.filter((food) => food.sure)
  const add = (value) => sure.reduce((sum, food) => sum + value(food), 0)
  return { grams: add((f) => f.grams), kcal: add((f) => (f.grams * (f.kcal ?? 0)) / 100), min: add((f) => f.min ?? f.grams), max: add((f) => f.max ?? f.grams) }
}

function report(results, which) {
  const rows = Object.entries(results).filter(([name]) => which === 'all' || truth[name].set === which)
    .flatMap(([name, rounds]) => rounds.filter(Boolean).map((foods) => ({ name, t: truth[name], s: sums(foods) })))
  const line = (label, list) => {
    if (!list.length) return
    const grams = list.map((r) => r.s.grams / r.t.grams - 1), kcal = list.map((r) => r.s.kcal / r.t.kcal - 1)
    const within = (values, limit) => `${Math.round((values.filter((v) => Math.abs(v) <= limit).length / values.length) * 100)} %`
    console.log(`${label.padEnd(22)} n=${String(list.length).padStart(2)}  grams: typical ${percent(median(grams)).padStart(6)}, off by ${percent(median(grams.map(Math.abs)))}`
      + `  |  kcal: typical ${percent(median(kcal)).padStart(6)}, off by ${percent(median(kcal.map(Math.abs)))}, within 25 %: ${within(kcal, 0.25)}`
      + `  |  weight in min–max: ${Math.round((list.filter((r) => r.s.min <= r.t.grams && r.t.grams <= r.s.max).length / list.length) * 100)} %`)
  }
  line(which, rows)
  line('  small  (< 200 g)', rows.filter((r) => r.t.grams < 200))
  line('  medium (200–350 g)', rows.filter((r) => r.t.grams >= 200 && r.t.grams < 350))
  line('  big    (≥ 350 g)', rows.filter((r) => r.t.grams >= 350))
  const pairs = Object.entries(results).filter(([name, r]) => (which === 'all' || truth[name].set === which) && r.filter(Boolean).length > 1).map(([, r]) => r.filter(Boolean).map((f) => sums(f).kcal))
  if (pairs.length) console.log(`  same photo twice: kcal differ by ${percent(median(pairs.map(([a, b]) => Math.abs(a - b) / Math.max(1, (a + b) / 2))))} (typical), most ${percent(Math.max(...pairs.map(([a, b]) => Math.abs(a - b) / Math.max(1, (a + b) / 2))))}`)
}

const args = process.argv.slice(2)
if (args[0] === '--compare') {
  for (const label of args.slice(1)) {
    console.log(`\n== ${label}`)
    const results = JSON.parse(readFileSync(file(label)))
    for (const which of ['tune', 'check', 'all']) report(results, which)
  }
  process.exit()
}

const [label = 'run', which = 'all', rounds = '1'] = args
const env = Object.fromEntries(readFileSync(new URL('.env', root)).toString().split('\n').filter((line) => /^[A-Z_]+=/.test(line))
  .map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1).trim()]))
const { SUPABASE_URL: base, SUPABASE_PUBLISHABLE_KEY: key, SUPABASE_SECRET_KEY: secret } = env
const admin = { apikey: secret, Authorization: `Bearer ${secret}`, 'Content-Type': 'application/json' }
const headers = { apikey: key, 'Content-Type': 'application/json' }
// The function itself gives up after 20 s; a request that never answers must not stop the whole run.
const post = async (url, headers, body) => { const r = await fetch(url, { method: 'POST', headers, body: JSON.stringify(body), signal: AbortSignal.timeout(40_000) }); return { status: r.status, json: await r.json() } }

const names = Object.keys(truth).filter((name) => (!process.env.ONLY || process.env.ONLY.split(',').includes(name)) && (which === 'all' || truth[name].set === which) && existsSync(new URL(`${name}.jpg`, folder)))
const jobs = Array.from({ length: Math.min(3, Number(rounds) || 1) }, (_, round) => names.map((name) => ({ name, round }))).flat()
const results = Object.fromEntries(names.map((name) => [name, []]))
const users = [], answeredBy = {}
try {
  for (let i = 0; i < Math.ceil(jobs.length / 15); i++) {
    const [email, password] = [`instantrain-smoke-eval-${randomBytes(4).toString('hex')}@example.com`, randomBytes(18).toString('base64url')]
    const user = (await post(`${base}/auth/v1/admin/users`, admin, { email, password, email_confirm: true })).json
    users.push({ id: user.id })
    users[i].token = (await post(`${base}/auth/v1/token?grant_type=password`, headers, { email, password })).json.access_token
  }
  const failed = []
  let next = 0
  const seconds = [], models = {}
  await Promise.all(Array.from({ length: Number(process.env.PARALLEL) || 5 }, async () => {
    while (next < jobs.length) {
      const index = next++, { name, round } = jobs[index]
      const image = readFileSync(new URL(`${name}.jpg`, folder)).toString('base64')
      const started = Date.now()
      const { status, json } = await post(`${base}/functions/v1/food-photo`, { ...headers, Authorization: `Bearer ${users[Math.floor(index / 15)].token}` }, { image })
        .catch((error) => ({ status: 0, json: { error: { code: String(error.cause?.code ?? error.name) } } }))
      seconds.push((Date.now() - started) / 1000)
      if (process.env.PARALLEL === '1') console.log(`${name}: ${seconds.at(-1).toFixed(1)} s`)
      // The first model may have given up: only its own answers say something about it.
      if (json.success && round === 0) answeredBy[name] = json.model.split('/').at(-1)
      if (json.success) models[json.model] = (models[json.model] ?? 0) + 1
      if (json.success) results[name][round] = json.foods; else failed.push(`${name}: HTTP ${status} ${json.error?.code ?? ''}`)
    }
  }))
  writeFileSync(file(label), JSON.stringify(results, null, 1))
  console.log(`answer time: typical ${median(seconds).toFixed(1)} s, longest ${Math.max(...seconds).toFixed(1)} s`)
  console.log(`answered by: ${Object.entries(models).map(([model, count]) => `${model} ${count}×`).join(', ')}`)
  if (failed.length) console.log(`failed: ${failed.join(', ')}`)
} finally {
  for (const user of users.filter((user) => user.id)) {
    const { ok, status } = await fetch(`${base}/auth/v1/admin/users/${user.id}`, { method: 'DELETE', headers: admin })
    if (!ok) console.log(`temporary user ${user.id} was not deleted (HTTP ${status})`)
  }
}
for (const name of names) {
  const [t, first] = [truth[name], results[name].find(Boolean)]
  if (!first) continue
  const s = sums(first)
  console.log(`${name} ${t.set.padEnd(5)} ${(answeredBy[name] ?? '').padEnd(18)} ${String(Math.round(s.kcal)).padStart(4)} of ${String(t.kcal).padStart(4)} kcal, ${String(s.grams).padStart(3)} of ${String(t.grams).padStart(3)} g`
    + `\n   AI:    ${first.map((f) => `${f.sure ? '' : '(?) '}${f.name} ${f.grams}×${f.kcal ?? '?'}`).join(', ')}\n   truth: ${t.parts.map(([n, g, k]) => `${n} ${g}×${Math.round((k / Math.max(1, g)) * 100)}`).join(', ')}`)
}
console.log()
for (const group of which === 'all' ? ['tune', 'check', 'all'] : [which]) report(results, group)

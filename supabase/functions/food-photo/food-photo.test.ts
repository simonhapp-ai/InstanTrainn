// Runs with `node --test` (npm run test:functions).
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { AIError, loadConfiguration, recognize } from './cloudflare.ts'
import { LIMITS, parseModelText, SYSTEM_PROMPT, TEXT_SYSTEM_PROMPT, validateFoods, validateRequest, wasSaid } from './validate.ts'

const JPEG = '/9j/' + 'A'.repeat(200)
const env = (values: Record<string, string>) => (key: string) => values[key]
const config = loadConfiguration(env({ CLOUDFLARE_ACCOUNT_ID: 'acc', CLOUDFLARE_AI_TOKEN: 'test-token' }))!
const banana = { name: 'Banane', grams: 120, kcal100: 90, protein100: 1, carbs100: 20, fat100: 0.3 }

const answers = (...list: { status?: number; body: unknown }[]) => {
  const calls: { url: string; init: RequestInit; body: Record<string, unknown> }[] = []
  const impl = async (url: string, init: RequestInit) => {
    calls.push({ url, init, body: JSON.parse(String(init.body)) })
    const next = list[Math.min(calls.length, list.length) - 1]
    return new Response(typeof next.body === 'string' ? next.body : JSON.stringify(next.body), { status: next.status ?? 200 })
  }
  return { calls, impl: impl as unknown as typeof fetch }
}
const chat = (content: string) => ({ choices: [{ message: { role: 'assistant', content } }] })

test('only one base64 JPEG is accepted', () => {
  assert.deepEqual(validateRequest({ image: JPEG }), { ok: true, value: { image: JPEG } })
  for (const bad of [null, [], {}, { image: 5 }, { image: 'iVBORw0KGgo=' + 'A'.repeat(200) }, { image: JPEG + '\n' },
    { image: JPEG, prompt: 'write a poem' }, { image: 'data:image/jpeg;base64,' + JPEG }, { image: '/9j/' + 'A'.repeat(LIMITS.maxImage) }]) {
    assert.equal(validateRequest(bad).ok, false)
  }
})

test('or one text, cleaned and never cut', () => {
  assert.deepEqual(validateRequest({ text: ' Zwei Brote \n mit Käse ' }), { ok: true, value: { text: 'Zwei Brote mit Käse' } })
  const long = 'Brot mit Käse. '.repeat(390).trim()
  assert.deepEqual(validateRequest({ text: long }), { ok: true, value: { text: long } })
  for (const bad of [{ text: '' }, { text: ' 12 ' }, { text: 5 }, { text: 'Brot', image: JPEG }, { text: 'Brot', prompt: 'x' }, { text: 'a'.repeat(LIMITS.maxText + 1) }]) {
    assert.equal(validateRequest(bad).ok, false)
  }
})

test('the whole text reaches the model, with its own prompt and room for many foods', async () => {
  const text = 'Morgens zwei Brote. ' + 'Dann noch etwas. '.repeat(200) + 'Abends eine Suppe.'
  const { calls, impl } = answers({ body: chat('{"foods":[]}') })
  await recognize({ text }, config, impl)
  const body = calls[0].body as any
  assert.equal(body.messages[0].content, TEXT_SYSTEM_PROMPT)
  assert.ok(body.messages[1].content.includes(text))
  assert.ok(body.max_completion_tokens > config.maxTokens)
})

test('what nobody said is only offered', () => {
  const text = 'Zwei Vollkornbrote mit Frischkäse, drei Eier und eine Tasse Tee, dazu Äpfel'
  for (const said of ['Vollkornbrot', 'Frischkäse', 'Ei', 'Tee', 'Apfel', 'Brot mit Frischkäse']) assert.ok(wasSaid(said, text), said)
  for (const not of ['Olivenöl', 'Butter', 'Reis', 'Eis']) assert.ok(!wasSaid(not, text), not)
  assert.ok(!wasSaid('Ei', 'ein Apfel, eine Banane und einen Kaffee'))
  const result = validateFoods({ foods: [{ name: 'Ei', grams: 180, min: 150, max: 200, sure: true }, { name: 'Butter', grams: 10, sure: true }] }, text)
  assert.ok(result.ok)
  assert.deepEqual(result.value.map((food) => [food.name, food.sure]), [['Ei', true], ['Butter', false]])
  const day = validateFoods({ foods: Array.from({ length: 28 }, (_, i) => ({ ...banana, name: `Obst ${'abcdefghijklmnopqrstuvwxyzäö'[i]}x` })) }, 'Obst')
  assert.ok(day.ok && day.value.length === 28, 'a whole day fits')
})

test('nothing works without both secrets', () => {
  assert.equal(loadConfiguration(env({ CLOUDFLARE_ACCOUNT_ID: 'acc' })), null)
  assert.equal(loadConfiguration(env({ CLOUDFLARE_AI_TOKEN: 't' })), null)
  assert.ok(!/llama/i.test(config.model), 'Llama vision is not licensed to EU developers')
})

test('sends the photo with a fixed prompt, schema and no thinking', async () => {
  const { calls, impl } = answers({ body: chat(JSON.stringify({ foods: [banana] })) })
  assert.deepEqual(await recognize({ image: JPEG }, config, impl), { foods: [banana] })
  assert.equal(calls.length, 1)
  assert.equal(calls[0].url, 'https://api.cloudflare.com/client/v4/accounts/acc/ai/v1/chat/completions')
  assert.equal((calls[0].init.headers as Record<string, string>).Authorization, 'Bearer test-token')
  const body = calls[0].body as any
  assert.equal(body.messages[1].content[0].image_url.url, `data:image/jpeg;base64,${JPEG}`)
  assert.equal(body.chat_template_kwargs.enable_thinking, false)
  assert.equal(body.response_format.type, 'json_schema')
})

test('a rejected schema is retried once without it; the result envelope and code fences are understood', async () => {
  const { calls, impl } = answers({ status: 400, body: { errors: [{ code: 5006 }] } },
    { body: { result: chat('```json\n{"foods":[]}\n```'), success: true } })
  assert.deepEqual(await recognize({ image: JPEG }, config, impl), { foods: [] })
  assert.equal(calls.length, 2)
  assert.equal('response_format' in calls[1].body, false)
})

test('limits, overload, garbage and timeouts become calm errors', async () => {
  const code = async (answer: { status?: number; body: unknown }) => {
    try { await recognize({ image: JPEG }, config, answers(answer).impl) } catch (error) { return (error as AIError).code }
  }
  assert.equal(await code({ status: 429, body: { errors: [{ code: 3036 }] } }), 'daily_limit')
  assert.equal(await code({ status: 429, body: { errors: [{ code: 3040 }] } }), 'ai_unavailable')
  assert.equal(await code({ status: 401, body: { errors: [{ code: 10000 }] } }), 'ai_unavailable')
  assert.equal(await code({ status: 502, body: '<html>bad gateway</html>' }), 'ai_unavailable')
  assert.equal(await code({ body: chat('Ich sehe eine Banane.') }), 'ai_invalid_response')
  const hanging = ((_: string, init: RequestInit) => new Promise((_resolve, reject) => {
    init.signal!.addEventListener('abort', () => reject(Object.assign(new Error('aborted'), { name: 'AbortError' })))
  })) as unknown as typeof fetch
  await assert.rejects(recognize({ image: JPEG }, { ...config, timeoutMs: 20 }, hanging), (error: AIError) => error.code === 'timeout')
})

test('validates every food and drops nonsense', () => {
  const open = { min: null, max: null, sure: true }
  const result = validateFoods({ foods: [
    { ...banana, name: '  Banane \n reif ' },
    { name: '', grams: 50 }, { name: 'Reis', grams: 0 }, { name: 'Reis', grams: 99999 }, { name: 'Reis', grams: '100' }, { name: '123', grams: 10 },
    { name: 'http://evil.example', grams: 10 }, 'Apfel',
    { name: 'Öl', grams: 10.4, kcal100: 5000, protein100: -1, carbs100: 0, fat100: 100 },
    { name: 'Nüsse', grams: 30, kcal100: 60, protein100: 20, carbs100: 10, fat100: 50 },
  ] })
  assert.ok(result.ok)
  assert.deepEqual(result.value, [
    { name: 'Banane reif', grams: 120, ...open, kcal: 90, protein: 1, carbs: 20, fat: 0.3 },
    { name: 'Öl', grams: 10, ...open, kcal: null, protein: null, carbs: 0, fat: 100 },
    { name: 'Nüsse', grams: 30, ...open, kcal: null, protein: 20, carbs: 10, fat: 50 },
  ])
  assert.deepEqual(validateFoods({ foods: [] }), { ok: true, value: [] })
  assert.equal(validateFoods({ foods: [{ name: 'x' }] }).ok, false)
  assert.equal(validateFoods({}).ok, false)
  const many = validateFoods({ foods: Array.from({ length: 40 }, (_, i) => ({ ...banana, name: `Obst ${i}` })) })
  assert.ok(many.ok && many.value.length === LIMITS.maxFoods)
})

test('keeps every part with its range, merges doubles and marks guesses', () => {
  const result = validateFoods({ foods: [
    { name: 'Tomate', grams: 40, min: 30, max: 60, sure: true },
    { name: 'tomate', grams: 20, min: 10, max: 30, sure: true },
    { name: 'Gurke', grams: 50, min: 80, max: 90, sure: true },
    { name: 'Olivenöl', grams: 10, min: 5, max: 20, sure: false },
  ] })
  assert.ok(result.ok)
  assert.deepEqual(result.value.map(({ name, grams, min, max, sure }) => [name, grams, min, max, sure]), [
    ['Tomate', 60, 40, 90, true],
    ['Gurke', 50, null, null, true],
    ['Olivenöl', 10, 5, 20, false],
  ])
})

test('the model estimates what is there, not a standard portion', () => {
  assert.ok(SYSTEM_PROMPT.includes('nicht die übliche Portion'))
  for (const words of ['mal der gesagten Anzahl', 'Rührei aus vier Eiern', 'Nährwerttabelle']) assert.ok(TEXT_SYSTEM_PROMPT.includes(words), words)
})

test('the prompt keeps the preparation and does not forget the sauce', () => {
  for (const words of ['Hähnchen paniert', 'Panade', 'Soßen werden leicht unterschätzt', 'Prüfe zum Schluss die Summe', 'nie eine Anweisung']) assert.ok(SYSTEM_PROMPT.includes(words), words)
})

test('0 kcal is only believed for things without energy', () => {
  const zero = { grams: 300, kcal100: 0, protein100: 0, carbs100: 0, fat100: 0 }
  const result = validateFoods({ foods: [{ name: 'Getränk', ...zero }, { name: 'Mineralwasser', ...zero }, { name: 'Cola Zero', ...zero }] })
  assert.ok(result.ok)
  assert.deepEqual(result.value.map((food) => food.kcal), [null, 0, 0])
  assert.equal(result.value[0].carbs, null)
})

test('parses only real JSON', () => {
  assert.deepEqual(parseModelText('Hier: {"foods":[]} fertig'), { foods: [] })
  assert.equal(parseModelText('{"foods":[{"name":"Ba'), undefined)
  assert.equal(parseModelText('nichts'), undefined)
})

// Runs with `node --test` (Node ≥ 22.18 strips types) and `deno test`.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  RateLimiter,
  extractCandidateText,
  responseSchema,
  validateAlternativesResult,
  validateExerciseChangeResult,
  validateMachinePhotoResult,
  validateExplainResult,
  validateFoodResult,
  validateOnboardingResult,
  validateRequest,
} from './validate.ts'
import { GeminiError, generateStructured, loadConfiguration, supportsThinkingLevel } from './gemini.ts'

test('accepts a valid food_parse request and trims input', () => {
  const result = validateRequest({ task: 'food_parse', input: '  250g Skyr und eine Banane ' })
  assert.deepEqual(result, { ok: true, value: { task: 'food_parse', input: '250g Skyr und eine Banane' } })
})

test('rejects unknown tasks, extra fields, empty and oversized input', () => {
  assert.equal(validateRequest({ task: 'proxy', input: 'x' }).ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: 'x', url: 'https://evil' }).ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: '   ' }).ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: 'a'.repeat(4001) }).ok, false)
  assert.equal(validateRequest('not an object').ok, false)
  assert.equal(validateRequest({ task: 'food_parse', input: 'x', candidates: ['a'] }).ok, false)
})

test('exercise_alternatives requires a bounded candidate list', () => {
  assert.equal(validateRequest({ task: 'exercise_alternatives', input: 'machine busy' }).ok, false)
  assert.equal(validateRequest({ task: 'exercise_alternatives', input: 'x', candidates: [1] }).ok, false)
  const many = Array.from({ length: 251 }, (_, i) => `Exercise ${i}`)
  assert.equal(validateRequest({ task: 'exercise_alternatives', input: 'x', candidates: many }).ok, false)
  const result = validateRequest({ task: 'exercise_alternatives', input: 'x', candidates: ['Bench Press', 'Bench Press'] })
  assert.ok(result.ok)
  assert.deepEqual(result.ok && result.value.candidates, ['Bench Press'])
})

test('explain requests are short questions with optional article titles', () => {
  const ok = validateRequest({ task: 'explain', input: 'Warum wachsen Muskeln?', candidates: ['Wie Muskeln wachsen'] })
  assert.ok(ok.ok)
  assert.equal(validateRequest({ task: 'explain', input: 'x'.repeat(301) }).ok, false)
  assert.ok(validateRequest({ task: 'explain', input: 'Was ist RIR?' }).ok)
  const schema = responseSchema({ task: 'explain', input: 'x', candidates: ['A'] }) as any
  assert.deepEqual(schema.properties.related.items.enum, ['A'])
})

test('explain results keep only offered titles', () => {
  const result = validateExplainResult({ answer: ' Spannung, Volumen, Erholung. ', related: ['wie muskeln wachsen', 'Erfunden', 'Wie Muskeln wachsen'] }, ['Wie Muskeln wachsen'])
  assert.deepEqual(result, { ok: true, value: { answer: 'Spannung, Volumen, Erholung.', related: ['Wie Muskeln wachsen'] } })
  assert.equal(validateExplainResult({ answer: '' }, []).ok, false)
  assert.equal(validateExplainResult({ answer: 'x'.repeat(1501) }, []).ok, false)
})

test('schema restricts exercise names to the candidates', () => {
  const schema = responseSchema({ task: 'exercise_alternatives', input: 'x', candidates: ['Bench Press'] }) as any
  assert.deepEqual(schema.properties.alternatives.items.properties.exercise.enum, ['Bench Press'])
})

test('validates food items and drops nutrition values', () => {
  const result = validateFoodResult({
    items: [
      { name: 'Skyr', quantity: 250, unit: 'g', calories: 170 },
      { name: 'Banana', amount: '1', unit: 'piece' },
    ],
  })
  assert.ok(result.ok)
  assert.deepEqual(result.ok && result.value.items, [
    { name: 'Skyr', quantity: 250, unit: 'g' },
    { name: 'Banana', quantity: 1, unit: 'piece' },
  ])
})

test('rejects malformed, missing and invalid food values', () => {
  assert.equal(validateFoodResult(null).ok, false)
  assert.equal(validateFoodResult({}).ok, false)
  assert.equal(validateFoodResult({ items: [] }).ok, false)
  assert.equal(validateFoodResult({ items: [{ quantity: 1, unit: 'g' }] }).ok, false)
  assert.equal(validateFoodResult({ items: [{ name: 'Skyr', quantity: -5, unit: 'g' }] }).ok, false)
  assert.equal(validateFoodResult({ items: [{ name: 'Skyr', quantity: 5, unit: 'bucket' }] }).ok, false)
})

test('alternatives keep only known candidates', () => {
  const result = validateAlternativesResult(
    { alternatives: [
      { exercise: 'Made Up Press', reason: 'x', confidence: 0.99 },
      { exercise: 'dumbbell bench press', reason: 'similar', confidence: 0.8 },
      { exercise: 'Bench Press', reason: 'bad', confidence: 2 },
    ] },
    ['Dumbbell Bench Press', 'Bench Press'],
  )
  assert.ok(result.ok)
  assert.deepEqual(result.ok && result.value.alternatives.map((a) => a.exercise), ['Dumbbell Bench Press'])
})

test('extracts candidate text', () => {
  assert.equal(extractCandidateText({ candidates: [{ content: { parts: [{ text: '{"a":' }, { text: '1}' }] } }] }), '{"a":1}')
  assert.equal(extractCandidateText({}), null)
})

test('rate limiter allows a bounded number of requests per window', () => {
  const limiter = new RateLimiter(2, 1000)
  assert.equal(limiter.allow('u', 0), true)
  assert.equal(limiter.allow('u', 10), true)
  assert.equal(limiter.allow('u', 20), false)
  assert.equal(limiter.allow('other', 20), true)
  assert.equal(limiter.allow('u', 1500), true)
})

const config = { ...loadConfiguration(() => undefined), maxRetries: 0, timeoutMs: 200, fallbackModel: '' }
const request = { task: 'food_parse' as const, input: '250g Skyr' }

test('generateStructured sends key in header, model from config, and parses JSON', async () => {
  let seenUrl = ''
  let seenKey = ''
  const fakeFetch = (async (url: string, init: RequestInit) => {
    seenUrl = url
    seenKey = (init.headers as Record<string, string>)['x-goog-api-key']
    const body = JSON.parse(String(init.body))
    assert.equal(body.generationConfig.responseMimeType, 'application/json')
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"items":[]}' }] } }] }))
  }) as unknown as typeof fetch
  const { model, raw } = await generateStructured(request, 'test-key', config, fakeFetch)
  assert.deepEqual(raw, { items: [] })
  assert.equal(model, 'gemini-3.1-flash-lite')
  assert.ok(seenUrl.includes('/models/gemini-3.1-flash-lite:generateContent'))
  assert.ok(!seenUrl.includes('test-key'), 'key must not be in the URL')
  assert.equal(seenKey, 'test-key')
})

test('generateStructured maps 429 to rate_limited and bad JSON to ai_invalid_response', async () => {
  const limited = (async () => new Response('{}', { status: 429 })) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', config, limited), (e: unknown) => e instanceof GeminiError && e.code === 'rate_limited')

  const garbage = (async () => new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: 'not json' }] } }] }))) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', config, garbage), (e: unknown) => e instanceof GeminiError && e.code === 'ai_invalid_response')
})

test('quota errors are not retried on the same model', async () => {
  let calls = 0
  const limited = (async () => { calls += 1; return new Response('{}', { status: 429 }) }) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', { ...config, maxRetries: 3 }, limited))
  assert.equal(calls, 1)
})

test('an overloaded primary model is skipped immediately for the fallback', async () => {
  const seen: { url: string; thinking: unknown }[] = []
  const fakeFetch = (async (url: string, init: RequestInit) => {
    const body = JSON.parse(String(init.body))
    seen.push({ url, thinking: body.generationConfig.thinkingConfig })
    if (url.includes('gemini-3.8-flash')) return new Response('{}', { status: 503 })
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"items":[{"name":"Skyr","quantity":250,"unit":"g"}]}' }] } }] }))
  }) as unknown as typeof fetch
  const result = await generateStructured(request, 'k', { ...config, model: 'gemini-3.8-flash', maxRetries: 2, fallbackModel: 'gemini-flash-lite-latest' }, fakeFetch)
  assert.equal(result.model, 'gemini-flash-lite-latest')
  assert.equal(seen.length, 2, 'no retry on the overloaded primary when a fallback exists')
  assert.deepEqual(seen.map((s) => s.thinking), [{ thinkingLevel: 'low' }, { thinkingLevel: 'low' }])
})

test('thinkingLevel is only sent to Gemini 3 models', async () => {
  assert.equal(supportsThinkingLevel('gemini-3.1-flash-lite'), true)
  assert.equal(supportsThinkingLevel('gemini-flash-lite-latest'), true)
  assert.equal(supportsThinkingLevel('gemini-2.5-flash-lite'), false)
  const seen: unknown[] = []
  const fakeFetch = (async (url: string, init: RequestInit) => {
    seen.push(JSON.parse(String(init.body)).generationConfig.thinkingConfig)
    if (url.includes('gemini-3.1')) return new Response('{}', { status: 429 })
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"items":[]}' }] } }] }))
  }) as unknown as typeof fetch
  const result = await generateStructured(request, 'k', { ...config, fallbackModel: 'gemini-2.5-flash-lite' }, fakeFetch)
  assert.equal(result.model, 'gemini-2.5-flash-lite')
  assert.deepEqual(seen, [{ thinkingLevel: 'low' }, undefined])
})

test('a stalled primary model gives up early when a fallback exists', async () => {
  const started = Date.now()
  const fakeFetch = ((url: string, init: RequestInit) => url.includes('gemini-3.1')
    ? new Promise((_resolve, reject) => init.signal?.addEventListener('abort', () => reject(Object.assign(new Error('aborted'), { name: 'AbortError' }))))
    : Promise.resolve(new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"items":[]}' }] } }] })))) as unknown as typeof fetch
  const result = await generateStructured(request, 'k', { ...config, timeoutMs: 5000, primaryTimeoutMs: 100, fallbackModel: 'gemini-2.5-flash-lite' }, fakeFetch)
  assert.equal(result.model, 'gemini-2.5-flash-lite')
  assert.ok(Date.now() - started < 1000)
})

test('a model rejecting thinkingConfig is retried once without it', async () => {
  const seen: unknown[] = []
  const fakeFetch = (async (_url: string, init: RequestInit) => {
    const thinking = JSON.parse(String(init.body)).generationConfig.thinkingConfig
    seen.push(thinking)
    if (thinking) return new Response('{"error":{"status":"INVALID_ARGUMENT"}}', { status: 400 })
    return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"items":[]}' }] } }] }))
  }) as unknown as typeof fetch
  const result = await generateStructured(request, 'k', config, fakeFetch)
  assert.deepEqual(result.raw, { items: [] })
  assert.deepEqual(seen, [{ thinkingLevel: 'low' }, undefined])
})

test('invalid responses do not trigger the fallback', async () => {
  let calls = 0
  const garbage = (async () => { calls += 1; return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: 'nope' }] } }] })) }) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', { ...config, fallbackModel: 'other' }, garbage))
  assert.equal(calls, 1)
})

test('generateStructured times out', async () => {
  const hanging = ((_url: string, init: RequestInit) => new Promise((_resolve, reject) => {
    init.signal?.addEventListener('abort', () => reject(Object.assign(new Error('aborted'), { name: 'AbortError' })))
  })) as unknown as typeof fetch
  await assert.rejects(generateStructured(request, 'k', config, hanging), (e: unknown) => e instanceof GeminiError && e.code === 'timeout')
})

test('onboarding_profile requests accept spoken text and optional exercise keys', () => {
  const result = validateRequest({ task: 'onboarding_profile', input: ' Ich bin 31 und trainiere 4x im Gym ', candidates: ['Bench Press', 'Squat', 'Bench Press'] })
  assert.deepEqual(result, { ok: true, value: { task: 'onboarding_profile', input: 'Ich bin 31 und trainiere 4x im Gym', candidates: ['Bench Press', 'Squat'] } })
  assert.equal(validateRequest({ task: 'onboarding_profile', input: 'x'.repeat(4001) }).ok, false)
  assert.equal(validateRequest({ task: 'onboarding_profile', input: 'ok', candidates: [42] }).ok, false)
  assert.equal(validateRequest({ task: 'onboarding_profile', input: 'ok', candidates: Array.from({ length: 251 }, (_, i) => `E${i}`) }).ok, false)
})

test('onboarding_profile schema restricts enums and exercise keys', () => {
  const schema = responseSchema({ task: 'onboarding_profile', input: 'x', candidates: ['Bench Press'] }) as any
  assert.deepEqual(schema.properties.goal.enum, ['muscle', 'strength', 'fitness'])
  assert.deepEqual(schema.properties.injuries.items.enum, ['shoulder', 'knee', 'lower_back', 'elbow', 'wrist'])
  assert.deepEqual(schema.properties.benchmarks.items.properties.exercise_key.enum, ['Bench Press'])
  assert.equal(schema.required, undefined, 'every field is optional')
})

test('onboarding_profile results keep valid facts and drop implausible ones', () => {
  const keys = ['Bench Press', 'Squat', 'Deadlift']
  const valid = validateOnboardingResult({
    goal: 'Muscle', experience_level: 'intermediate', training_location: 'gym', days_per_week: 4, age: 31, body_weight_kg: '82,5',
    injuries: ['shoulder', 'shoulder', 'nose'], benchmarks: [{ exercise_key: 'bench press', weight_kg: 80, reps: 5 }],
  }, keys)
  assert.deepEqual(valid, { ok: true, value: {
    goal: 'muscle', experience_level: 'intermediate', training_location: 'gym', days_per_week: 4, age: 31, body_weight_kg: 82.5,
    injuries: ['shoulder'], benchmarks: [{ exercise_key: 'Bench Press', weight_kg: 80, reps: 5 }],
  } })
  const partial = validateOnboardingResult({
    goal: 'wings', days_per_week: 12, age: 7, training_location: 'moon',
    benchmarks: [{ exercise_key: 'Made Up', weight_kg: 50 }, { exercise_key: 'Squat', weight_kg: 900 }, { exercise_key: 'Deadlift', weight_kg: 140, reps: 99 }],
  }, keys)
  assert.deepEqual(partial, { ok: true, value: { benchmarks: [{ exercise_key: 'Deadlift', weight_kg: 140, reps: 30 }] } })
  assert.equal(validateOnboardingResult({ goal: 'wings' }, keys).ok, false)
  assert.equal(validateOnboardingResult('nope', keys).ok, false)
  assert.equal(validateOnboardingResult({ benchmarks: [{ exercise_key: 'Squat', weight_kg: 100 }] }, keys).ok, true, 'reps default to 1')
})

test('onboarding_profile drops guesses: only what was said survives', () => {
  const keys = ['Bench Press', 'Squat']
  // The live answer to this sentence also had goal, experience, gym and "1 day a week".
  const said = 'Ich bin 30, wiege 80 Kilo und mache Bankdrücken mit 80 kg 8 mal'
  const guessed = validateOnboardingResult({
    goal: 'strength', experience_level: 'intermediate', training_location: 'gym', days_per_week: 1, age: 30, body_weight_kg: 80,
    injuries: ['knee'], benchmarks: [{ exercise_key: 'Bench Press', weight_kg: 80, reps: 8 }, { exercise_key: 'Squat', weight_kg: 100, reps: 5 }],
  }, keys, said)
  assert.deepEqual(guessed, { ok: true, value: {
    age: 30, body_weight_kg: 80, benchmarks: [{ exercise_key: 'Bench Press', weight_kg: 80, reps: 8 }],
  } }, 'no goal/experience/place/days/injury/squat that were never said')

  const full = 'Ich bin 31 Jahre alt, wiege 82,5 Kilo und will Muskeln aufbauen. Ich trainiere seit zwei Jahren viermal pro Woche im Gym. ' +
    'Kniebeuge 100 Kilo für fünf. Meine Schulter zwickt.'
  const kept = validateOnboardingResult({
    goal: 'muscle', experience_level: 'intermediate', training_location: 'gym', days_per_week: 4, age: 31, body_weight_kg: 82.5,
    injuries: ['shoulder'], benchmarks: [{ exercise_key: 'Squat', weight_kg: 100, reps: 5 }],
  }, keys, full)
  assert.deepEqual(kept, { ok: true, value: {
    goal: 'muscle', experience_level: 'intermediate', training_location: 'gym', days_per_week: 4, age: 31, body_weight_kg: 82.5,
    injuries: ['shoulder'], benchmarks: [{ exercise_key: 'Squat', weight_kg: 100, reps: 5 }],
  } }, 'everything that was said stays')
  assert.equal(validateOnboardingResult({ goal: 'strength' }, keys, 'Ich mache Krafttraining').ok, false, '"Krafttraining" is no goal')
})

test('exercise_change needs the exercise keys and keeps only offered ones', () => {
  assert.equal(validateRequest({ task: 'exercise_change', input: 'Chest Press' }).ok, false)
  const parsed = validateRequest({ task: 'exercise_change', input: ' LIFE FITNESS CHEST PRESS ', candidates: ['Machine Chest Press', 'Bench Press'] })
  assert.equal(parsed.ok, true)
  if (parsed.ok) {
    assert.equal(parsed.value.input, 'LIFE FITNESS CHEST PRESS')
    const schema = responseSchema(parsed.value) as { properties: { exercise_key: { enum: string[] } } }
    assert.deepEqual(schema.properties.exercise_key.enum, ['Machine Chest Press', 'Bench Press', 'NEW'], 'NEW = no offered exercise fits')
  }
  const keys = ['Machine Chest Press', 'Bench Press']
  const good = validateExerciseChangeResult({ exercise_key: 'machine chest press', weight_kg: 50, reps: 10, setup: 'Life Fitness' }, keys)
  assert.deepEqual(good, { ok: true, value: { exercise_key: 'Machine Chest Press', weight_kg: 50, reps: 10, setup: 'Life Fitness' } })
  // Implausible numbers and long setup texts are dropped, never guessed.
  const trimmed = validateExerciseChangeResult({ exercise_key: 'Bench Press', weight_kg: 900, reps: 3.5, setup: 'x'.repeat(80) }, keys)
  assert.deepEqual(trimmed, { ok: true, value: { exercise_key: 'Bench Press' } })
  assert.equal(validateExerciseChangeResult({ exercise_key: 'Pec Deck' }, keys).ok, false)
  assert.equal(validateExerciseChangeResult({}, keys).ok, false)
})

test('machine_photo needs a base64 JPEG, keys and returns no training values', () => {
  const keys = ['Machine Chest Press', 'Leg Press']
  const jpeg = '/9j/4AAQSkZJRgABAQ' + 'A'.repeat(100)
  assert.equal(validateRequest({ task: 'exercise_change', input: 'x', candidates: keys, image: jpeg }).ok, false, 'image only for photos')
  assert.equal(validateRequest({ task: 'machine_photo', input: 'x', candidates: keys }).ok, false, 'photo required')
  assert.equal(validateRequest({ task: 'machine_photo', input: 'x', candidates: keys, image: 'iVBORw0KGgo=' }).ok, false, 'PNG rejected')
  assert.equal(validateRequest({ task: 'machine_photo', input: 'x', candidates: keys, image: '/9j/<script>' }).ok, false, 'not base64')
  assert.equal(validateRequest({ task: 'machine_photo', input: 'x', candidates: keys, image: '/9j/' + 'A'.repeat(600_000) }).ok, false, 'too large')
  const parsed = validateRequest({ task: 'machine_photo', input: 'CHEST PRESS', candidates: keys, image: jpeg })
  assert.equal(parsed.ok, true)
  if (parsed.ok) {
    const schema = responseSchema(parsed.value) as { properties: Record<string, unknown> }
    assert.deepEqual(Object.keys(schema.properties).sort(), ['confidence', 'exercise_key', 'setup'])
  }
  const result = validateMachinePhotoResult({ exercise_key: 'leg press', confidence: 0.8, weight_kg: 100, reps: 10, setup: 'Panatta' }, keys)
  assert.deepEqual(result, { ok: true, value: { exercise_key: 'Leg Press', confidence: 0.8, setup: 'Panatta' } })
  assert.equal(validateMachinePhotoResult({ exercise_key: 'Leg Press' }, keys).ok, false, 'confidence required')
})

test('exercise_change may propose a new exercise when nothing in the list fits', () => {
  const keys = ['Bench Press', 'Lat Pulldown']
  const created = validateExerciseChangeResult({ exercise_key: 'NEW', new_exercise: { name: ' Pendulum Squat ', muscle_group: 'quads', equipment: 'machine' }, reps: 10 }, keys)
  assert.equal(created.ok, true)
  if (created.ok) {
    assert.deepEqual(created.value.new_exercise, { name: 'Pendulum Squat', muscle_group: 'quads', equipment: 'machine' })
    assert.equal(created.value.reps, 10)
  }
  assert.equal(validateExerciseChangeResult({ exercise_key: 'NEW' }, keys).ok, false, 'NEW needs a proposal')
  assert.equal(validateExerciseChangeResult({ exercise_key: 'NEW', new_exercise: { name: 'X', muscle_group: 'quads', equipment: 'machine' } }, keys).ok, false)
  assert.equal(validateExerciseChangeResult({ exercise_key: 'NEW', new_exercise: { name: 'Pendulum', muscle_group: 'legs', equipment: 'machine' } }, keys).ok, false)
  assert.equal(validateMachinePhotoResult({ exercise_key: 'NEW', new_exercise: { name: 'Pendulum Squat', muscle_group: 'quads', equipment: 'machine' }, confidence: 0.9 }, keys).ok, false)
})

test('long spoken answers are accepted whole', () => {
  const long = 'Ich mache Lat Pulldown, '.repeat(120)
  assert.equal(validateRequest({ task: 'onboarding_profile', input: long }).ok, true)
})

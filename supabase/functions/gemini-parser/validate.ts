// Pure validation + prompt logic for the gemini-parser function.
// No runtime imports, so it runs under Deno (Edge Functions) and Node (tests).

export const TASKS = ['food_parse', 'exercise_alternatives', 'explain', 'onboarding_profile', 'exercise_change', 'machine_photo'] as const
export type Task = (typeof TASKS)[number]

export const FOOD_UNITS = ['g', 'ml', 'piece', 'slice', 'serving'] as const
export type FoodUnit = (typeof FOOD_UNITS)[number]

export const LIMITS = {
  /** Whole spoken answers (onboarding, exercise change) – the full text is evaluated, never a cut. */
  maxInputLength: 4000,
  maxCandidates: 250,
  maxCandidateLength: 80,
  maxItems: 20,
  maxNameLength: 80,
  maxQuantity: 5000,
  maxAlternatives: 5,
  maxQuestionLength: 300,
  maxAnswerLength: 1500,
  maxRelated: 3,
  maxSetupLength: 60,
  /** Base64 of a JPEG ≤ ~380 KB (scaled down, faces hidden on the device). */
  maxImageBase64: 520_000,
  /** Whole request body for text-only tasks / with a photo. */
  maxTextBody: 24_576,
  maxPhotoBody: 560_000,
}

export interface ParserRequest {
  task: Task
  input: string
  candidates?: string[]
  /** Only for machine_photo: base64 JPEG. */
  image?: string
}

export interface FoodItem {
  name: string
  quantity: number
  unit: FoodUnit
}

export interface ExplainResult {
  answer: string
  related: string[]
}

export interface ExerciseAlternative {
  exercise: string
  reason: string
  confidence: number
}

/** Spoken/typed onboarding → structured profile. Every field is optional. */
export const ONBOARDING_GOALS = ['muscle', 'strength', 'fitness'] as const
export const ONBOARDING_EXPERIENCE = ['beginner', 'intermediate', 'advanced'] as const
export const ONBOARDING_LOCATIONS = ['gym', 'home'] as const
export const ONBOARDING_INJURIES = ['shoulder', 'knee', 'lower_back', 'elbow', 'wrist'] as const

export interface OnboardingBenchmark {
  exercise_key: string
  weight_kg: number
  reps: number
}

export interface OnboardingResult {
  goal?: (typeof ONBOARDING_GOALS)[number]
  experience_level?: (typeof ONBOARDING_EXPERIENCE)[number]
  training_location?: (typeof ONBOARDING_LOCATIONS)[number]
  days_per_week?: number
  age?: number
  body_weight_kg?: number
  injuries?: string[]
  benchmarks?: OnboardingBenchmark[]
}

/** Changing the running exercise: spoken text or the OCR text of a machine label → one exercise. */
export interface ExerciseChangeResult {
  exercise_key: string
  weight_kg?: number
  reps?: number
  setup?: string
  /** machine_photo only: how sure the model is that the photo shows this exercise's equipment. */
  confidence?: number
  /** exercise_change only: an exercise that is not in the library (exercise_key is then NEW_EXERCISE_KEY). */
  new_exercise?: NewExercise
}

/** The key the model answers when no offered exercise fits; the app then creates its own exercise. */
export const NEW_EXERCISE_KEY = 'NEW'
export const MUSCLE_GROUPS = ['chest', 'back', 'shoulders', 'quads', 'hamstrings', 'glutes', 'calves', 'biceps', 'triceps', 'core'] as const
export const EQUIPMENT = ['barbell', 'dumbbell', 'machine', 'cable', 'bodyweight', 'other'] as const
export interface NewExercise {
  name: string
  muscle_group: (typeof MUSCLE_GROUPS)[number]
  equipment: (typeof EQUIPMENT)[number]
}

export type Result<T> = { ok: true; value: T } | { ok: false; error: string }

const ok = <T>(value: T): Result<T> => ({ ok: true, value })
const fail = <T>(error: string): Result<T> => ({ ok: false, error })

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

/** Validates and normalises the request body. Anything unexpected is rejected. */
export function validateRequest(body: unknown): Result<ParserRequest> {
  if (!isRecord(body)) return fail('Body must be a JSON object.')
  const allowedKeys = new Set(['task', 'input', 'candidates', 'image'])
  for (const key of Object.keys(body)) {
    if (!allowedKeys.has(key)) return fail(`Unknown field "${key}".`)
  }
  const { task, input, candidates, image } = body
  if (image !== undefined && task !== 'machine_photo') return fail('"image" is only allowed for machine_photo.')
  if (typeof task !== 'string' || !(TASKS as readonly string[]).includes(task)) {
    return fail(`"task" must be one of: ${TASKS.join(', ')}.`)
  }
  if (typeof input !== 'string') return fail('"input" must be a string.')
  const trimmed = input.trim()
  if (trimmed.length === 0) return fail('"input" must not be empty.')
  if (trimmed.length > LIMITS.maxInputLength) return fail(`"input" is limited to ${LIMITS.maxInputLength} characters.`)

  if (task === 'explain') {
    if (trimmed.length > LIMITS.maxQuestionLength) return fail(`Questions are limited to ${LIMITS.maxQuestionLength} characters.`)
    const titles: string[] = []
    if (candidates !== undefined) {
      if (!Array.isArray(candidates) || candidates.length > 30) return fail('"candidates" must be an array of at most 30 titles.')
      for (const candidate of candidates) {
        if (typeof candidate !== 'string' || candidate.trim().length === 0 || candidate.length > 120) return fail('Invalid title.')
        if (!titles.includes(candidate.trim())) titles.push(candidate.trim())
      }
    }
    return ok({ task: 'explain', input: trimmed, candidates: titles })
  }

  if (task === 'onboarding_profile') {
    // candidates = the exercise keys the app knows (stable English names), for benchmarks.
    const keys: string[] = []
    if (candidates !== undefined) {
      if (!Array.isArray(candidates) || candidates.length > LIMITS.maxCandidates) {
        return fail(`"candidates" must be an array of at most ${LIMITS.maxCandidates} exercise keys.`)
      }
      for (const candidate of candidates) {
        if (typeof candidate !== 'string' || candidate.trim().length === 0 || candidate.length > LIMITS.maxCandidateLength) {
          return fail('Invalid exercise key.')
        }
        if (!keys.includes(candidate.trim())) keys.push(candidate.trim())
      }
    }
    return ok({ task: 'onboarding_profile', input: trimmed, candidates: keys })
  }

  if (task === 'exercise_change' || task === 'machine_photo') {
    // candidates = the exercise keys the app can track (stable English names).
    if (!Array.isArray(candidates) || candidates.length === 0 || candidates.length > LIMITS.maxCandidates) {
      return fail(`"candidates" must be 1–${LIMITS.maxCandidates} exercise keys for ${task}.`)
    }
    const keys: string[] = []
    for (const candidate of candidates) {
      if (typeof candidate !== 'string' || candidate.trim().length === 0 || candidate.length > LIMITS.maxCandidateLength) {
        return fail('Invalid exercise key.')
      }
      if (!keys.includes(candidate.trim())) keys.push(candidate.trim())
    }
    if (task === 'machine_photo') {
      if (typeof image !== 'string' || image.length === 0) return fail('"image" (base64 JPEG) is required for machine_photo.')
      if (image.length > LIMITS.maxImageBase64) return fail('"image" is too large.')
      if (!/^[A-Za-z0-9+/]+={0,2}$/.test(image)) return fail('"image" must be base64.')
      if (!image.startsWith('/9j/')) return fail('"image" must be a JPEG.')
      return ok({ task: 'machine_photo', input: trimmed, candidates: keys, image })
    }
    return ok({ task: 'exercise_change', input: trimmed, candidates: keys })
  }

  if (task === 'exercise_alternatives') {
    if (!Array.isArray(candidates) || candidates.length === 0) {
      return fail('"candidates" must be a non-empty array for exercise_alternatives.')
    }
    if (candidates.length > LIMITS.maxCandidates) return fail(`At most ${LIMITS.maxCandidates} candidates.`)
    const clean: string[] = []
    for (const candidate of candidates) {
      if (typeof candidate !== 'string') return fail('Every candidate must be a string.')
      const name = candidate.trim()
      if (name.length === 0 || name.length > LIMITS.maxCandidateLength) return fail('Invalid candidate name.')
      if (!clean.includes(name)) clean.push(name)
    }
    return ok({ task: 'exercise_alternatives', input: trimmed, candidates: clean })
  }
  if (candidates !== undefined) return fail('"candidates" is not allowed for food_parse.')
  return ok({ task: 'food_parse', input: trimmed })
}

/** Structured-output schema passed to Gemini (OpenAPI subset). */
export function responseSchema(request: ParserRequest): Record<string, unknown> {
  if (request.task === 'machine_photo') {
    return {
      type: 'OBJECT',
      properties: {
        exercise_key: { type: 'STRING', enum: request.candidates ?? [] },
        setup: { type: 'STRING' },
        confidence: { type: 'NUMBER' },
      },
      required: ['exercise_key', 'confidence'],
    }
  }
  if (request.task === 'exercise_change') {
    return {
      type: 'OBJECT',
      properties: {
        exercise_key: { type: 'STRING', enum: [...(request.candidates ?? []), NEW_EXERCISE_KEY] },
        new_exercise: {
          type: 'OBJECT',
          properties: {
            name: { type: 'STRING' },
            muscle_group: { type: 'STRING', enum: [...MUSCLE_GROUPS] },
            equipment: { type: 'STRING', enum: [...EQUIPMENT] },
          },
          required: ['name', 'muscle_group', 'equipment'],
        },
        weight_kg: { type: 'NUMBER' },
        reps: { type: 'INTEGER' },
        setup: { type: 'STRING' },
      },
      required: ['exercise_key'],
    }
  }
  if (request.task === 'onboarding_profile') {
    const exerciseKey: Record<string, unknown> = { type: 'STRING' }
    if (request.candidates && request.candidates.length > 0) exerciseKey.enum = request.candidates
    return {
      type: 'OBJECT',
      properties: {
        goal: { type: 'STRING', enum: [...ONBOARDING_GOALS] },
        experience_level: { type: 'STRING', enum: [...ONBOARDING_EXPERIENCE] },
        training_location: { type: 'STRING', enum: [...ONBOARDING_LOCATIONS] },
        days_per_week: { type: 'INTEGER' },
        age: { type: 'INTEGER' },
        body_weight_kg: { type: 'NUMBER' },
        injuries: { type: 'ARRAY', items: { type: 'STRING', enum: [...ONBOARDING_INJURIES] } },
        benchmarks: {
          type: 'ARRAY',
          items: {
            type: 'OBJECT',
            properties: { exercise_key: exerciseKey, weight_kg: { type: 'NUMBER' }, reps: { type: 'INTEGER' } },
            required: ['exercise_key', 'weight_kg'],
          },
        },
      },
    }
  }
  if (request.task === 'explain') {
    const related: Record<string, unknown> = { type: 'STRING' }
    if (request.candidates && request.candidates.length > 0) related.enum = request.candidates
    return {
      type: 'OBJECT',
      properties: {
        answer: { type: 'STRING' },
        related: { type: 'ARRAY', items: related },
      },
      required: ['answer'],
    }
  }
  if (request.task === 'food_parse') {
    return {
      type: 'OBJECT',
      properties: {
        items: {
          type: 'ARRAY',
          items: {
            type: 'OBJECT',
            properties: {
              name: { type: 'STRING' },
              quantity: { type: 'NUMBER' },
              unit: { type: 'STRING', enum: [...FOOD_UNITS] },
            },
            required: ['name', 'quantity', 'unit'],
          },
        },
      },
      required: ['items'],
    }
  }
  return {
    type: 'OBJECT',
    properties: {
      alternatives: {
        type: 'ARRAY',
        items: {
          type: 'OBJECT',
          properties: {
            exercise: { type: 'STRING', enum: request.candidates ?? [] },
            reason: { type: 'STRING' },
            confidence: { type: 'NUMBER' },
          },
          required: ['exercise', 'reason', 'confidence'],
        },
      },
    },
    required: ['alternatives'],
  }
}

export function systemInstruction(task: Task): string {
  if (task === 'machine_photo') {
    return [
      'Du siehst das Foto einer Trainingsmaschine oder eines Trainings-Setups im Fitnessstudio (Gesichter sind unkenntlich gemacht).',
      'Wähle genau EINE Übung, exercise_key exakt aus der Liste – die, die man an diesem Gerät typischerweise macht.',
      'confidence: 0 bis 1, wie sicher das Gerät zu dieser Übung passt; unter 0.5, wenn kein passendes Gerät zu sehen ist.',
      'setup: Hersteller/Modell nur, wenn es auf dem Foto lesbar ist (höchstens 60 Zeichen). Nichts erfinden, keine Gewichte, keine Personen beschreiben.',
    ].join(' ')
  }
  if (task === 'exercise_change') {
    return [
      'Jemand ändert im laufenden Krafttraining die Übung. Der Text ist gesprochen (Spracherkennung, Deutsch –',
      'englische Übungsnamen werden oft eingedeutscht falsch geschrieben, z. B. "Lett Pull Daun" = Lat Pulldown)',
      'oder die erkannte Schrift auf dem Schild einer Trainingsmaschine (OCR, oft Englisch, Herstellername).',
      'Lies den GANZEN Text: die Person erklärt manchmal mehr oder korrigiert sich – das Letztgesagte zählt.',
      'Wähle genau EINE Übung, exercise_key exakt aus der Liste – die, die gemeint ist oder zur Maschine passt.',
      `Nur wenn wirklich keine Übung der Liste passt: exercise_key "${NEW_EXERCISE_KEY}" und new_exercise mit`,
      'einem kurzen deutschen Übungsnamen (wie im Gym üblich, englische Fachbegriffe erlaubt), Hauptmuskel und Ausstattung.',
      'weight_kg und reps nur, wenn ausdrücklich genannt. setup: Hersteller/Modell oder eine genannte Einstellung',
      '(z. B. "Life Fitness", "Sitz 4") – höchstens 60 Zeichen, nur was im Text steht. Nichts erfinden.',
    ].join(' ')
  }
  if (task === 'onboarding_profile') {
    return [
      'Du liest eine gesprochene Selbstvorstellung für eine Trainings-App (Deutsch, Spracherkennung, evtl. Tippfehler;',
      'englische Gym-Begriffe werden oft eingedeutscht geschrieben). Lies den GANZEN Text bis zum Ende – Korrekturen am Ende zählen.',
      'Extrahiere NUR Angaben, die ausdrücklich gesagt wurden. Rate nie: unbekannte Felder lässt du weg.',
      'goal: muscle (Muskelaufbau), strength (Kraft), fitness (fit/gesund bleiben, abnehmen).',
      'experience_level: beginner (neu, < 1 Jahr), intermediate (1–3 Jahre), advanced (> 3 Jahre).',
      'training_location: gym oder home. days_per_week: Trainingstage pro Woche.',
      'body_weight_kg: Körpergewicht in kg. age: Alter in Jahren (nicht die Trainingsjahre).',
      'injuries: nur Körperstellen mit Schmerzen oder Verletzungen.',
      'benchmarks: genannte Übungen mit Gewicht in kg; exercise_key exakt aus der Liste; reps nur wenn genannt.',
      'Keine Empfehlungen, keine Trainingswerte erfinden.',
    ].join(' ')
  }
  if (task === 'explain') {
    return [
      'Du erklärst Trainings-, Ernährungs- und Biologiefragen für Freizeitsportler auf Deutsch.',
      'Antworte kurz (höchstens 120 Wörter), klar, evidenzbasiert und ohne Fachchinesisch.',
      'Keine Diagnosen und keine Behandlungsempfehlungen: Bei Schmerzen oder Verletzungen empfiehl ärztliche oder physiotherapeutische Abklärung.',
      'Erfinde keine Studien und keine exakten Zahlen, wenn du unsicher bist.',
      'Wenn passende Artikel in der Liste stehen, nenne bis zu 3 ihrer Titel exakt in "related".',
    ].join(' ')
  }
  if (task === 'food_parse') {
    return [
      'You extract foods and amounts from a short meal description for a nutrition log.',
      'Return only the foods that were eaten, each with name, quantity and unit.',
      `Allowed units: ${FOOD_UNITS.join(', ')}. Use g or ml when the text gives a weight or volume.`,
      'Use "piece" for countable items (eggs, bananas), "slice" for slices, "serving" if no amount is given (quantity 1).',
      'Keep food names short and in the language of the input. Do not add brands that were not mentioned.',
      'Never output calories, macros or any nutrition values. Never invent foods.',
    ].join(' ')
  }
  return [
    'You help a gym-goer pick an alternative exercise when the planned one is not possible.',
    'Choose up to 5 exercises ONLY from the provided candidate list, most suitable first.',
    'Prefer the same movement pattern and muscle group; respect constraints mentioned by the user (busy equipment, discomfort).',
    'Give a short reason (max 12 words) and a confidence between 0 and 1.',
    'Do not give medical advice and do not suggest weights or sets.',
  ].join(' ')
}

export function userPrompt(request: ParserRequest): string {
  if (request.task === 'food_parse') return request.input
  if (request.task === 'exercise_change') return `${request.input}\n\nÜbungen: ${(request.candidates ?? []).join(' | ')}`
  if (request.task === 'machine_photo') {
    return `Erkannter Text auf dem Foto: ${request.input}\n\nÜbungen: ${(request.candidates ?? []).join(' | ')}`
  }
  if (request.task === 'onboarding_profile') {
    const keys = request.candidates ?? []
    return keys.length > 0 ? `${request.input}\n\nÜbungen: ${keys.join(' | ')}` : request.input
  }
  if (request.task === 'explain') {
    const titles = request.candidates ?? []
    return titles.length > 0 ? `${request.input}\n\nArtikel: ${titles.join(' | ')}` : request.input
  }
  return `${request.input}\n\nCandidates: ${(request.candidates ?? []).join(' | ')}`
}

function toNumber(value: unknown): number | null {
  if (typeof value === 'number' && Number.isFinite(value)) return value
  if (typeof value === 'string' && value.trim() !== '') {
    const parsed = Number(value.replace(',', '.'))
    return Number.isFinite(parsed) ? parsed : null
  }
  return null
}

/** Validates Gemini's JSON for food parsing. Nutrition fields are dropped, never forwarded. */
export function validateFoodResult(raw: unknown): Result<{ items: FoodItem[] }> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  if (!Array.isArray(raw.items)) return fail('Missing "items".')
  if (raw.items.length === 0) return fail('No food items found.')
  const items: FoodItem[] = []
  for (const entry of raw.items.slice(0, LIMITS.maxItems)) {
    if (!isRecord(entry)) return fail('Invalid item.')
    const name = typeof entry.name === 'string' ? entry.name.trim() : ''
    if (name.length === 0 || name.length > LIMITS.maxNameLength) return fail('Invalid item name.')
    const quantity = toNumber(entry.quantity ?? entry.amount)
    if (quantity === null || quantity <= 0 || quantity > LIMITS.maxQuantity) return fail('Invalid item quantity.')
    const unit = typeof entry.unit === 'string' ? entry.unit.trim().toLowerCase() : ''
    if (!(FOOD_UNITS as readonly string[]).includes(unit)) return fail('Invalid item unit.')
    items.push({ name, quantity, unit: unit as FoodUnit })
  }
  return ok({ items })
}

/** Validates an explanation; related titles must come from the offered list. */
export function validateExplainResult(raw: unknown, titles: string[]): Result<ExplainResult> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  const answer = typeof raw.answer === 'string' ? raw.answer.trim() : ''
  if (answer.length === 0) return fail('Missing "answer".')
  if (answer.length > LIMITS.maxAnswerLength) return fail('Answer too long.')
  const allowed = new Map(titles.map((title) => [title.toLowerCase(), title]))
  const related: string[] = []
  for (const entry of Array.isArray(raw.related) ? raw.related : []) {
    const title = typeof entry === 'string' ? allowed.get(entry.trim().toLowerCase()) : undefined
    if (title && !related.includes(title)) related.push(title)
    if (related.length >= LIMITS.maxRelated) break
  }
  return ok({ answer, related })
}

/** Validates the onboarding profile: implausible fields are dropped (never guessed). */
/**
 * Words that show a field was actually talked about. The model sometimes guesses despite the prompt
 * (live: "Ich bin 30, wiege 80 Kilo …" came back with goal, experience, gym and 1 day a week) – a guess
 * would fill a gap in the profile as if it had been said, so fields without evidence are dropped.
 */
const ONBOARDING_EVIDENCE: Partial<Record<keyof OnboardingResult, RegExp>> = {
  goal: /muskel|aufbau|masse|kraft(?!training|sport|übung)|kräftig|stärker|staerker|stark werden|\bfit\b|fitter|gesund|abnehm|abspeck|definier|ausdauer|kondition|in form|strength|muscle/,
  experience_level: /seit|anfänger|anfaenger|einsteiger|\bneu\b|neuling|fortgeschritten|erfahren|profi|lange dabei|wiedereinstieg|beginner|advanced|jahren? (training|trainier|dabei)/,
  training_location: /gym|studio|halle|zuhause|zu hause|daheim|home|keller|garage|wohnzimmer|draußen|draussen|im park|verein/,
  days_per_week: /woche|wöchentlich|woechentlich|täglich|taeglich|jeden tag|\btage?\b/,
  age: /jahre? alt|\balt\b|alter|\bbin \d{2}\b|\d{2} jahre/,
  body_weight_kg: /wieg|gewicht|kilo schwer|kg schwer/,
  injuries: /schmerz|verletz|zwick|problem|\bweh\b|kaputt|operiert|\bop\b|entzünd|entzuend|gereizt|bandscheib|empfindlich|vorsicht/,
}

const NUMBER_WORDS = ['null', 'eins', 'zwei', 'drei', 'vier', 'fünf', 'sechs', 'sieben', 'acht', 'neun', 'zehn',
  'elf', 'zwölf', 'dreizehn', 'vierzehn', 'fünfzehn', 'sechzehn', 'siebzehn', 'achtzehn', 'neunzehn', 'zwanzig']

/** Whether the number was said (as digits – "82,5" or "82.5" – or, up to 20, as a German word). */
function mentionsNumber(text: string, n: number): boolean {
  const plain = String(n)
  const forms = [plain, plain.replace('.', ',')].map((form) => form.replace('.', '\\.'))
  if (new RegExp(`(^|[^0-9])(${forms.join('|')})([^0-9]|$)`).test(text)) return true
  return Number.isInteger(n) && n >= 0 && n < NUMBER_WORDS.length && new RegExp(`\\b${NUMBER_WORDS[n]}\\b`).test(text)
}

/** `input` = what the user said: with it, only fields (and benchmark numbers) that were talked about survive. */
export function validateOnboardingResult(raw: unknown, exerciseKeys: string[], input?: string): Result<OnboardingResult> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  const said = input?.toLowerCase()
  const out: OnboardingResult = {}
  const pick = <T extends string>(value: unknown, allowed: readonly T[]): T | undefined =>
    typeof value === 'string' && (allowed as readonly string[]).includes(value.trim().toLowerCase())
      ? (value.trim().toLowerCase() as T) : undefined
  const integerIn = (value: unknown, min: number, max: number): number | undefined => {
    const n = toNumber(value)
    return n !== null && Number.isInteger(n) && n >= min && n <= max ? n : undefined
  }
  out.goal = pick(raw.goal, ONBOARDING_GOALS)
  out.experience_level = pick(raw.experience_level, ONBOARDING_EXPERIENCE)
  out.training_location = pick(raw.training_location, ONBOARDING_LOCATIONS)
  out.days_per_week = integerIn(raw.days_per_week, 1, 7)
  out.age = integerIn(raw.age, 13, 100)
  const weight = toNumber(raw.body_weight_kg)
  if (weight !== null && weight >= 30 && weight <= 250) out.body_weight_kg = weight
  const injuries: string[] = []
  for (const entry of Array.isArray(raw.injuries) ? raw.injuries : []) {
    const injury = pick(entry, ONBOARDING_INJURIES)
    if (injury && !injuries.includes(injury)) injuries.push(injury)
  }
  if (injuries.length > 0) out.injuries = injuries
  const allowed = new Map(exerciseKeys.map((key) => [key.toLowerCase(), key]))
  const benchmarks: OnboardingBenchmark[] = []
  for (const entry of Array.isArray(raw.benchmarks) ? raw.benchmarks.slice(0, 6) : []) {
    if (!isRecord(entry) || typeof entry.exercise_key !== 'string') continue
    const key = allowed.size > 0 ? allowed.get(entry.exercise_key.trim().toLowerCase()) : entry.exercise_key.trim()
    const kg = toNumber(entry.weight_kg)
    if (!key || kg === null || kg < 1 || kg > 500) continue
    if (said !== undefined && !mentionsNumber(said, kg)) continue
    let reps = integerIn(entry.reps, 1, 1000)
    if (said !== undefined && reps !== undefined && !mentionsNumber(said, reps)) reps = undefined
    benchmarks.push({ exercise_key: key, weight_kg: kg, reps: Math.min(reps ?? 1, 30) })
  }
  if (benchmarks.length > 0) out.benchmarks = benchmarks
  if (said !== undefined) {
    for (const [field, evidence] of Object.entries(ONBOARDING_EVIDENCE) as [keyof OnboardingResult, RegExp][]) {
      if (out[field] !== undefined && !evidence.test(said)) delete out[field]
    }
  }
  for (const key of Object.keys(out) as (keyof OnboardingResult)[]) if (out[key] === undefined) delete out[key]
  if (Object.keys(out).length === 0) return fail('No onboarding facts found.')
  return ok(out)
}

/** Validates an exercise change: the key must be offered, numbers plausible, setup short (else dropped). */
export function validateExerciseChangeResult(raw: unknown, exerciseKeys: string[]): Result<ExerciseChangeResult> {
  if (!isRecord(raw) || typeof raw.exercise_key !== 'string') return fail('Missing "exercise_key".')
  const allowed = new Map(exerciseKeys.map((key) => [key.toLowerCase(), key]))
  const rawKey = raw.exercise_key.trim()
  if (rawKey === NEW_EXERCISE_KEY) {
    const proposal = validateNewExercise(raw.new_exercise)
    if (!proposal) return fail('Unknown exercise.')
    return ok({ exercise_key: NEW_EXERCISE_KEY, new_exercise: proposal, ...changeNumbers(raw) })
  }
  const key = allowed.get(rawKey.toLowerCase())
  if (!key) return fail('Unknown exercise.')
  return ok({ exercise_key: key, ...changeNumbers(raw) })
}

function validateNewExercise(raw: unknown): NewExercise | undefined {
  if (!isRecord(raw) || typeof raw.name !== 'string') return undefined
  const name = raw.name.trim().replace(/\s+/g, ' ')
  if (name.length < 2 || name.length > LIMITS.maxNameLength) return undefined
  const muscle = MUSCLE_GROUPS.find((m) => m === raw.muscle_group)
  const equipment = EQUIPMENT.find((e) => e === raw.equipment) ?? 'other'
  if (!muscle) return undefined
  return { name, muscle_group: muscle, equipment }
}

function changeNumbers(raw: Record<string, unknown>): Omit<ExerciseChangeResult, 'exercise_key'> {
  const out: Omit<ExerciseChangeResult, 'exercise_key'> = {}
  const kg = toNumber(raw.weight_kg)
  if (kg !== null && kg >= 0 && kg <= 500) out.weight_kg = kg
  const reps = toNumber(raw.reps)
  if (reps !== null && Number.isInteger(reps) && reps >= 1 && reps <= 50) out.reps = reps
  const setup = typeof raw.setup === 'string' ? raw.setup.trim() : ''
  if (setup.length > 0 && setup.length <= LIMITS.maxSetupLength) out.setup = setup
  return out
}

/** Validates a machine photo answer: like exercise_change, but never weights/reps, and a confidence is required. */
export function validateMachinePhotoResult(raw: unknown, exerciseKeys: string[]): Result<ExerciseChangeResult> {
  const base = validateExerciseChangeResult(raw, exerciseKeys)
  if (!base.ok) return base
  if (base.value.new_exercise) return fail('Unknown exercise.')
  const confidence = isRecord(raw) ? toNumber(raw.confidence) : null
  if (confidence === null || confidence < 0 || confidence > 1) return fail('Missing "confidence".')
  const out: ExerciseChangeResult = { exercise_key: base.value.exercise_key, confidence }
  if (base.value.setup) out.setup = base.value.setup
  return ok(out)
}

/** Validates alternatives and keeps only names from the candidate list. */
export function validateAlternativesResult(
  raw: unknown,
  candidates: string[],
): Result<{ alternatives: ExerciseAlternative[] }> {
  if (!isRecord(raw)) return fail('Result is not an object.')
  if (!Array.isArray(raw.alternatives)) return fail('Missing "alternatives".')
  const allowed = new Map(candidates.map((name) => [name.toLowerCase(), name]))
  const seen = new Set<string>()
  const alternatives: ExerciseAlternative[] = []
  for (const entry of raw.alternatives) {
    if (!isRecord(entry) || typeof entry.exercise !== 'string') continue
    const canonical = allowed.get(entry.exercise.trim().toLowerCase())
    const confidence = toNumber(entry.confidence)
    if (!canonical || seen.has(canonical) || confidence === null || confidence < 0 || confidence > 1) continue
    seen.add(canonical)
    const reason = typeof entry.reason === 'string' ? entry.reason.trim().slice(0, 140) : ''
    alternatives.push({ exercise: canonical, reason, confidence })
    if (alternatives.length >= LIMITS.maxAlternatives) break
  }
  if (alternatives.length === 0) return fail('No valid alternatives.')
  alternatives.sort((a, b) => b.confidence - a.confidence)
  return ok({ alternatives })
}

/** Extracts the JSON text from a generateContent response. */
export function extractCandidateText(response: unknown): string | null {
  if (!isRecord(response) || !Array.isArray(response.candidates)) return null
  const first = response.candidates[0]
  if (!isRecord(first) || !isRecord(first.content) || !Array.isArray(first.content.parts)) return null
  const text = first.content.parts
    .map((part) => (isRecord(part) && typeof part.text === 'string' ? part.text : ''))
    .join('')
    .trim()
  return text.length > 0 ? text : null
}

/** Simple per-user sliding window. Best effort: state lives per function isolate. */
export class RateLimiter {
  private hits = new Map<string, number[]>()
  private limit: number
  private windowMs: number

  constructor(limit: number, windowMs: number) {
    this.limit = limit
    this.windowMs = windowMs
  }

  allow(key: string, now: number = Date.now()): boolean {
    const recent = (this.hits.get(key) ?? []).filter((t) => now - t < this.windowMs)
    if (recent.length >= this.limit) {
      this.hits.set(key, recent)
      return false
    }
    recent.push(now)
    this.hits.set(key, recent)
    return true
  }
}

// Minimal client for Cloudflare Workers AI (OpenAI-compatible chat endpoint).
// Account id and token are function secrets – never in the app.
import { type Input, parseModelText, RESPONSE_SCHEMA, SYSTEM_PROMPT, TEXT_SYSTEM_PROMPT, USER_PROMPT } from './validate.ts'

export interface Configuration {
  accountId: string
  token: string
  /** Gemma 4: Apache 2.0, no EU restriction. Llama's vision models are not licensed to EU developers – never use them here. */
  model: string
  timeoutMs: number
  maxTokens: number
  /** A whole day in one text has more foods than one plate. */
  maxTextTokens: number
  /** Scans per account and day, and for everyone together (cost guard on a paid plan; the free plan stops by itself). */
  userDailyLimit: number
  totalDailyLimit: number
  endpoint: string
}

export function loadConfiguration(env: (key: string) => string | undefined): Configuration | null {
  const accountId = env('CLOUDFLARE_ACCOUNT_ID')?.trim()
  const token = env('CLOUDFLARE_AI_TOKEN')?.trim()
  if (!accountId || !token) return null
  return {
    accountId,
    token,
    model: env('FOOD_PHOTO_MODEL') || '@cf/google/gemma-4-26b-a4b-it',
    timeoutMs: Number(env('FOOD_PHOTO_TIMEOUT_MS') || 20_000),
    maxTokens: Number(env('FOOD_PHOTO_MAX_TOKENS') || 1400),
    maxTextTokens: Number(env('FOOD_TEXT_MAX_TOKENS') || 2600),
    userDailyLimit: Number(env('FOOD_PHOTO_USER_DAILY') || 20),
    totalDailyLimit: Number(env('FOOD_PHOTO_TOTAL_DAILY') || 1000),
    endpoint: env('CLOUDFLARE_ENDPOINT') || 'https://api.cloudflare.com/client/v4',
  }
}

export class AIError extends Error {
  code: 'ai_unavailable' | 'daily_limit' | 'timeout' | 'ai_invalid_response'
  status: number

  constructor(code: AIError['code'], status: number, message: string) {
    super(message)
    this.code = code
    this.status = status
  }
}

/** Cloudflare: 3036 = the free daily allocation is used up. */
const DAILY_ALLOCATION_USED = 3036

/** One photo or text → the model's JSON, not validated yet. No retries on limits: the app tells the user at once. */
export async function recognize(input: Input, config: Configuration, fetchImpl: typeof fetch = fetch): Promise<unknown> {
  const deadline = Date.now() + config.timeoutMs
  let response = await call(input, true, config, deadline, fetchImpl)
  // A model that rejects the schema still gets the format from the prompt.
  if (response.status === 400) response = await call(input, false, config, deadline, fetchImpl)
  if (response.status !== 200) throw failure(response.status, response.body)

  const envelope = response.body as { result?: unknown } | null
  const answer = (envelope?.result ?? envelope) as { choices?: { message?: { content?: unknown } }[] } | null
  const content = answer?.choices?.[0]?.message?.content
  const raw = typeof content === 'string' ? parseModelText(content) : content
  if (typeof raw !== 'object' || raw === null) throw new AIError('ai_invalid_response', 502, 'The model did not answer with JSON.')
  return raw
}

function failure(status: number, body: unknown): AIError {
  const errors = (body as { errors?: { code?: number }[] } | null)?.errors
  const code = Array.isArray(errors) ? errors[0]?.code : undefined
  if (code === DAILY_ALLOCATION_USED) return new AIError('daily_limit', 429, 'The daily allocation is used up.')
  // Only status and code: the answer could repeat parts of the request.
  console.error('food-photo: Workers AI answered', status, code ?? '-')
  return new AIError('ai_unavailable', 503, 'The model is not available.')
}

const messages = (input: Input) => 'text' in input
  ? [{ role: 'system', content: TEXT_SYSTEM_PROMPT }, { role: 'user', content: `Das wurde gesagt:\n"""\n${input.text}\n"""` }]
  : [{ role: 'system', content: SYSTEM_PROMPT }, {
      role: 'user',
      content: [
        { type: 'image_url', image_url: { url: `data:image/jpeg;base64,${input.image}` } },
        { type: 'text', text: USER_PROMPT },
      ],
    }]

async function call(
  input: Input,
  withSchema: boolean,
  config: Configuration,
  deadline: number,
  fetchImpl: typeof fetch,
): Promise<{ status: number; body: unknown }> {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), Math.max(1, deadline - Date.now()))
  try {
    const response = await fetchImpl(`${config.endpoint}/accounts/${encodeURIComponent(config.accountId)}/ai/v1/chat/completions`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${config.token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        model: config.model,
        messages: messages(input),
        temperature: 0.1,
        max_completion_tokens: 'text' in input ? config.maxTextTokens : config.maxTokens,
        // On by default: costs seconds and tokens for no better answer here.
        chat_template_kwargs: { enable_thinking: false },
        ...(withSchema && { response_format: { type: 'json_schema', json_schema: { name: 'foods', schema: RESPONSE_SCHEMA } } }),
      }),
      signal: controller.signal,
    })
    const text = await response.text()
    let body: unknown = null
    try {
      body = JSON.parse(text)
    } catch {
      // Not JSON (gateway error page): the status is enough.
    }
    return { status: response.status, body }
  } catch (error) {
    if (error instanceof Error && error.name === 'AbortError') throw new AIError('timeout', 504, 'The model did not answer in time.')
    throw new AIError('ai_unavailable', 503, 'The model could not be reached.')
  } finally {
    clearTimeout(timer)
  }
}

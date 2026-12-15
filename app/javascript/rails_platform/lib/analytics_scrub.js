// Browser twin of lib/rails_platform/analytics/scrub.rb: strips personal
// and financial data from every posthog-js event before it is sent. Keep
// the two in step (same keys, same masks). The app's extra keys, masked
// path segments and text masks arrive through configure().

const FILTERED = "[FILTERED]"

const DROPPED_KEYS = new Set(["$ip", "$job_arguments", "$request_params", "$title", "title"])

const SENSITIVE_KEYS = [
  "passw", "secret", "token", "credential", "api_?key", "auth", "cookie", "session_key",
  "e_?mail", "cpf", "cnpj", "\\brg\\b", "phone", "telefone", "celular", "whatsapp",
  "account_?(?:number|identifier|digit|code)", "agenc", "bank_?branch", "iban", "pix",
  "card_?number", "last_?4", "last_?four", "cvv", "cvc", "expir",
  "amount", "balance", "valor", "saldo", "price", "salary", "income", "total_cents", "_cents$",
  "address", "endereco", "zip", "cep$", "birth", "nascimento", "(?:^|_)otp(?:_|$)",
  "^(?:first_|last_|full_|user_|family_)?name$", "description", "memo", "payee", "payer",
  "merchant", "counterparty", "beneficiar", "content", "message_text", "prompt", "chat_id"
]

// Values PostHog needs verbatim. "token" is the project key posthog-js sends.
const UNTOUCHED_KEYS = new Set([
  "token", "distinct_id", "$device_id", "$session_id", "$window_id", "$insert_id", "$anon_distinct_id",
  "$user_agent", "$raw_user_agent", "$lib", "$lib_version", "$exception_fingerprint",
  "$pageview_id", "$prev_pageview_id", "$feature_flag_request_id", "$user_id", "$trace_id", "$span_id",
  "stacktrace"
])

const URL_KEY = /url|href|pathname|referr?er|^\$request_path$/i

const TEXT_MASKS = [
  [/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, "[EMAIL]"],
  [/Bearer\s+\S+/gi, "Bearer [TOKEN]"],
  [/(?:phx|phc|sk|pk)_[A-Za-z0-9]+/g, "[TOKEN]"],
  [/[A-Za-z0-9_-]{32,}/g, "[TOKEN]"],
  [/\d{2}\.?\d{3}\.?\d{3}\/?\d{4}-?\d{2}/g, "[CNPJ]"],
  [/\d{3}\.?\d{3}\.?\d{3}-?\d{2}/g, "[CPF]"],
  [/R\$\s*-?\s*\d[\d.,]*/g, "[AMOUNT]"],
  [/(?:\d{4}[ -]?){3}\d{1,4}/g, "[CARD]"],
  [/(?<!\d)(?:(?:\+55\s?)?\(?\d{2}\)?[\s-]?)?(?:9\s?)?\d{4}[\s-]\d{4}(?!\d)/g, "[PHONE]"],
  [/(?<!\d)\d{5}-\d{3}(?!\d)/g, "[CEP]"],
  [/\d{1,3}(?:\.\d{3})+,\d{2}|\d+,\d{2}/g, "[AMOUNT]"],
  [/\d+\.\d{2}(?![.\d])/g, "[AMOUNT]"],
  [/\d{4,}-\d{1,2}|\d{5,}/g, "[NUMBER]"]
]

let sensitiveKey = new RegExp(SENSITIVE_KEYS.join("|"), "i")
let maskedSegments = {}
let textMasks = TEXT_MASKS

// The app's config.analytics_sensitive_keys, analytics_masked_path_segments
// and analytics_text_masks (ahead of the defaults, as on the server).
export function configure({ sensitiveKeys = [], maskedSegments: segments = {}, textMasks: masks = {} } = {}) {
  sensitiveKey = new RegExp(SENSITIVE_KEYS.concat(sensitiveKeys).join("|"), "i")
  maskedSegments = segments
  textMasks = Object.entries(masks).flatMap(([source, replacement]) => {
    try {
      return [[new RegExp(source, "g"), replacement]]
    } catch {
      console.warn(`analytics: skipping text mask ${source}, not a valid JavaScript regex`)
      return []
    }
  }).concat(TEXT_MASKS)
}

function isSensitiveKey(name) {
  const key = name.startsWith("$context_") ? name.slice("$context_".length) : name
  return !key.startsWith("$") && sensitiveKey.test(key)
}

function pathSegment(segment) {
  if (/^\d+$/.test(segment)) return ":id"
  if (/^[A-Za-z0-9_-]{20,}$/.test(segment) || /^[0-9a-f-]{32,}$/i.test(segment)) return ":token"
  return segment
}

export function scrubText(value) {
  return textMasks.reduce((masked, [pattern, replacement]) => masked.replace(pattern, replacement), value)
}

// "https://host/payables/123/edit?x=1#y" -> "https://host/payables/:id/edit"
export function scrubUrl(value) {
  const base = value.split(/[?#]/, 1)[0]
  const prefix = (base.match(/^[a-z][a-z0-9+.-]*:\/\/[^/]*/i) || [""])[0]
  const segments = base.slice(prefix.length).split("/")
  const path = segments.map((segment, index) => {
    const previous = index > 0 ? segments[index - 1] : null
    if (previous !== null && Object.hasOwn(maskedSegments, previous) && segment) return maskedSegments[previous]
    return pathSegment(segment)
  }).join("/")
  return scrubText(prefix + path)
}

function scrubValue(name, value) {
  if (UNTOUCHED_KEYS.has(name)) return value
  if (isSensitiveKey(name)) return FILTERED
  if (Array.isArray(value)) return value.map((item) => scrubValue(name, item))
  if (value && typeof value === "object") return scrubObject(value)
  // URLs by key ($current_url, $referrer...) or by value: posthog-js also
  // nests them under short keys, e.g. $set_once.$initial_person_info.u / .r.
  if (typeof value === "string") return URL_KEY.test(name) || /^https?:\/\//i.test(value) ? scrubUrl(value) : scrubText(value)
  return value
}

export function scrubObject(object) {
  const clean = {}
  for (const [key, value] of Object.entries(object)) {
    if (DROPPED_KEYS.has(key)) continue
    clean[key] = scrubValue(key, value)
  }
  return clean
}

// posthog-js before_send hook. Returning the event sends it; null drops it.
export function beforeSend(event) {
  if (!event) return event
  for (const field of ["properties", "$set", "$set_once"]) {
    if (event[field] && typeof event[field] === "object") event[field] = scrubObject(event[field])
  }
  return event
}

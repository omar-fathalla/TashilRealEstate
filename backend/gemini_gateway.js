const crypto = require("crypto");
const net = require("net");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { defineSecret, defineString, defineInt } = require("firebase-functions/params");
const logger = require("firebase-functions/logger");
const { FieldValue, Timestamp, getFirestore } = require("firebase-admin/firestore");

const { appCheckEnforced } = require("./config");
const { requireRole } = require("./authz");
const { advisorSystemPrompt, ADVISOR_COUNTRIES, ADVISOR_LANGUAGES } = require("./advisor_prompt");

const GEMINI_API_KEY = defineSecret("GEMINI_API_KEY");
// Server-side model setting. Change it with the GEMINI_MODEL param (backend/.env.<project>
// or the environment) and redeploy; the client never picks the model.
const GEMINI_MODEL = defineString("GEMINI_MODEL", { default: "gemini-3.5-flash" });
// TAQ-527: the AI market advisor (feature market_index) is a conversational Gemini chat with Google Search
// grounding, so it has its own model and thinking budget. This is the one place its model is set
// (GEMINI_ADVISOR_MODEL in backend/.env.<project>, then redeploy functions:geminiGenerate). The default is
// the newest Flash model the Gemini API lists for our key ("gemini-3.8-flash"). The client never picks it.
const GEMINI_ADVISOR_MODEL = defineString("GEMINI_ADVISOR_MODEL", { default: "gemini-3.8-flash" });
// Reasoning effort for the advisor's answers (the global budget of 0 turns thinking off). Gemini 3.x models
// take a thinkingLevel, not the legacy thinkingBudget. Allowed: "low" (default, ~12 s with Search on 3.8)
// or "medium" (~22 s). "minimal" is rejected by gemini-3.8-flash, so it is not allowed here either.
const GEMINI_ADVISOR_THINKING_LEVEL = defineString("GEMINI_ADVISOR_THINKING_LEVEL", { default: "low" });
// TAQ-532: a global daily ceiling on advisor questions from signed-in users, all users together (UTC day).
// The per-user cap (30) alone does not bound the cost when many accounts are created, so this is the
// backstop. Change it with GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP in backend/.env.<project> and redeploy
// functions:geminiGenerate. Visitors have their own shared ceiling (LIMITS.visitorsPerDay).
const GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP = defineInt("GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP", { default: 2000 });
const DEFAULT_ADVISOR_GLOBAL_DAILY_USER_CAP = 2000;
const ADVISOR_GLOBAL_DOC = "advisor_users_global";

// Thinking tokens count against maxOutputTokens, so a small limit can be spent on thinking and
// leave a cut-off answer. The budget is set here, never by the client. 0 turns thinking off,
// a positive value caps it, -1 sends no thinkingConfig (the model's own default).
const GEMINI_THINKING_BUDGET = defineInt("GEMINI_THINKING_BUDGET", { default: 0 });
const MAX_THINKING_BUDGET = 24576;

const GEMINI_ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/models";
const RATE_LIMIT_COLLECTION = "AiRateLimits";
// TAQ-334: a run's client idempotency key. A repeated key from the same caller within 10 minutes
// gets the stored answer back without counting again. Server-only; clients can't read it (no rule
// matches this collection). Only valuation answers are stored.
const IDEMPOTENCY_COLLECTION = "AiIdempotency";
const IDEMPOTENCY_TTL_MS = 10 * 60 * 1000;
const IDEMPOTENT_FEATURES = new Set(["valuation"]);
const REQUEST_ID_PATTERN = /^[A-Za-z0-9_-]{16,64}$/;

// TAQ-342: a valuation counts only when Gemini's answer is usable: finished normally, the text is a
// JSON object, its currency is the country's own and the monthly rent is in a sane range. Anything
// else is refunded on the server and never stored under the run key.
const VALUATION_MARKETS = {
  EG: { currency: "EGP", minRent: 1000, maxRent: 2000000 },
  AE: { currency: "AED", minRent: 1000, maxRent: 1000000 },
};
const FINISH_REASONS = new Set(["STOP", "MAX_TOKENS", "SAFETY", "RECITATION", "LANGUAGE", "BLOCKLIST",
  "PROHIBITED_CONTENT", "SPII", "MALFORMED_FUNCTION_CALL", "OTHER", "FINISH_REASON_UNSPECIFIED"]);

const DEFAULT_MODEL = "gemini-3.5-flash";
const DEFAULT_ADVISOR_MODEL = "gemini-3.8-flash";
// Features that run on their own model / thinking budget instead of the global ones.
const ADVISOR_FEATURES = new Set(["market_index"]);
const ADVISOR_THINKING_LEVELS = new Set(["low", "medium"]);
const DEFAULT_ADVISOR_THINKING_LEVEL = "low";
// TAQ-527: what one advisor request may contain. The app sends at most 10 earlier turns plus the question.
const ADVISOR_MAX_CONTENTS = 21;
const ADVISOR_MAX_TURN_CHARS = 4000;
// TAQ-527: the advisor's daily allowance per caller (UTC day, same mechanism as the valuation cap). A
// visitor is keyed by the same App Check / IP bucket as valuation. A call Gemini does not answer with a
// 200 is handed back, so only answered questions count.
const ADVISOR_DAILY_LIMITS = { user: 30, visitor: 5 };
const ALLOWED_MODELS = new Set([
  "gemini-3.5-flash",
  "gemini-3.8-flash",
  "gemini-flash-latest",
  "gemini-flash-lite-latest",
]);

// Model ids older app builds still send, including retired ones. TAQ-326: whatever the client
// sends is ignored (every call runs on the configured model); this list only sorts a sent value
// into a log bucket, so the raw string is never logged.
const MODEL_ALIASES = {
  "gemini-1.5-flash": true,
  "gemini-2.0-flash": true,
  "gemini-2.0-flash-vision": true,
  "gemini-2.5-flash": true,
  "gemini-2.5-flash-lite": true,
  "gemini-2.5-embed": true,
  "gemini-3.6-flash": true,
  "gemini-3.8-pro": true,
  "gemini-3.8-flagship": true,
  "gemini-3.8-analyst": true,
  "gemini-3.8-creative": true,
};

// Listing a property and reading lease/ID documents belong to the owner and agency portals,
// and to platform staff who support them. Investor is deliberately not here: investors do not
// list properties or hold leases, and OCR reads national IDs and contracts, so they have no use
// for either feature and no business processing other people's documents. They keep every
// visitor-level AI feature (valuation, search, market index, advisor) under the per-user quota.
const PORTAL_ROLES = ["Owner", "AgencyAdmin", "Admin", "SuperAdmin"];
// TAQ-169: agency agents help list properties, but OCR (national IDs, contracts) stays off for them.
const ONBOARDING_ROLES = [...PORTAL_ROLES, "AgencyAgent"];

// `visitor`: reachable from public pages, so signed-out callers may use it under the
// per-IP limit. `inline`: may carry base64 images or PDFs. `roles`: signed-in callers must
// hold one of these roles (custom claim, or the profile document for self-service roles).
const FEATURES = {
  valuation: { visitor: true, inline: false },
  geocoding: { visitor: true, inline: false },
  market_index: { visitor: true, inline: false },
  image_moderation: { visitor: true, inline: true },
  voice_broker: { visitor: true, inline: false },
  semantic_search: { visitor: true, inline: false },
  legal_advisor: { visitor: true, inline: false },
  onboarding: { visitor: false, inline: false, roles: ONBOARDING_ROLES },
  document_ocr: { visitor: false, inline: true, roles: PORTAL_ROLES },
};

const LIMITS = {
  user: { perMinute: 20, perDay: 200 },
  visitor: { perMinute: 10, perDay: 60 },
  // Shared ceiling for all signed-out traffic, so rotating IPs cannot run up the bill.
  visitorsPerDay: 3000,
};

// TAQ-322: AI valuations have their own daily allowance, per signed-in user and per visitor IP
// bucket, checked in the same transaction as the limits above and reset at UTC midnight. A unit
// is kept only when Gemini answers 200; anything else is handed back here on the server, once.
// The client cannot refund or read anyone else's count.
const FEATURE_DAILY_LIMITS = {
  valuation: { user: 15, visitor: 3 },
  // TAQ-527: the AI market advisor (see ADVISOR_DAILY_LIMITS).
  market_index: ADVISOR_DAILY_LIMITS,
};

const CAPS = {
  requestBytes: 6 * 1024 * 1024,
  textChars: 40000,
  inlineBase64Chars: 5 * 1024 * 1024,
  contents: 24,
  partsPerContent: 16,
  functionDeclarations: 8,
  minOutputTokens: 1024,
  maxOutputTokens: 4096,
};

const INLINE_MIME_TYPES = new Set([
  "image/jpeg",
  "image/png",
  "image/webp",
  "image/heic",
  "image/heif",
  "application/pdf",
]);
const RESPONSE_MIME_TYPES = new Set(["application/json", "text/plain"]);
const UPSTREAM_TIMEOUT_MS = 45000;

// TAQ-409: the app says how long it waits (`deadlineMs`). The server stops asking Gemini DEADLINE_MARGIN_MS
// before that, so a call the app is about to give up on ends as a refunded error (releaseHold), never
// as a settled 200 the app will not see. A missing or out-of-range value keeps the default.
const MIN_CLIENT_DEADLINE_MS = 5000;
const MAX_CLIENT_DEADLINE_MS = 120000;
// TAQ-427: 8 s (it was 4 s). The app's clock also covers the token fetches, the network and a cold start,
// which took 4-6 s in Retest 18, so 4 s was not enough. A short deadline (voice fill, 15 s) keeps a smaller
// margin (30 %), so its server limit does not drop below the answers it needs (1.6-4.7 s).
const DEADLINE_MARGIN_MS = 8000;
const DEADLINE_MARGIN_RATIO = 0.3;

// TAQ-532: the advisor's upstream deadline is fixed by the server. The client's deadlineMs is ignored for it:
// a caller who could pick a 3.5 s deadline could abort every call and, because aborted calls were
// refunded, bypass the daily caps while Gemini may still bill the request. The app waits 55 s for the
// advisor, so 45 s here ends before the app gives up. A test can lower it through deps.advisorTimeoutMs.
const ADVISOR_UPSTREAM_TIMEOUT_MS = UPSTREAM_TIMEOUT_MS;
// TAQ-532: the same for valuation, which has a daily cap (15 signed in, 3 per visitor) that forced aborts
// could otherwise bypass. The app gives a valuation 28 s from the tap (address check, token fetches,
// network and a cold start included), so the server stops asking Gemini at 22 s. A late answer the app
// missed is still stored under the run key (TAQ-334), so the next tap gets it without a second unit.
const VALUATION_UPSTREAM_TIMEOUT_MS = 22000;
// TAQ-536: the same for the other visitor features. A forced short deadline plus the refund on abort let a
// caller dodge the general daily limit (and the shared visitor ceiling) while Gemini may still bill the call.
// Each value is what the app needs and ends before the app's own wait: legal audit 32 s (the app waits 40 s,
// the value it always got), geocoding 7 s (the app waits 8 s), the rest 45 s (the app's default wait is 55 s,
// and 45 s is what they got when no deadline was sent). onboarding and document_ocr (role-gated, signed in) still
// follow the client's deadlineMs (TAQ-409).
const FEATURE_UPSTREAM_TIMEOUTS_MS = {
  legal_advisor: 32000,
  geocoding: 7000,
  image_moderation: UPSTREAM_TIMEOUT_MS,
  voice_broker: UPSTREAM_TIMEOUT_MS,
  semantic_search: UPSTREAM_TIMEOUT_MS,
};

/**
 * TAQ-532: features whose upstream deadline the server fixes (the client's deadlineMs is ignored) and whose
 * daily unit is kept when the call is aborted or the connection is lost. Null for every other feature.
 */
function serverDeadlineFor(feature) {
  if (ADVISOR_FEATURES.has(feature)) return deps.advisorTimeoutMs;
  if (feature === "valuation") return deps.valuationTimeoutMs;
  return Object.prototype.hasOwnProperty.call(deps.featureTimeoutsMs, feature) ? deps.featureTimeoutsMs[feature] : null;
}

function upstreamTimeoutFor(deadlineMs) {
  const n = Number(deadlineMs);
  if (typeof deadlineMs !== "number" || !Number.isFinite(n) || n < MIN_CLIENT_DEADLINE_MS || n > MAX_CLIENT_DEADLINE_MS) {
    return UPSTREAM_TIMEOUT_MS;
  }
  const margin = Math.min(DEADLINE_MARGIN_MS, Math.floor(n * DEADLINE_MARGIN_RATIO));
  return Math.min(UPSTREAM_TIMEOUT_MS, n - margin);
}

// Swapped in tests so no request leaves the machine and the clock can be moved.
const deps = {
  fetch: (...args) => fetch(...args),
  now: () => Date.now(),
  advisorTimeoutMs: ADVISOR_UPSTREAM_TIMEOUT_MS,
  valuationTimeoutMs: VALUATION_UPSTREAM_TIMEOUT_MS,
  // TAQ-536: per-feature server deadlines (a test can lower one).
  featureTimeoutsMs: { ...FEATURE_UPSTREAM_TIMEOUTS_MS },
  // TAQ-334: how a repeated key waits for the first call's answer (40 x 500 ms).
  pollMs: 500,
  pollTries: 40,
};

function invalid(message) {
  return new HttpsError("invalid-argument", message);
}

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

/** The server-configured model; an unset or non-allowlisted value falls back to the built-in default. */
function configuredModel() {
  let value;
  try {
    value = String(GEMINI_MODEL.value() || "").trim();
  } catch (error) {
    value = "";
  }
  if (ALLOWED_MODELS.has(value)) return value;
  if (value) logger.warn("GEMINI_MODEL is not an allowed model; using the default", { configured: value, fallback: DEFAULT_MODEL });
  return DEFAULT_MODEL;
}

/**
 * TAQ-527: the model a feature runs on. The advisor uses GEMINI_ADVISOR_MODEL; if that is unset or not
 * allowlisted it falls back to the global configured model, so a retired advisor model never leaves it
 * without an answer.
 */
function modelForFeature(feature) {
  if (!ADVISOR_FEATURES.has(feature)) return configuredModel();
  let value;
  try {
    value = String(GEMINI_ADVISOR_MODEL.value() || "").trim();
  } catch (error) {
    value = "";
  }
  // Unset (tests, emulator): a deployed function always has the param's default written to its env.
  if (!value) value = DEFAULT_ADVISOR_MODEL;
  if (ALLOWED_MODELS.has(value)) return value;
  logger.warn("GEMINI_ADVISOR_MODEL is not an allowed model; using the global model", { configured: value, fallback: configuredModel() });
  return configuredModel();
}

/** TAQ-326: which list a client-sent model falls in; the value itself is never kept or logged. */
function clientModelBucket(requested) {
  if (typeof requested !== "string") return "not-a-string";
  const name = requested.trim();
  if (ALLOWED_MODELS.has(name)) return "allowlisted";
  if (Object.prototype.hasOwnProperty.call(MODEL_ALIASES, name)) return "legacy-alias";
  return "unknown";
}

const CLIENT_MODEL_LOG_INTERVAL_MS = 10 * 60 * 1000;
const clientModelLogged = new Map();

/**
 * TAQ-326: the model is chosen on the server only. A model sent by an (older) app is ignored;
 * that one was sent is logged with its bucket and feature, at most once per bucket and feature
 * every 10 minutes per instance. Never the raw string, never any user content.
 */
function noteClientModel(requested, feature) {
  if (requested === undefined || requested === null || requested === "") return;
  const bucket = clientModelBucket(requested);
  const key = `${feature}:${bucket}`;
  const now = deps.now();
  const last = clientModelLogged.get(key);
  if (last !== undefined && now - last < CLIENT_MODEL_LOG_INTERVAL_MS) return;
  clientModelLogged.set(key, now);
  logger.info("geminiGenerate ignored a client-sent model", { feature, bucket });
}

/** The server-configured thinking budget; null means "send no thinkingConfig". */
function configuredThinkingBudget() {
  let value;
  try {
    value = GEMINI_THINKING_BUDGET.value();
  } catch (error) {
    value = 0;
  }
  if (value === -1) return null;
  if (Number.isInteger(value) && value >= 0 && value <= MAX_THINKING_BUDGET) return value;
  logger.warn("GEMINI_THINKING_BUDGET is invalid; using 0", { configured: value });
  return 0;
}

/**
 * TAQ-532: today's global ceiling on signed-in advisor questions. Unset (tests, emulator) or not a positive
 * whole number falls back to the default; a deployed function always has the param in its environment.
 */
function advisorGlobalUserCap() {
  let value;
  try {
    value = Number(GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP.value());
  } catch (error) {
    value = NaN;
  }
  if (Number.isInteger(value) && value > 0) return value;
  if (Number.isFinite(value) && value !== 0) logger.warn("GEMINI_ADVISOR_GLOBAL_DAILY_USER_CAP is invalid; using the default", { configured: value });
  return DEFAULT_ADVISOR_GLOBAL_DAILY_USER_CAP;
}

/**
 * TAQ-527: the advisor's reasoning level, "low" or "medium". Unset (tests, emulator) or invalid falls back to
 * "low"; a deployed function always has the param's default in its environment.
 */
function advisorThinkingLevel() {
  let value = "";
  try {
    value = String(GEMINI_ADVISOR_THINKING_LEVEL.value() || "").trim().toLowerCase();
  } catch (error) {
    value = "";
  }
  if (!value) return DEFAULT_ADVISOR_THINKING_LEVEL;
  if (ADVISOR_THINKING_LEVELS.has(value)) return value;
  logger.warn("GEMINI_ADVISOR_THINKING_LEVEL is invalid; using low", { configured: value });
  return DEFAULT_ADVISOR_THINKING_LEVEL;
}

/**
 * Adds the server-owned thinking setting. Any thinkingConfig from the client was already dropped. The advisor
 * on a Gemini 3.x model gets thinkingLevel (the legacy thinkingBudget is not used for 3.x); on any other
 * model it gets no thinkingConfig. Every other feature keeps the global thinking budget.
 */
function applyThinkingBudget(body, feature, model) {
  if (ADVISOR_FEATURES.has(feature)) {
    if (!/^gemini-3/.test(String(model || ""))) return body;
    return { ...body, generationConfig: { ...body.generationConfig, thinkingConfig: { thinkingLevel: advisorThinkingLevel() } } };
  }
  const budget = configuredThinkingBudget();
  if (budget === null) return body;
  return { ...body, generationConfig: { ...body.generationConfig, thinkingConfig: { thinkingBudget: budget } } };
}

/** TAQ-527: the app's country and language for the advisor (only EG/AE and ar/en/hi; anything else is the default). */
function advisorContext(data) {
  const context = isPlainObject(data) && isPlainObject(data.context) ? data.context : {};
  return {
    country: Object.prototype.hasOwnProperty.call(ADVISOR_COUNTRIES, context.country) ? context.country : "EG",
    lang: Object.prototype.hasOwnProperty.call(ADVISOR_LANGUAGES, context.lang) ? context.lang : "en",
  };
}

/** TAQ-342: the client's country for a valuation (only EG or AE); anything else is "unknown". */
function valuationCountry(data) {
  const context = isPlainObject(data.context) ? data.context : {};
  return Object.prototype.hasOwnProperty.call(VALUATION_MARKETS, context.country) ? context.country : "unknown";
}

function stripFences(text) {
  let t = text.trim();
  if (t.startsWith("```json")) t = t.slice(7);
  else if (t.startsWith("```")) t = t.slice(3);
  if (t.endsWith("```")) t = t.slice(0, -3);
  return t.trim();
}

/**
 * TAQ-342: whether a valuation answer is usable, plus sizes and enums for the log. Never returns or
 * logs any of the answer's text.
 */
function checkValuationAnswer(payload, country) {
  const candidates = isPlainObject(payload) && Array.isArray(payload.candidates) ? payload.candidates : [];
  const candidate = isPlainObject(candidates[0]) ? candidates[0] : null;
  const rawReason = candidate && typeof candidate.finishReason === "string" ? candidate.finishReason : "NONE";
  const finishReason = FINISH_REASONS.has(rawReason) ? rawReason : rawReason === "NONE" ? "NONE" : "OTHER";
  const parts = candidate && isPlainObject(candidate.content) && Array.isArray(candidate.content.parts) ? candidate.content.parts : [];
  const text = parts
    .filter((part) => isPlainObject(part) && part.thought !== true && typeof part.text === "string")
    .map((part) => part.text)
    .join("");
  const usage = isPlainObject(payload && payload.usageMetadata) ? payload.usageMetadata : {};
  const info = {
    finishReason,
    parts: parts.length,
    answerChars: text.length,
    outputTokens: Number.isInteger(usage.candidatesTokenCount) ? usage.candidatesTokenCount : null,
    thoughtsTokens: Number.isInteger(usage.thoughtsTokenCount) ? usage.thoughtsTokenCount : null,
    country,
  };
  const verdict = (reason) => ({ usable: reason === "ok", reason, info });
  if (!candidate) return verdict("no_candidate");
  if (finishReason !== "STOP") return verdict("finish_reason");
  if (!text.trim()) return verdict("no_text");
  let parsed;
  try {
    parsed = JSON.parse(stripFences(text));
  } catch (error) {
    return verdict("not_json");
  }
  if (!isPlainObject(parsed)) return verdict("not_json");
  const market = VALUATION_MARKETS[country];
  if (!market) return verdict("country");
  if (parsed.currency !== market.currency) return verdict("currency");
  const rent = parsed.estimatedRent;
  if (typeof rent !== "number" || !Number.isFinite(rent) || rent <= 0) return verdict("no_rent");
  if (rent < market.minRent || rent > market.maxRent) return verdict("rent_range");
  return verdict("ok");
}

function isModelNotFound(result) {
  return result.status === 404;
}

function sanitizePart(part, feature, totals) {
  if (!isPlainObject(part)) throw invalid("Each part must be an object.");
  if (typeof part.text === "string") {
    totals.textChars += part.text.length;
    return { text: part.text };
  }
  const inline = part.inline_data || part.inlineData;
  if (inline !== undefined) {
    if (!FEATURES[feature].inline) throw invalid("This feature does not accept files.");
    const mimeType = isPlainObject(inline) ? inline.mime_type || inline.mimeType : null;
    const data = isPlainObject(inline) ? inline.data : null;
    if (typeof mimeType !== "string" || !INLINE_MIME_TYPES.has(mimeType.toLowerCase())) {
      throw invalid("This file type is not allowed.");
    }
    if (typeof data !== "string" || data.length === 0) throw invalid("File data is missing.");
    totals.inlineChars += data.length;
    return { inline_data: { mime_type: mimeType.toLowerCase(), data } };
  }
  throw invalid("Only text and file parts are allowed.");
}

function sanitizeParts(parts, feature, totals) {
  if (!Array.isArray(parts) || parts.length === 0) throw invalid("parts must be a non-empty list.");
  if (parts.length > CAPS.partsPerContent) throw invalid("Too many parts.");
  return parts.map((part) => sanitizePart(part, feature, totals));
}

function sanitizeTools(tools, totals) {
  if (tools === undefined) return undefined;
  if (!Array.isArray(tools) || tools.length > 2) throw invalid("tools must be a short list.");
  return tools.map((tool) => {
    if (!isPlainObject(tool)) throw invalid("Each tool must be an object.");
    if (tool.google_search !== undefined || tool.googleSearch !== undefined) {
      return { google_search: {} };
    }
    const declarations = tool.function_declarations || tool.functionDeclarations;
    if (Array.isArray(declarations)) {
      if (declarations.length === 0 || declarations.length > CAPS.functionDeclarations) {
        throw invalid("Too many function declarations.");
      }
      for (const declaration of declarations) {
        if (!isPlainObject(declaration) || typeof declaration.name !== "string") {
          throw invalid("Each function declaration needs a name.");
        }
      }
      totals.textChars += JSON.stringify(declarations).length;
      return { function_declarations: declarations };
    }
    throw invalid("Only Google Search and function tools are allowed.");
  });
}

function sanitizeGenerationConfig(config) {
  if (config === undefined) return undefined;
  if (!isPlainObject(config)) throw invalid("generationConfig must be an object.");
  const out = {};
  const number = (key, min, max) => {
    if (config[key] === undefined) return;
    const value = config[key];
    if (typeof value !== "number" || !Number.isFinite(value) || value < min || value > max) throw invalid(`${key} is out of range.`);
    out[key] = value;
  };
  number("temperature", 0, 2);
  number("topP", 0, 1);
  number("topK", 1, 100);
  if (config.maxOutputTokens !== undefined) {
    const tokens = config.maxOutputTokens;
    // A real integer only: true, [2000], "2000" and 2000.5 all coerce to a number in JS.
    if (typeof tokens !== "number" || !Number.isInteger(tokens) || tokens < 1) {
      throw invalid("maxOutputTokens must be a positive integer.");
    }
    out.maxOutputTokens = Math.min(Math.max(tokens, CAPS.minOutputTokens), CAPS.maxOutputTokens);
  }
  if (config.responseMimeType !== undefined) {
    if (!RESPONSE_MIME_TYPES.has(config.responseMimeType)) throw invalid("responseMimeType is not allowed.");
    out.responseMimeType = config.responseMimeType;
  }
  return out;
}

/**
 * TAQ-527: the advisor request is rebuilt by the server. The system prompt and the Google Search tool are the
 * server's own (whatever the client sent is ignored); generationConfig keeps only maxOutputTokens (Gemini 3.x
 * is meant to run at its default temperature); and the conversation must be a real one: at most 21 contents,
 * each a single text part, starting with the user, alternating user/model, ending with the user's question.
 */
function sanitizeAdvisorRequest(request, context) {
  if (!isPlainObject(request)) throw invalid("request must be an object.");
  if (JSON.stringify(request).length > CAPS.requestBytes) throw invalid("The request is too large.");
  const { contents } = request;
  if (!Array.isArray(contents) || contents.length === 0) throw invalid("contents must be a non-empty list.");
  if (contents.length > ADVISOR_MAX_CONTENTS) throw invalid("Too many conversation turns.");
  if (contents.length % 2 === 0) throw invalid("The conversation must end with the user's message.");

  const totals = { textChars: 0, inlineChars: 0 };
  const body = {
    system_instruction: { parts: [{ text: advisorSystemPrompt({ ...context, now: deps.now() }) }] },
    contents: contents.map((content, index) => {
      if (!isPlainObject(content)) throw invalid("Each content entry must be an object.");
      const expected = index % 2 === 0 ? "user" : "model";
      const role = content.role === undefined ? "user" : content.role;
      if (role !== expected) throw invalid("The conversation must start with the user and alternate user and model.");
      const parts = sanitizeParts(content.parts, "market_index", totals);
      if (parts.length !== 1 || typeof parts[0].text !== "string") throw invalid("Each turn must be one text part.");
      if (parts[0].text.length > ADVISOR_MAX_TURN_CHARS) throw invalid("A turn is too long.");
      return { role: expected, parts };
    }),
    tools: [{ google_search: {} }],
  };
  const generationConfig = sanitizeGenerationConfig(request.generationConfig);
  const tokens = generationConfig && generationConfig.maxOutputTokens;
  body.generationConfig = { maxOutputTokens: tokens === undefined ? CAPS.maxOutputTokens : tokens };
  if (totals.textChars > CAPS.textChars) throw invalid("The prompt is too long.");
  return { body, totals };
}

/**
 * Rebuilds the Gemini request from the allowed fields only and enforces the size caps.
 * Returns the body to send upstream plus the counted sizes (for logs; never the text).
 */
function sanitizeRequest(feature, request, context) {
  if (ADVISOR_FEATURES.has(feature)) return sanitizeAdvisorRequest(request, context || advisorContext({}));
  if (!isPlainObject(request)) throw invalid("request must be an object.");
  if (JSON.stringify(request).length > CAPS.requestBytes) throw invalid("The request is too large.");

  const totals = { textChars: 0, inlineChars: 0 };
  const { contents } = request;
  if (!Array.isArray(contents) || contents.length === 0) throw invalid("contents must be a non-empty list.");
  if (contents.length > CAPS.contents) throw invalid("Too many conversation turns.");

  const body = {
    contents: contents.map((content) => {
      if (!isPlainObject(content)) throw invalid("Each content entry must be an object.");
      const role = content.role === undefined ? "user" : content.role;
      if (role !== "user" && role !== "model") throw invalid("role must be user or model.");
      return { role, parts: sanitizeParts(content.parts, feature, totals) };
    }),
  };

  const system = request.system_instruction || request.systemInstruction;
  if (system !== undefined) {
    if (!isPlainObject(system)) throw invalid("system_instruction must be an object.");
    const parts = sanitizeParts(system.parts, feature, totals);
    if (parts.some((part) => part.text === undefined)) throw invalid("system_instruction must be text.");
    body.system_instruction = { parts };
  }

  const tools = sanitizeTools(request.tools, totals);
  if (tools) body.tools = tools;
  const generationConfig = sanitizeGenerationConfig(request.generationConfig);
  if (generationConfig) body.generationConfig = generationConfig;

  if (totals.textChars > CAPS.textChars) throw invalid("The prompt is too long.");
  if (totals.inlineChars > CAPS.inlineBase64Chars) throw invalid("The attached file is too large.");
  return { body, totals };
}

/**
 * How many proxies in front of the function append to X-Forwarded-For. A proxy appends the
 * address it received the request from, so the client's IP is this many entries from the
 * right; everything to its left is whatever the client sent and is never trusted.
 *  - 1 (default): the callable is reached on its own cloudfunctions.net / run.app URL, and
 *    Google's front end appends the caller's IP as the last entry.
 *  - 2: an external Application Load Balancer (or another trusted proxy) sits in front and
 *    appends its own entry after the client's.
 * Set VISITOR_IP_TRUSTED_HOPS in the functions environment if the deployment differs, and
 * check it on a non-prod deploy first (docs/SECURITY_SETUP.md, "Visitor rate limits").
 */
function trustedHops(env = process.env) {
  const hops = Number(env.VISITOR_IP_TRUSTED_HOPS || 1);
  return Number.isInteger(hops) && hops >= 1 && hops <= 5 ? hops : 1;
}

/**
 * The local Functions emulator has no Google front end: nothing in front of it appends the
 * caller's address, so every X-Forwarded-For entry was written by the client and a single
 * forged entry would choose its own bucket. Under the emulator the header is ignored and the
 * TCP peer is used (every local call shares one bucket).
 * Local probe scripts that need one bucket per simulated visitor can set
 * VISITOR_IP_EMULATOR_TRUST_XFF=true; it is read only under the emulator, so a deployed
 * function always applies the trusted-hop rule above.
 */
function forwardedForTrusted(env = process.env) {
  if (env.FUNCTIONS_EMULATOR !== "true") return true;
  return env.VISITOR_IP_EMULATOR_TRUST_XFF === "true";
}

function normalizeIp(value) {
  if (typeof value !== "string") return null;
  let ip = value.trim();
  const bracketed = ip.match(/^\[([^\]]+)\](?::\d+)?$/);
  if (bracketed) ip = bracketed[1];
  else if (/^\d{1,3}(?:\.\d{1,3}){3}:\d+$/.test(ip)) ip = ip.replace(/:\d+$/, "");
  if (/^::ffff:/i.test(ip) && net.isIPv4(ip.slice(7))) ip = ip.slice(7);
  return net.isIP(ip) ? ip.toLowerCase() : null;
}

/**
 * The visitor's IP and where it came from. Express's `req.ip` is not used: under
 * `trust proxy` it returns the left-most X-Forwarded-For entry, which the client chose.
 * Without enough trusted entries the TCP peer address is used instead.
 */
function clientAddress(rawRequest, hops = trustedHops(), trustForwarded = forwardedForTrusted()) {
  const headers = (rawRequest && rawRequest.headers) || {};
  const header = headers["x-forwarded-for"];
  const value = Array.isArray(header) ? header.join(",") : header;
  const entries = trustForwarded && typeof value === "string"
    ? value.split(",").map((entry) => entry.trim()).filter(Boolean)
    : [];
  if (entries.length >= hops) {
    const ip = normalizeIp(entries[entries.length - hops]);
    if (ip) return { ip, source: "x-forwarded-for" };
  }
  const socket = rawRequest && (rawRequest.socket || rawRequest.connection);
  const peer = normalizeIp(socket && socket.remoteAddress);
  if (peer) return { ip: peer, source: "socket" };
  return { ip: "unknown", source: "unknown" };
}

function clientIp(rawRequest, hops, trustForwarded) {
  return clientAddress(rawRequest, hops, trustForwarded).ip;
}

// Rate-limit documents never store a raw IP: the id is an HMAC keyed with the server secret.
function visitorBucket(ip, secret) {
  return `ip_${crypto.createHmac("sha256", secret || "tashil").update(ip).digest("hex").slice(0, 40)}`;
}

function windowCount(data, windowField, countField, current) {
  return data && data[windowField] === current ? Number(data[countField] || 0) : 0;
}

function utcDay(now) {
  return new Date(now).toISOString().slice(0, 10);
}

function nextUtcMidnight(now) {
  const date = new Date(now);
  return new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate() + 1)).toISOString();
}

function quotaRef(db, uid, ip, secret) {
  return db.collection(RATE_LIMIT_COLLECTION).doc(uid ? `uid_${uid}` : visitorBucket(ip, secret));
}

function featureLimit(feature, uid) {
  const limits = Object.prototype.hasOwnProperty.call(FEATURE_DAILY_LIMITS, feature) ? FEATURE_DAILY_LIMITS[feature] : null;
  if (!limits) return null;
  return uid ? limits.user : limits.visitor;
}

/** The caller's own allowance for `feature` today, read from their rate-limit document. */
function featureQuota(feature, uid, data, now) {
  const limit = featureLimit(feature, uid);
  const used = Math.min(windowCount(data, `${feature}Day`, `${feature}Count`, utcDay(now)), limit);
  return { feature, limit, used, remaining: limit - used, day: utcDay(now), resetsAt: nextUtcMidnight(now) };
}

// Units held for calls still waiting on Gemini, keyed by a random id, valued by their UTC day.
function openHolds(data, field, day) {
  const holds = data && isPlainObject(data[field]) ? data[field] : {};
  const kept = {};
  for (const [id, holdDay] of Object.entries(holds)) if (holdDay === day) kept[id] = holdDay;
  return kept;
}

/** TAQ-334: the caller-scoped store for a run key; the doc id never holds the raw key. */
function idempotencyRef(db, quotaDocId, feature, requestId) {
  if (!IDEMPOTENT_FEATURES.has(feature) || typeof requestId !== "string" || !REQUEST_ID_PATTERN.test(requestId)) return null;
  const id = crypto.createHash("sha256").update(`${quotaDocId}|${feature}|${requestId}`).digest("hex");
  return db.collection(IDEMPOTENCY_COLLECTION).doc(id);
}

async function consumeQuota({ uid, ip, secret, feature, requestId }) {
  const db = getFirestore();
  const now = deps.now();
  const minute = Math.floor(now / 60000);
  const day = utcDay(now);
  const limits = uid ? LIMITS.user : LIMITS.visitor;
  const ref = quotaRef(db, uid, ip, secret);
  const globalRef = uid ? null : db.collection(RATE_LIMIT_COLLECTION).doc("visitors_global");
  // TAQ-532: signed-in advisor questions also count against one ceiling shared by every user.
  const advisorGlobalRef = uid && ADVISOR_FEATURES.has(feature) ? db.collection(RATE_LIMIT_COLLECTION).doc(ADVISOR_GLOBAL_DOC) : null;
  const advisorGlobalCap = advisorGlobalRef ? advisorGlobalUserCap() : null;
  const expiresAt = Timestamp.fromMillis(now + 2 * 24 * 60 * 60 * 1000);
  const featureMax = featureLimit(feature, uid);
  // TAQ-352: every call gets a hold, so a failed call also gives back its daily (and visitor-wide) unit.
  const holdId = crypto.randomBytes(12).toString("hex");
  const idemRef = idempotencyRef(db, ref.id, feature, requestId);
  let quota = null;
  let replay = null;
  let pending = false;

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const globalSnap = globalRef ? await tx.get(globalRef) : null;
    const advisorGlobalSnap = advisorGlobalRef ? await tx.get(advisorGlobalRef) : null;
    const idemSnap = idemRef ? await tx.get(idemRef) : null;
    replay = null;
    pending = false;
    // TAQ-334: the same key again within 10 minutes: hand back the stored answer, count nothing.
    if (idemSnap && idemSnap.exists) {
      const stored = idemSnap.data();
      if (now - Number(stored.createdAtMs || 0) < IDEMPOTENCY_TTL_MS) {
        if (stored.state === "done" && typeof stored.responseJson === "string") replay = JSON.parse(stored.responseJson);
        else pending = true;
        return;
      }
    }
    const data = snap.exists ? snap.data() : null;
    const minuteCount = windowCount(data, "minute", "minuteCount", minute);
    const dayCount = windowCount(data, "day", "dayCount", day);
    if (minuteCount >= limits.perMinute) {
      throw new HttpsError("resource-exhausted", "Too many AI requests. Try again in a minute.", { retry: "minute" });
    }
    if (dayCount >= limits.perDay) {
      throw new HttpsError("resource-exhausted", "The daily AI limit has been reached.", { retry: "day" });
    }
    let featureFields = {};
    quota = null;
    let advisorGlobalCount = null;
    if (advisorGlobalRef) {
      advisorGlobalCount = windowCount(advisorGlobalSnap.exists ? advisorGlobalSnap.data() : null, "day", "dayCount", day);
      if (advisorGlobalCount >= advisorGlobalCap) {
        throw new HttpsError("resource-exhausted", "The AI advisor is busy today. Try again tomorrow.", { retry: "day", scope: "global" });
      }
    }
    if (featureMax !== null) {
      const used = windowCount(data, `${feature}Day`, `${feature}Count`, day);
      if (used >= featureMax) {
        throw new HttpsError("resource-exhausted", "Today's AI allowance for this feature is used up.", {
          retry: "day",
          quota: feature,
          limit: featureMax,
          remaining: 0,
          resetsAt: nextUtcMidnight(now),
        });
      }
      featureFields = {
        [`${feature}Day`]: day,
        [`${feature}Count`]: used + 1,
        [`${feature}Holds`]: { ...openHolds(data, `${feature}Holds`, day), [holdId]: day },
      };
      quota = { feature, limit: featureMax, used: used + 1, remaining: featureMax - used - 1, day, resetsAt: nextUtcMidnight(now) };
    }
    if (globalRef) {
      const globalCount = windowCount(globalSnap.exists ? globalSnap.data() : null, "day", "dayCount", day);
      if (globalCount >= LIMITS.visitorsPerDay) {
        throw new HttpsError("resource-exhausted", "AI is busy today. Sign in to keep using it.", { retry: "day" });
      }
      tx.set(globalRef, { day, dayCount: globalCount + 1, updatedAt: FieldValue.serverTimestamp(), expiresAt });
    }
    if (advisorGlobalRef) {
      tx.set(advisorGlobalRef, { day, dayCount: advisorGlobalCount + 1, updatedAt: FieldValue.serverTimestamp(), expiresAt });
    }
    tx.set(ref, {
      ...(data || {}),
      kind: uid ? "user" : "visitor",
      minute,
      minuteCount: minuteCount + 1,
      day,
      dayCount: dayCount + 1,
      dayHolds: { ...openHolds(data, "dayHolds", day), [holdId]: day },
      ...featureFields,
      updatedAt: FieldValue.serverTimestamp(),
      expiresAt,
    });
    if (idemRef) {
      tx.set(idemRef, { state: "pending", feature, createdAtMs: now, expiresAt: Timestamp.fromMillis(now + IDEMPOTENCY_TTL_MS) });
    }
  });
  if (replay || pending) return { ref, globalRef, advisorGlobalRef, feature, holdId: null, quota: null, idemRef, replay, pending };
  return { ref, globalRef, advisorGlobalRef, feature, holdId, quota, idemRef, replay: null, pending: false };
}

/** TAQ-334: a repeated key while the first call is still running waits for its stored answer. */
async function waitForStored(idemRef) {
  for (let i = 0; i < deps.pollTries; i += 1) {
    await new Promise((resolve) => setTimeout(resolve, deps.pollMs));
    const snap = await idemRef.get();
    if (!snap.exists) return null;
    const stored = snap.data();
    if (stored.state === "done" && typeof stored.responseJson === "string") return JSON.parse(stored.responseJson);
  }
  return null;
}

async function storeAnswer(hold, response) {
  if (!hold || !hold.idemRef) return;
  try {
    await hold.idemRef.update({ state: "done", responseJson: JSON.stringify(response) });
  } catch (error) {
    logger.warn("geminiGenerate answer store failed", { feature: hold.feature });
  }
}

async function forgetKey(hold) {
  if (!hold || !hold.idemRef) return;
  try {
    await hold.idemRef.delete();
  } catch (error) {
    logger.warn("geminiGenerate key cleanup failed", { feature: hold.feature });
  }
}

/**
 * TAQ-322: Gemini did not answer 200, so the held unit goes back. Runs only here on the server
 * and is idempotent: the hold id is removed in the same transaction, so a retry or a second
 * call changes nothing. A hold from an earlier UTC day is dropped without touching today's count.
 */
async function releaseHold(hold) {
  if (!hold || (!hold.holdId && !hold.idemRef)) return false;
  const field = `${hold.feature}Holds`;
  try {
    return await getFirestore().runTransaction(async (tx) => {
      const snap = await tx.get(hold.ref);
      const data = snap.exists ? snap.data() : null;
      const globalSnap = hold.globalRef && hold.holdId ? await tx.get(hold.globalRef) : null;
      const advisorGlobalSnap = hold.advisorGlobalRef && hold.holdId ? await tx.get(hold.advisorGlobalRef) : null;
      // TAQ-334: a call without a 200 leaves no stored key, so the same key can run again.
      if (hold.idemRef) tx.delete(hold.idemRef);
      if (!hold.holdId || !data) return false;
      const update = {};
      // TAQ-352: the caller's daily unit, and for a visitor the shared visitor unit, go back too.
      // The minute count stays: it guards against bursts, failed or not.
      const dayHolds = isPlainObject(data.dayHolds) ? data.dayHolds : {};
      const dayHoldDay = dayHolds[hold.holdId];
      if (dayHoldDay) {
        update[`dayHolds.${hold.holdId}`] = FieldValue.delete();
        if (data.day === dayHoldDay) update.dayCount = Math.max(Number(data.dayCount || 0) - 1, 0);
        const globalData = globalSnap && globalSnap.exists ? globalSnap.data() : null;
        if (globalData && globalData.day === dayHoldDay) {
          tx.update(hold.globalRef, { dayCount: Math.max(Number(globalData.dayCount || 0) - 1, 0) });
        }
      }
      const holds = isPlainObject(data[field]) ? data[field] : {};
      const holdDay = holds[hold.holdId];
      if (holdDay) {
        update[`${field}.${hold.holdId}`] = FieldValue.delete();
        const countField = `${hold.feature}Count`;
        if (data[`${hold.feature}Day`] === holdDay) update[countField] = Math.max(Number(data[countField] || 0) - 1, 0);
      }
      // TAQ-532: the shared advisor ceiling gets its unit back with the caller's.
      const advisorGlobalData = advisorGlobalSnap && advisorGlobalSnap.exists ? advisorGlobalSnap.data() : null;
      if (holdDay && advisorGlobalData && advisorGlobalData.day === holdDay) {
        tx.update(hold.advisorGlobalRef, { dayCount: Math.max(Number(advisorGlobalData.dayCount || 0) - 1, 0) });
      }
      if (Object.keys(update).length === 0) return false;
      tx.update(hold.ref, update);
      return true;
    });
  } catch (error) {
    logger.warn("geminiGenerate quota release failed", { feature: hold.feature });
    return false;
  }
}

/** Gemini answered 200: the unit stays used; only the hold marker is cleared. */
async function settleHold(hold) {
  if (!hold || !hold.holdId) return;
  try {
    await hold.ref.update({
      [`${hold.feature}Holds.${hold.holdId}`]: FieldValue.delete(),
      [`dayHolds.${hold.holdId}`]: FieldValue.delete(),
    });
  } catch (error) {
    logger.warn("geminiGenerate quota settle failed", { feature: hold.feature });
  }
}

function upstreamError(status) {
  if (status === 429) return new HttpsError("resource-exhausted", "The AI service is busy. Try again shortly.");
  if (status === 400) return new HttpsError("invalid-argument", "The AI service rejected this request.");
  if (status === 401 || status === 403) return new HttpsError("failed-precondition", "AI is not configured.");
  return new HttpsError("unavailable", "The AI service is unavailable.");
}

async function callGemini({ model, body, key, timeoutMs = UPSTREAM_TIMEOUT_MS }) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await deps.fetch(`${GEMINI_ENDPOINT}/${encodeURIComponent(model)}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": key },
      body: JSON.stringify(body),
      signal: controller.signal,
    });
    const payload = await response.json().catch(() => null);
    return { status: response.status, ok: response.ok, payload };
  } catch (error) {
    if (error && error.name === "AbortError") {
      throw new HttpsError("deadline-exceeded", "The AI service took too long to answer.");
    }
    throw new HttpsError("unavailable", "The AI service is unavailable.");
  } finally {
    clearTimeout(timer);
  }
}

async function handleGeminiGenerate(request) {
  const data = isPlainObject(request.data) ? request.data : {};
  const feature = typeof data.feature === "string" ? data.feature : "";
  if (!Object.prototype.hasOwnProperty.call(FEATURES, feature)) throw invalid("Unknown AI feature.");

  const uid = request.auth && request.auth.uid ? request.auth.uid : null;
  if (!uid && !FEATURES[feature].visitor) {
    throw new HttpsError("unauthenticated", "Sign in to use this feature.");
  }
  if (FEATURES[feature].roles) await requireRole(request.auth, FEATURES[feature].roles);

  noteClientModel(data.model, feature);
  const model = modelForFeature(feature);
  const sanitized = sanitizeRequest(feature, data.request, advisorContext(data));
  const { totals } = sanitized;
  const body = applyThinkingBudget(sanitized.body, feature, model);

  const key = GEMINI_API_KEY.value();
  if (!key) throw new HttpsError("failed-precondition", "AI is not configured.");

  const address = uid ? null : clientAddress(request.rawRequest);
  const hold = await consumeQuota({ uid, ip: address ? address.ip : null, secret: key, feature, requestId: data.requestId });
  if (hold.replay) {
    logger.info("geminiGenerate returned a stored answer for a repeated key", { feature });
    return hold.replay;
  }
  if (hold.pending) {
    const stored = await waitForStored(hold.idemRef);
    if (stored) {
      logger.info("geminiGenerate returned a stored answer for a repeated key", { feature });
      return stored;
    }
    throw new HttpsError("unavailable", "The AI service is still answering this request. Try again shortly.", { retry: "pending" });
  }
  const country = feature === "valuation" ? valuationCountry(data) : null;

  const started = deps.now();
  // TAQ-532: the advisor and valuation run on the server's own deadline; the client's deadlineMs is ignored.
  const fixedDeadline = serverDeadlineFor(feature);
  let result;
  try {
    const timeoutMs = fixedDeadline !== null ? fixedDeadline : upstreamTimeoutFor(data.deadlineMs);
    result = await callGemini({ model, body, key, timeoutMs });
  } catch (error) {
    // TAQ-532: an advisor or valuation call that hit the deadline or lost the connection may still be
    // billed by Gemini, so it keeps its unit (only a real upstream error answer is handed back, below).
    // Its run key is dropped so the same key can run again (as a new, counted call).
    if (fixedDeadline !== null) {
      await settleHold(hold);
      await forgetKey(hold);
      logger.warn("geminiGenerate call ended without an answer; the unit is kept", { feature, code: error && error.code });
    } else {
      await releaseHold(hold);
    }
    throw error;
  }
  // TAQ-322: a 200 from Gemini is a used unit. TAQ-409: the app's own deadline is passed on, so a call
  // it gives up on never reaches this point as a 200 (it ends above as a refunded error).
  // TAQ-342: for a valuation only a usable 200 is: anything else is refunded here, once.
  const check = result.status === 200 && country ? checkValuationAnswer(result.payload, country) : null;
  if (result.status === 200 && (!check || check.usable)) await settleHold(hold);
  else await releaseHold(hold);
  // Sizes and outcome only. Prompts, files and answers can hold personal data and are never logged.
  const logEntry = {
    feature,
    model,
    caller: uid ? "user" : "visitor",
    ipSource: address ? address.source : undefined,
    appCheck: Boolean(request.app),
    textChars: totals.textChars,
    inlineChars: totals.inlineChars,
    status: result.status,
    ms: deps.now() - started,
  };
  if (!result.ok || !isPlainObject(result.payload)) {
    if (!result.ok && isModelNotFound(result)) {
      logger.error("geminiGenerate model not found or retired; set GEMINI_MODEL to an available model", logEntry);
      throw new HttpsError("unavailable", "The AI service is unavailable.");
    }
    logger.warn("geminiGenerate upstream error", logEntry);
    if (result.ok) await forgetKey(hold);
    throw upstreamError(result.ok ? 502 : result.status);
  }
  logger.info("geminiGenerate", logEntry);
  if (check) {
    // TAQ-342: sizes and enums only (no prompt, answer, address, uid or IP).
    logger.info("geminiGenerate valuation answer", {
      feature,
      status: result.status,
      ms: logEntry.ms,
      usable: check.usable,
      reason: check.reason,
      refunded: !check.usable,
      ...check.info,
    });
    if (!check.usable) {
      throw new HttpsError("unavailable", "The AI answer could not be used. You were not charged.", { reason: "invalid_output" });
    }
  }

  const { candidates, promptFeedback, usageMetadata, modelVersion } = result.payload;
  const response = { candidates: candidates || [], promptFeedback, usageMetadata, modelVersion };
  if (hold.quota) response.quota = hold.quota;
  const plain = JSON.parse(JSON.stringify(response));
  await storeAnswer(hold, plain);
  return plain;
}

/**
 * TAQ-322: the caller's own remaining allowance (signed in: their uid; signed out: their IP
 * bucket, from the same trusted X-Forwarded-For hop as the gateway). It takes no uid or bucket
 * from the request, writes nothing and never logs the address.
 */
async function handleAiQuotaStatus(request) {
  const data = isPlainObject(request.data) ? request.data : {};
  const feature = data.feature === undefined ? "valuation" : data.feature;
  if (typeof feature !== "string" || featureLimit(feature, null) === null) throw invalid("Unknown AI quota.");
  const uid = request.auth && request.auth.uid ? request.auth.uid : null;
  const key = GEMINI_API_KEY.value();
  if (!key) throw new HttpsError("failed-precondition", "AI is not configured.");
  const address = uid ? null : clientAddress(request.rawRequest);
  const snap = await quotaRef(getFirestore(), uid, address ? address.ip : null, key).get();
  return featureQuota(feature, uid, snap.exists ? snap.data() : null, deps.now());
}

const geminiGenerate = onCall(
  {
    secrets: [GEMINI_API_KEY],
    enforceAppCheck: appCheckEnforced(),
    maxInstances: 5,
    timeoutSeconds: 60,
    memory: "512MiB",
  },
  handleGeminiGenerate,
);

const aiQuotaStatus = onCall(
  {
    secrets: [GEMINI_API_KEY],
    enforceAppCheck: appCheckEnforced(),
    maxInstances: 5,
    timeoutSeconds: 10,
    memory: "256MiB",
  },
  handleAiQuotaStatus,
);

module.exports = {
  geminiGenerate,
  aiQuotaStatus,
  _internal: {
    deps,
    FEATURES,
    LIMITS,
    FEATURE_DAILY_LIMITS,
    releaseHold,
    IDEMPOTENCY_COLLECTION,
    IDEMPOTENCY_TTL_MS,
    VALUATION_MARKETS,
    checkValuationAnswer,
    utcDay,
    nextUtcMidnight,
    CAPS,
    ALLOWED_MODELS,
    DEFAULT_ADVISOR_MODEL,
    modelForFeature,
    advisorThinkingLevel,
    advisorGlobalUserCap,
    ADVISOR_GLOBAL_DOC,
    ADVISOR_UPSTREAM_TIMEOUT_MS,
    VALUATION_UPSTREAM_TIMEOUT_MS,
    FEATURE_UPSTREAM_TIMEOUTS_MS,
    serverDeadlineFor,
    advisorContext,
    ADVISOR_DAILY_LIMITS,
    ADVISOR_MAX_CONTENTS,
    ADVISOR_MAX_TURN_CHARS,
    MODEL_ALIASES,
    DEFAULT_MODEL,
    configuredModel,
    configuredThinkingBudget,
    applyThinkingBudget,
    RATE_LIMIT_COLLECTION,
    clientModelBucket,
    resetClientModelLogForTesting: () => clientModelLogged.clear(),
    sanitizeRequest,
    upstreamTimeoutFor,
    UPSTREAM_TIMEOUT_MS,
    clientIp,
    clientAddress,
    normalizeIp,
    trustedHops,
    forwardedForTrusted,
    visitorBucket,
  },
};

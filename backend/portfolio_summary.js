/**
 * Owner portfolio summary (TAQ-450, TAQ-452; TAQ-192 option B): the portfolio dashboard in the Owner
 * portal shows the owner's OWN listings with real figures. No linking: an investor uses an Owner account.
 *
 * The server writes `Users/{uid}/portfolio_summary/{propertyId}` for each of the owner's listings and
 * `Users/{uid}/portfolio_summary/_total`. No client writes them (firestore.rules), a SuperAdmin included,
 * and they hold no tenant field: only totals, counts and the owner's own listing fields.
 *
 * - Rent: `paid` Transactions only; refunded / reversed / voided rows count 0 and `refundedAmount`
 *   reduces its row. Only the rent (`rentAmount`) counts, not late fees.
 * - Window: from 00:00 Africa/Cairo on the same calendar day one year ago to now, both inclusive.
 * - Currencies are never summed together: totals are per currency; the yield uses the rows in the
 *   listing's own currency over the purchase price the owner entered (`purchasePrice`). A missing,
 *   0, negative or absurd price gives no yield (null, shown as "—").
 * - Occupancy: days covered by a counted lease (status and dates), never rent.
 * - Leases: only `owner_id == uid` AND a property of this owner; an agency-managed lease is the same
 *   doc, so it counts once.
 * - Orphans: a deleted listing loses its summary; a hidden one is marked; `_total` follows.
 * - A failed recompute keeps the last values and marks the card `stale`; no summary yet = pending.
 * - A summary is written only when its content changed, so the sync's own write-backs cause no write
 *   and no loop. One Transaction change writes its property's summary and `_total`, nothing else.
 * - Self-heal (TAQ-460, Retest 23 O1): when a trigger finds the owner's summaries out of step with the
 *   owner's listings (a listing with no summary, or a summary with no listing), it recomputes that one
 *   owner, at most once per HEAL_WINDOW_MS (claimed in `_heal`), and writes only portfolio_summary.
 *   Docs whose id starts with "_" (`_total`, `_heal`) are bookkeeping, never a listing.
 * - Currency is the listing country's (EG -> EGP, AE -> AED), never a client field.
 */
const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const logger = require("firebase-functions/logger");
const { initializeApp, getApps } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");

if (!getApps().length) initializeApp();

const { leaseDate, leaseLiveState, START_KEYS, END_KEYS } = require("./lease_state");

const TZ = "Africa/Cairo";
const DAY_MS = 24 * 60 * 60 * 1000;
const SUMMARY = "portfolio_summary";
const TOTAL_ID = "_total";
const HEAL_ID = "_heal";
/** At most one self-heal per owner in this window (TAQ-460). */
const HEAL_WINDOW_MS = 15 * 60 * 1000;
const isBookkeeping = (id) => String(id || "").startsWith("_");
const MAX_PURCHASE_PRICE = 1e11;
/** A gross yield above this is a typo in the price (e.g. 1 EGP), not a figure: no yield. */
const MAX_YIELD_PCT = 1000;
const PAID_STATUSES = ["paid"];
const REVERSED_STATUSES = ["refunded", "reversed", "voided"];
const ENDED_LEASE_STATUSES = ["expired", "terminated", "ended", "completed"];
const MOCK_PROPERTY_ID = /^prop-(eg|ae)-10\d$/;

/** Every field a summary may hold; a test checks the writer against these lists. */
const SUMMARY_FIELDS = [
  "property_id", "titles", "cityCode", "image", "currency", "listing_status", "state", "rent_paid_12m",
  "months_paid_12m", "by_currency", "other_currencies", "occupancy_pct", "lease_count", "has_live_lease",
  "purchase_price_set", "gross_yield_pct", "unplaced_rows", "window_start_date", "window_end_date",
  "computed_at", "stale_since",
];
const TOTAL_FIELDS = ["state", "properties_count", "by_currency", "occupancy_pct", "computed_at", "stale_since"];

const pad = (n) => String(n).padStart(2, "0");
const round2 = (n) => Math.round((n + Number.EPSILON) * 100) / 100;
const num = (v) => (typeof v === "number" && Number.isFinite(v) ? v : null);

// ---- Cairo time ---------------------------------------------------------------------------
const cairoFormat = new Intl.DateTimeFormat("en-CA", {
  timeZone: TZ, hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit",
});
function cairoParts(ms) {
  const p = {};
  for (const { type, value } of cairoFormat.formatToParts(new Date(ms))) p[type] = value;
  return { y: +p.year, m: +p.month, d: +p.day, h: +p.hour, mi: +p.minute, s: +p.second };
}
function cairoDateString(ms) {
  const p = cairoParts(ms);
  return `${p.y}-${pad(p.m)}-${pad(p.d)}`;
}
/** 00:00 Cairo time on a calendar day (Egypt's daylight saving included). */
function cairoMidnightMs(y, m, d) {
  const target = Date.UTC(y, m - 1, d);
  let guess = target;
  for (let i = 0; i < 3; i += 1) {
    const p = cairoParts(guess);
    const diff = Date.UTC(p.y, p.m - 1, p.d, p.h, p.mi, p.s) - target;
    if (diff === 0) return guess;
    guess -= diff;
  }
  return guess;
}
/** [start, end] of the 12-month window ending at [asOfMs]; both ends inclusive. */
function valuationWindow(asOfMs) {
  const p = cairoParts(asOfMs);
  const y = p.y - 1;
  const d = Math.min(p.d, new Date(Date.UTC(y, p.m, 0)).getUTCDate());
  return { startMs: cairoMidnightMs(y, p.m, d), endMs: asOfMs, startDate: `${y}-${pad(p.m)}-${pad(d)}`, endDate: cairoDateString(asOfMs) };
}
const addDays = (day, n) => new Date(Date.parse(`${day}T00:00:00Z`) + n * DAY_MS).toISOString().slice(0, 10);

// ---- Rent rows ----------------------------------------------------------------------------
function toMs(v) {
  if (v && typeof v.toMillis === "function") return v.toMillis();
  if (v instanceof Date) return v.getTime();
  if (typeof v === "number") return v;
  if (typeof v === "string") return Date.parse(v);
  return NaN;
}
function paidAtMs(tx) {
  for (const key of ["paidAt", "paidOn"]) {
    const ms = toMs(tx[key]);
    if (Number.isFinite(ms)) return ms;
  }
  return NaN;
}
/** `{ currency, amount, ms, period }`, `{ unplaced: true }`, or null when the row does not count. */
function netRent(tx) {
  const status = String((tx && tx.status) || "").toLowerCase();
  const paid = PAID_STATUSES.includes(status);
  const reversed = REVERSED_STATUSES.includes(status);
  if (!paid && !reversed) return null;
  const gross = num(tx.rentAmount) ?? num(tx.amount);
  if (gross === null || gross <= 0) return null;
  const currency = String(tx.currencyCode || tx.currency || "").toUpperCase();
  const ms = paidAtMs(tx);
  if (!/^[A-Z]{3}$/.test(currency) || !Number.isFinite(ms)) return { unplaced: true };
  const refunded = reversed ? gross : Math.min(gross, Math.max(0, num(tx.refundedAmount) ?? 0));
  return { currency, amount: round2(gross - refunded), ms, period: typeof tx.period === "string" ? tx.period : "" };
}

// ---- Occupancy ----------------------------------------------------------------------------
function dayOf(raw) {
  if (typeof raw === "string" && /^\d{4}-\d{2}-\d{2}$/.test(raw)) return raw;
  const date = raw && typeof raw.toDate === "function" ? raw.toDate() : typeof raw === "string" ? new Date(raw) : raw;
  return date instanceof Date && !Number.isNaN(date.getTime()) ? cairoDateString(date.getTime()) : null;
}
function firstDay(lease, keys) {
  for (const key of keys) {
    const raw = lease[key];
    if (raw === undefined || raw === null || raw === "") continue;
    return dayOf(raw);
  }
  return null;
}
/** The Cairo days [start, end] a lease covers, or null when it does not count. */
function leaseInterval(lease) {
  const status = String((lease && lease.status) || "").toLowerCase();
  if (!(status === "active" || (ENDED_LEASE_STATUSES.includes(status) && lease.activated_at))) return null;
  const start = firstDay(lease, START_KEYS);
  if (!start) return null;
  let end = firstDay(lease, END_KEYS);
  const stopped = status === "active" ? null : firstDay(lease, ["terminated_at", "ended_at"]);
  if (stopped && (!end || stopped < end)) end = stopped;
  return { start, end };
}
function occupancyPct(leases, win) {
  const intervals = leases.map(leaseInterval).filter(Boolean);
  let total = 0;
  let occupied = 0;
  for (let day = win.startDate; day <= win.endDate; day = addDays(day, 1)) {
    total += 1;
    if (intervals.some((i) => i.start <= day && (!i.end || day <= i.end))) occupied += 1;
  }
  return { pct: total ? round2((occupied / total) * 100) : 0, leaseCount: intervals.length };
}

// ---- One listing ----------------------------------------------------------------------------
/** The purchase price when it is usable for a yield, else null (missing, 0, negative, absurd). */
function validPurchasePrice(v) {
  const n = num(v);
  return n !== null && n > 0 && n <= MAX_PURCHASE_PRICE ? n : null;
}
/** The listing country's currency; a client-set currency field is ignored (TAQ-460). */
function listingCurrency(property) {
  return String((property && property.countryCode) || "").toUpperCase() === "AE" ? "AED" : "EGP";
}
function listingStatus(publicDoc) {
  if (publicDoc && publicDoc.moderation_hidden === true) return "hidden";
  if (publicDoc && publicDoc.is_published !== false) return "published";
  return "unpublished";
}
function isMockProperty(id) {
  return MOCK_PROPERTY_ID.test(String(id || ""));
}

/** The summary of one of the owner's listings (no server timestamps; the writer adds computed_at). */
function computePropertySummary({ propertyId, property, publicDoc, leases, transactions, asOfMs }) {
  const win = valuationWindow(asOfMs);
  const byCurrency = {};
  const seen = {};
  let unplaced = 0;
  for (const tx of transactions) {
    const row = netRent(tx);
    if (!row) continue;
    if (row.unplaced) {
      unplaced += 1;
      continue;
    }
    if (row.ms < win.startMs || row.ms > win.endMs) continue;
    const total = byCurrency[row.currency] || (byCurrency[row.currency] = { rent_paid_12m: 0, months_paid_12m: 0 });
    total.rent_paid_12m = round2(total.rent_paid_12m + row.amount);
    const key = `${row.currency}:${row.period || tx.transactionId || row.ms}`;
    if (row.amount > 0 && !seen[key]) {
      seen[key] = true;
      total.months_paid_12m += 1;
    }
  }
  const currency = listingCurrency(property);
  const own = byCurrency[currency] || { rent_paid_12m: 0, months_paid_12m: 0 };
  const price = validPurchasePrice(property && property.purchasePrice);
  const yieldPct = price === null ? null : round2((own.rent_paid_12m / price) * 100);
  const occupancy = occupancyPct(leases, win);
  const titles = {};
  if (property && property.titles && typeof property.titles === "object") {
    for (const l of ["ar", "en", "hi"]) if (typeof property.titles[l] === "string") titles[l] = property.titles[l];
  }
  return {
    property_id: propertyId,
    titles,
    cityCode: typeof (property || {}).cityCode === "string" ? property.cityCode : "",
    image: typeof (property || {}).image === "string" ? property.image : "",
    currency,
    listing_status: listingStatus(publicDoc),
    state: "ready",
    rent_paid_12m: own.rent_paid_12m,
    months_paid_12m: own.months_paid_12m,
    by_currency: byCurrency,
    other_currencies: Object.keys(byCurrency).filter((c) => c !== currency).sort(),
    occupancy_pct: occupancy.pct,
    lease_count: occupancy.leaseCount,
    has_live_lease: leases.some((l) => leaseLiveState(l, asOfMs).live),
    purchase_price_set: price !== null,
    gross_yield_pct: yieldPct !== null && Number.isFinite(yieldPct) && yieldPct >= 0 && yieldPct <= MAX_YIELD_PCT ? yieldPct : null,
    unplaced_rows: unplaced,
    window_start_date: win.startDate,
    window_end_date: win.endDate,
  };
}

/** The portfolio total from the per-listing summaries: per currency, never mixed. */
function computeTotal(summaries) {
  const byCurrency = {};
  let occupancySum = 0;
  for (const s of summaries) {
    occupancySum += num(s.occupancy_pct) ?? 0;
    for (const [code, t] of Object.entries(s.by_currency || {})) {
      const c = byCurrency[code] || (byCurrency[code] = { rent_paid_12m: 0, months_paid_12m: 0, properties: 0 });
      c.rent_paid_12m = round2(c.rent_paid_12m + (num(t.rent_paid_12m) ?? 0));
      c.months_paid_12m += num(t.months_paid_12m) ?? 0;
    }
    const own = byCurrency[s.currency] || (byCurrency[s.currency] = { rent_paid_12m: 0, months_paid_12m: 0, properties: 0 });
    own.properties += 1;
  }
  return {
    state: "ready",
    properties_count: summaries.length,
    by_currency: byCurrency,
    occupancy_pct: summaries.length ? round2(occupancySum / summaries.length) : 0,
  };
}

// ---- Reading and writing ------------------------------------------------------------------
const defaultDeps = {
  write: (ref, data) => ref.set(data),
  remove: (ref) => ref.delete(),
};

function stable(value) {
  if (Array.isArray(value)) return `[${value.map(stable).join(",")}]`;
  if (value && typeof value === "object" && typeof value.toMillis !== "function") {
    return `{${Object.keys(value).sort().map((k) => `${JSON.stringify(k)}:${stable(value[k])}`).join(",")}}`;
  }
  return JSON.stringify(value);
}
function sameContent(existing, next) {
  if (!existing) return false;
  const strip = (d) => {
    const { computed_at, stale_since, ...rest } = d;
    return rest;
  };
  return stable(strip(existing)) === stable(strip(next));
}

const summaryRef = (db, uid, id) => db.collection("Users").doc(uid).collection(SUMMARY).doc(id);

/** The owner's leases of [propertyId] (owner_id == uid AND property_id == propertyId), each once. */
async function ownerLeases(db, uid, propertyId) {
  const snap = await db.collection("Leases").where("owner_id", "==", uid).where("property_id", "==", propertyId).get();
  return snap.docs.map((d) => ({ id: d.id, ...d.data() }));
}
async function leaseTransactions(db, uid, leases) {
  const out = [];
  for (const lease of leases.slice(0, 50)) {
    const snap = await db.collection("Transactions").where("leaseId", "==", lease.id).get();
    for (const d of snap.docs) {
      const tx = d.data();
      if (tx.owner_id && tx.owner_id !== uid) continue;
      out.push({ transactionId: d.id, ...tx });
    }
  }
  return out;
}

/**
 * Recomputes one listing's summary. Returns "written", "unchanged", "removed" (the listing is gone or
 * demo), "none" (nothing to remove) or "stale" (the recompute failed; the last values are kept).
 */
async function recomputeProperty(uid, propertyId, { db = getFirestore(), nowMs = Date.now(), deps = defaultDeps, load } = {}) {
  const ref = summaryRef(db, uid, propertyId);
  try {
    const propSnap = await db.collection("Users").doc(uid).collection("properties").doc(propertyId).get();
    if (!propSnap.exists || isMockProperty(propertyId) || propSnap.get("isDeleted") === true || propSnap.get("is_deleted") === true) {
      const existing = await ref.get();
      if (!existing.exists) return "none";
      await deps.remove(ref);
      return "removed";
    }
    const loaded = load ? await load(uid, propertyId) : null;
    const publicSnap = await db.collection("Properties").doc(propertyId).get();
    const leases = loaded ? loaded.leases : await ownerLeases(db, uid, propertyId);
    const transactions = loaded ? loaded.transactions : await leaseTransactions(db, uid, leases);
    const next = computePropertySummary({
      propertyId, property: propSnap.data(), publicDoc: publicSnap.exists ? publicSnap.data() : null, leases, transactions, asOfMs: nowMs,
    });
    const existing = await ref.get();
    if (existing.exists && sameContent(existing.data(), next)) return "unchanged";
    await deps.write(ref, { ...next, computed_at: FieldValue.serverTimestamp() });
    return "written";
  } catch (err) {
    logger.error("Portfolio summary recompute failed", { uid, propertyId, message: err && err.message });
    try {
      const existing = await ref.get();
      if (existing.exists && existing.get("state") !== "stale") {
        await deps.write(ref, { ...existing.data(), state: "stale", stale_since: FieldValue.serverTimestamp() });
      }
    } catch (_) { /* keep the last values */ }
    return "stale";
  }
}

async function recomputeTotal(uid, { db = getFirestore(), deps = defaultDeps } = {}) {
  const snap = await db.collection("Users").doc(uid).collection(SUMMARY).get();
  const summaries = snap.docs.filter((d) => !isBookkeeping(d.id)).map((d) => d.data());
  const ref = summaryRef(db, uid, TOTAL_ID);
  const existing = snap.docs.find((d) => d.id === TOTAL_ID);
  if (!summaries.length) {
    if (!existing) return "none";
    await deps.remove(ref);
    return "removed";
  }
  const next = computeTotal(summaries);
  if (existing && sameContent(existing.data(), next)) return "unchanged";
  await deps.write(ref, { ...next, computed_at: FieldValue.serverTimestamp() });
  return "written";
}

/** The owner's real listing ids (not deleted, not demo). */
async function liveListingIds(db, uid) {
  const props = await db.collection("Users").doc(uid).collection("properties").select("isDeleted", "is_deleted").get();
  return new Set(props.docs.filter((d) => d.get("isDeleted") !== true && d.get("is_deleted") !== true).map((d) => d.id).filter((id) => !isMockProperty(id)));
}

/** True when the summaries do not match the listings one to one (missing or orphan summaries). */
async function summariesOutOfStep(db, uid) {
  const [ids, summaries] = await Promise.all([liveListingIds(db, uid), db.collection("Users").doc(uid).collection(SUMMARY).select().get()]);
  const have = new Set(summaries.docs.map((d) => d.id).filter((id) => !isBookkeeping(id)));
  if (have.size !== ids.size) return true;
  for (const id of ids) if (!have.has(id)) return true;
  return false;
}

/**
 * Claims this owner's self-heal slot: true at most once per HEAL_WINDOW_MS (a transaction, so two
 * triggers at once heal once). The claim doc holds only a time.
 */
async function claimHeal(db, uid, nowMs) {
  const ref = summaryRef(db, uid, HEAL_ID);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const last = snap.exists ? toMs(snap.get("at")) : NaN;
    if (Number.isFinite(last) && nowMs - last < HEAL_WINDOW_MS) return false;
    tx.set(ref, { at: new Date(nowMs) });
    return true;
  });
}

/**
 * Recompute one listing, then the total only if the listing's summary changed. If the owner's
 * summaries are out of step with the listings, heal the whole owner once (rate limited, TAQ-460).
 */
async function recomputePropertyAndTotal(uid, propertyId, options = {}) {
  if (!uid || !propertyId) return { property: "skipped", total: "skipped" };
  const db = options.db || getFirestore();
  const deps = options.deps || defaultDeps;
  const nowMs = options.nowMs || Date.now();
  const property = await recomputeProperty(uid, propertyId, { ...options, db, deps });
  let healed = false;
  try {
    if (await summariesOutOfStep(db, uid) && await claimHeal(db, uid, nowMs)) {
      healed = true;
      logger.info("Portfolio self-heal", { uid });
      const total = await recomputeOwner(uid, { ...options, db, deps });
      return { property, total, healed };
    }
  } catch (err) {
    logger.error("Portfolio self-heal check failed", { uid, message: err && err.message });
  }
  const total = ["written", "removed"].includes(property) ? await recomputeTotal(uid, { db, deps }) : "unchanged";
  return { property, total, healed };
}

/** Every listing of one owner, orphan summaries removed, then the total. */
async function recomputeOwner(uid, options = {}) {
  const db = options.db || getFirestore();
  const deps = options.deps || defaultDeps;
  const ids = await liveListingIds(db, uid);
  for (const id of ids) await recomputeProperty(uid, id, { ...options, db, deps });
  const existing = await db.collection("Users").doc(uid).collection(SUMMARY).select().get();
  for (const d of existing.docs) if (!isBookkeeping(d.id) && !ids.has(d.id)) await deps.remove(d.ref);
  return recomputeTotal(uid, { db, deps });
}

// ---- Event handlers (exported for tests) ----------------------------------------------------
const counts = (d) => d && (PAID_STATUSES.includes(String(d.status)) || REVERSED_STATUSES.includes(String(d.status)));

async function onTransactionChange(before, after, options = {}) {
  if (!counts(before) && !counts(after)) return [];
  const leaseId = (after || before).leaseId;
  if (typeof leaseId !== "string" || !leaseId) return [];
  const db = options.db || getFirestore();
  const lease = await db.collection("Leases").doc(leaseId).get();
  if (!lease.exists) return [];
  return [await recomputePropertyAndTotal(lease.get("owner_id"), lease.get("property_id"), { ...options, db })];
}

async function onLeaseChange(before, after, options = {}) {
  const pairs = new Map();
  for (const d of [before, after]) {
    if (d && typeof d.owner_id === "string" && d.owner_id && typeof d.property_id === "string" && d.property_id) pairs.set(`${d.owner_id}/${d.property_id}`, d);
  }
  const results = [];
  for (const d of pairs.values()) results.push(await recomputePropertyAndTotal(d.owner_id, d.property_id, options));
  return results;
}

async function onPublicPropertyChange(propertyId, before, after, options = {}) {
  const owner = (after && after.owner_id) || (before && before.owner_id);
  if (typeof owner !== "string" || !owner) return [];
  return [await recomputePropertyAndTotal(owner, propertyId, options)];
}

/** Daily: only owners who have listings (collection group over Users/{uid}/properties). */
async function ownersWithProperties(db) {
  const owners = new Set();
  let last = null;
  for (;;) {
    let q = db.collectionGroup("properties").select().limit(500);
    if (last) q = q.startAfter(last);
    const snap = await q.get();
    if (snap.empty) break;
    for (const d of snap.docs) {
      const parent = d.ref.parent.parent;
      if (parent && parent.parent.id === "Users") owners.add(parent.id);
    }
    last = snap.docs[snap.docs.length - 1];
    if (snap.size < 500) break;
  }
  return [...owners];
}
async function recomputeAllOwners(options = {}) {
  const db = options.db || getFirestore();
  const owners = await ownersWithProperties(db);
  for (const uid of owners) {
    try {
      await recomputeOwner(uid, { ...options, db });
    } catch (err) {
      logger.error("Portfolio owner recompute failed", { uid, message: err && err.message });
    }
  }
  return owners;
}

// ---- Functions ----------------------------------------------------------------------------
const data = (snap) => (snap && snap.exists ? snap.data() : null);

const portfolioOnTransaction = onDocumentWritten({ document: "Transactions/{transactionId}", maxInstances: 5 }, async (event) => {
  await onTransactionChange(data(event.data && event.data.before), data(event.data && event.data.after));
});
const portfolioOnLease = onDocumentWritten({ document: "Leases/{leaseId}", maxInstances: 5 }, async (event) => {
  await onLeaseChange(data(event.data && event.data.before), data(event.data && event.data.after));
});
const portfolioOnOwnerProperty = onDocumentWritten({ document: "Users/{uid}/properties/{propertyId}", maxInstances: 5 }, async (event) => {
  await recomputePropertyAndTotal(event.params.uid, event.params.propertyId);
});
const portfolioOnPublicProperty = onDocumentWritten({ document: "Properties/{propertyId}", maxInstances: 5 }, async (event) => {
  await onPublicPropertyChange(event.params.propertyId, data(event.data && event.data.before), data(event.data && event.data.after));
});
const portfolioDaily = onSchedule({ schedule: "10 4 * * *", timeZone: TZ, maxInstances: 1, timeoutSeconds: 540 }, async () => {
  logger.info("Portfolio summaries recomputed", { owners: (await recomputeAllOwners()).length });
});

/** The documents the triggers listen to; a summary write matches none of them (no loop). */
const TRIGGER_PATHS = ["Transactions/{transactionId}", "Leases/{leaseId}", "Users/{uid}/properties/{propertyId}", "Properties/{propertyId}"];

module.exports = {
  SUMMARY, TOTAL_ID, HEAL_ID, HEAL_WINDOW_MS, SUMMARY_FIELDS, TOTAL_FIELDS, MAX_PURCHASE_PRICE, TRIGGER_PATHS,
  valuationWindow, cairoDateString, netRent, leaseInterval, occupancyPct, validPurchasePrice,
  computePropertySummary, computeTotal, recomputeProperty, recomputeTotal, recomputePropertyAndTotal,
  recomputeOwner, recomputeAllOwners, liveListingIds, summariesOutOfStep, listingCurrency, ownersWithProperties, onTransactionChange, onLeaseChange, onPublicPropertyChange,
  portfolioOnTransaction, portfolioOnLease, portfolioOnOwnerProperty, portfolioOnPublicProperty, portfolioDaily,
};
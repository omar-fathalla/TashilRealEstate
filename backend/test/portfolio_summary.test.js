// TAQ-450 / TAQ-452: the owner's portfolio summary (Users/{uid}/portfolio_summary). Real figures from
// the owner's own leases and paid rows; orphans, bad purchase prices, agency leases, stale and write counts.
const test = require("node:test");
const assert = require("node:assert/strict");
const { getFirestore } = require("firebase-admin/firestore");

if (!process.env.FIRESTORE_EMULATOR_HOST) throw new Error("Run through `npm test` so the emulators are attached.");

const ps = require("../portfolio_summary");
const db = getFirestore();
const projectId = process.env.GCLOUD_PROJECT || "demo-tashil-test";
const NOW = Date.parse("2026-12-09T12:00:00Z");

function counter() {
  const writes = [];
  return {
    writes,
    deps: {
      write: (ref, data) => { writes.push(ref.path); return ref.set(data); },
      remove: (ref) => { writes.push(`delete:${ref.path}`); return ref.delete(); },
    },
  };
}
const opts = (extra = {}) => ({ db, nowMs: NOW, ...extra });
const summary = async (uid, id) => (await db.doc(`Users/${uid}/portfolio_summary/${id}`).get()).data();

async function seed() {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${projectId}/databases/(default)/documents`, { method: "DELETE" });
  await db.doc("Users/u1").set({ role: "Owner" });
  await db.doc("Users/u3").set({ role: "Owner" });
  await db.doc("Users/u1/properties/p1").set({ titles: { ar: "شقة", en: "Flat" }, cityCode: "cairo", currencyCode: "EGP", purchasePrice: 1200000, isPublished: false });
  await db.doc("Users/u1/properties/p2").set({ titles: { en: "Vacant" }, cityCode: "giza", currencyCode: "EGP" });
  await db.doc("Users/u2/properties/pX").set({ titles: { en: "Not u1's" }, currencyCode: "EGP" });
  await db.doc("Properties/p1").set({ owner_id: "u1", is_published: false });
  await db.doc("Properties/p2").set({ owner_id: "u1", is_published: true });
  // Agency-managed: the same lease doc carries the owner and the agency; it must count once.
  await db.doc("Leases/L1").set({ owner_id: "u1", agency_id: "ag1", tenant_id: "t1", tenant_name: "Tenant Name", property_id: "p1", status: "active", activated_at: "2026-06-01T09:00:00Z", startDate: "2026-06-01", endDate: "2027-05-31" });
  // owner_id u1 but not a property of u1, and a property of u1 under another owner_id: neither leaks in.
  await db.doc("Leases/L9").set({ owner_id: "u1", property_id: "pX", status: "active", startDate: "2026-01-01", endDate: "2027-01-01" });
  await db.doc("Leases/L8").set({ owner_id: "u2", property_id: "p1", status: "active", startDate: "2026-01-01", endDate: "2027-01-01" });
  const tx = (id, data) => db.doc(`Transactions/${id}`).set({ currencyCode: "EGP", ...data });
  await tx("t-jun", { leaseId: "L1", owner_id: "u1", status: "paid", rentAmount: 10000, amount: 10500, period: "2026-06", paidAt: "2026-06-02T10:00:00Z" });
  await tx("t-jul", { leaseId: "L1", owner_id: "u1", status: "paid", rentAmount: 10000, period: "2026-07", paidAt: "2026-07-02T10:00:00Z", refundedAmount: 2000 });
  await tx("t-aug", { leaseId: "L1", owner_id: "u1", status: "paid", rentAmount: 10000, period: "2026-08", paidAt: "2026-08-02T10:00:00Z" });
  await tx("t-sep", { leaseId: "L1", owner_id: "u1", status: "refunded", rentAmount: 10000, period: "2026-09", paidAt: "2026-09-02T10:00:00Z" });
  await tx("t-oct", { leaseId: "L1", owner_id: "u1", status: "pending", rentAmount: 10000, period: "2026-10" });
  await tx("t-aed", { leaseId: "L1", owner_id: "u1", status: "paid", rentAmount: 500, currencyCode: "AED", period: "2026-08-aed", paidAt: "2026-08-03T10:00:00Z" });
  await tx("t-old", { leaseId: "L1", owner_id: "u1", status: "paid", rentAmount: 9999, period: "2025-11", paidAt: "2025-12-08T21:00:00Z" });
  await tx("t-L9", { leaseId: "L9", owner_id: "u1", status: "paid", rentAmount: 77777, period: "2026-06", paidAt: "2026-06-02T10:00:00Z" });
  await tx("t-L8", { leaseId: "L8", owner_id: "u2", status: "paid", rentAmount: 88888, period: "2026-06", paidAt: "2026-06-02T10:00:00Z" });
}

test.beforeEach(seed);

test("the Cairo 12-month window starts at local midnight a year back (leap day clamps)", () => {
  const w = ps.valuationWindow(NOW);
  assert.equal(w.startDate, "2025-12-09");
  assert.equal(new Date(w.startMs).toISOString(), "2025-12-08T22:00:00.000Z");
  assert.equal(ps.valuationWindow(Date.parse("2028-02-29T12:00:00Z")).startDate, "2027-02-28");
});

test("paid rent only: refunds, reversals, pending rows and late fees do not count", () => {
  assert.equal(ps.netRent({ status: "paid", rentAmount: 100, amount: 120, currencyCode: "EGP", paidAt: NOW }).amount, 100);
  assert.equal(ps.netRent({ status: "paid", rentAmount: 100, refundedAmount: 30, currencyCode: "EGP", paidAt: NOW }).amount, 70);
  for (const status of ["refunded", "reversed", "voided"]) assert.equal(ps.netRent({ status, rentAmount: 100, currencyCode: "EGP", paidAt: NOW }).amount, 0);
  assert.equal(ps.netRent({ status: "pending", rentAmount: 100, currencyCode: "EGP", paidAt: NOW }), null);
});

test("real figures per listing and per currency; agency lease once; foreign leases never leak", async () => {
  await ps.recomputeOwner("u1", opts());
  const p1 = await summary("u1", "p1");
  assert.equal(p1.rent_paid_12m, 28000, "10000 + (10000 - 2000) + 10000; the refunded, pending, old and foreign rows do not count");
  assert.equal(p1.months_paid_12m, 3);
  assert.deepEqual(p1.by_currency.AED, { rent_paid_12m: 500, months_paid_12m: 1 });
  assert.deepEqual(p1.other_currencies, ["AED"]);
  assert.equal(p1.gross_yield_pct, 2.33);
  assert.equal(p1.lease_count, 1, "the agency-managed lease is one lease");
  assert.equal(p1.has_live_lease, true);
  assert.equal(p1.state, "ready");
  assert.ok(p1.computed_at, "last updated");
  const p2 = await summary("u1", "p2");
  assert.deepEqual([p2.rent_paid_12m, p2.months_paid_12m, p2.occupancy_pct, p2.gross_yield_pct, p2.purchase_price_set], [0, 0, 0, null, false]);
  assert.equal(p2.listing_status, "published");
  assert.equal(await summary("u1", "pX"), undefined, "a lease with owner_id u1 on another owner's listing does not leak in");
  assert.equal(JSON.stringify(p1).includes("77777") || JSON.stringify(p1).includes("88888"), false);
  const total = await summary("u1", "_total");
  assert.equal(total.properties_count, 2);
  assert.deepEqual(total.by_currency.EGP, { rent_paid_12m: 28000, months_paid_12m: 3, properties: 2 });
  assert.deepEqual(total.by_currency.AED, { rent_paid_12m: 500, months_paid_12m: 1, properties: 0 });
  assert.equal((await db.collection("Users/u2/portfolio_summary").get()).size, 0, "another owner is not touched");
});

test("the summary schema is an allowlist with no tenant field", async () => {
  await ps.recomputeOwner("u1", opts());
  for (const d of (await db.collection("Users/u1/portfolio_summary").get()).docs) {
    const allowed = d.id === ps.TOTAL_ID ? ps.TOTAL_FIELDS : ps.SUMMARY_FIELDS;
    for (const key of Object.keys(d.data())) assert.ok(allowed.includes(key), `${d.id}.${key} is not in the allowlist`);
    assert.doesNotMatch(JSON.stringify(d.data()), /tenant|Tenant Name|t1"|phone|email/i);
  }
  for (const key of [...ps.SUMMARY_FIELDS, ...ps.TOTAL_FIELDS]) assert.doesNotMatch(key, /tenant|phone|email|name|lease_id/i);
});

test("a bad purchase price gives no yield: 0, missing, negative, absurd, not a number", async () => {
  for (const price of [0, -5, 1e13, "abc", null]) {
    await db.doc("Users/u1/properties/p1").update({ purchasePrice: price });
    await ps.recomputeProperty("u1", "p1", opts());
    const s = await summary("u1", "p1");
    assert.equal(s.gross_yield_pct, null, `price ${price}`);
    assert.equal(s.purchase_price_set, false);
  }
  await db.doc("Users/u1/properties/p1").update({ purchasePrice: 1 });
  await ps.recomputeProperty("u1", "p1", opts());
  assert.equal((await summary("u1", "p1")).gross_yield_pct, null, "a 1 EGP price gives an absurd yield: none");
  assert.equal(ps.validPurchasePrice(Infinity), null);
  assert.equal(ps.validPurchasePrice(NaN), null);
  assert.equal(ps.validPurchasePrice(ps.MAX_PURCHASE_PRICE), ps.MAX_PURCHASE_PRICE);
});

test("orphans: a deleted listing loses its card, a hidden one is marked, an ended lease updates; _total follows", async () => {
  await ps.recomputeOwner("u1", opts());
  await db.doc("Users/u1/properties/p2").delete();
  assert.deepEqual(await ps.recomputePropertyAndTotal("u1", "p2", opts()), { property: "removed", total: "written", healed: false });
  assert.equal(await summary("u1", "p2"), undefined);
  assert.equal((await summary("u1", "_total")).properties_count, 1);

  await db.doc("Properties/p1").update({ moderation_hidden: true });
  await ps.onPublicPropertyChange("p1", null, { owner_id: "u1" }, opts());
  assert.equal((await summary("u1", "p1")).listing_status, "hidden");

  await db.doc("Leases/L1").update({ status: "terminated", terminated_at: "2026-11-30T10:00:00Z" });
  await ps.onLeaseChange(null, (await db.doc("Leases/L1").get()).data(), opts());
  const p1 = await summary("u1", "p1");
  assert.equal(p1.has_live_lease, false);
  assert.ok(p1.occupancy_pct < 100);
  assert.equal(p1.rent_paid_12m, 28000, "the paid rent of an ended lease still counts in its window");

  await db.doc("Users/u1/properties/p1").delete();
  await ps.recomputePropertyAndTotal("u1", "p1", opts());
  assert.equal((await db.collection("Users/u1/portfolio_summary").get()).size, 0, "no listing left: no card and no total");
});

test("the daily job removes orphan summaries and only visits owners who have listings", async () => {
  await ps.recomputeOwner("u1", opts());
  await db.doc("Users/u1/portfolio_summary/gone").set({ property_id: "gone", state: "ready" });
  const owners = await ps.recomputeAllOwners(opts());
  assert.deepEqual(owners.sort(), ["u1", "u2"]);
  assert.equal(await summary("u1", "gone"), undefined);
  assert.equal((await db.collection("Users/u3/portfolio_summary").get()).size, 0);
});

test("write counts: one Transaction change = one write for its listing (+ _total); a repeat writes nothing", async () => {
  await ps.recomputeOwner("u1", opts());
  const c = counter();
  const after = { leaseId: "L1", owner_id: "u1", status: "paid", rentAmount: 10000, currencyCode: "EGP", period: "2026-11", paidAt: "2026-11-02T10:00:00Z" };
  await db.doc("Transactions/t-nov").set(after);
  await ps.onTransactionChange(null, after, opts({ deps: c.deps }));
  assert.deepEqual(c.writes, ["Users/u1/portfolio_summary/p1", "Users/u1/portfolio_summary/_total"]);
  c.writes.length = 0;
  await ps.onTransactionChange(after, after, opts({ deps: c.deps }));
  await ps.recomputePropertyAndTotal("u1", "p1", opts({ deps: c.deps }));
  assert.deepEqual(c.writes, [], "unchanged content is never rewritten, so write-backs cannot loop");
  await ps.onTransactionChange(null, { leaseId: "L1", status: "pending", rentAmount: 1 }, opts({ deps: c.deps }));
  assert.deepEqual(c.writes, [], "a row that does not count triggers nothing");
  for (const p of ps.TRIGGER_PATHS) assert.ok(!/portfolio_summary/.test(p), "a summary write matches no trigger");
  assert.equal(ps.TRIGGER_PATHS.filter((p) => p.startsWith("Users/{uid}/")).every((p) => p === "Users/{uid}/properties/{propertyId}"), true);
});

test("a failed recompute keeps the last values and marks the card stale; never 0 or pending", async () => {
  await ps.recomputeOwner("u1", opts());
  const boom = async () => { throw new Error("read failed"); };
  assert.equal(await ps.recomputeProperty("u1", "p1", opts({ load: boom })), "stale");
  const s = await summary("u1", "p1");
  assert.equal(s.state, "stale");
  assert.equal(s.rent_paid_12m, 28000);
  assert.ok(s.stale_since);
  await db.doc("Users/u1/properties/p3").set({ titles: { en: "New" } });
  assert.equal(await ps.recomputeProperty("u1", "p3", opts({ load: boom })), "stale");
  assert.equal(await summary("u1", "p3"), undefined, "no summary yet stays pending, not a zero card");
  await ps.recomputeProperty("u1", "p1", opts());
  assert.equal((await summary("u1", "p1")).state, "ready", "the next good recompute clears stale");
});

// ---- TAQ-460 (Retest 23 O1): self-heal, orphans, currencies --------------------------------------
async function sevenListings(uid) {
  for (let i = 1; i <= 7; i++) {
    await db.doc(`Users/${uid}/properties/q${i}`).set({ titles: { en: `Q${i}` }, countryCode: i === 7 ? "AE" : "EG" });
  }
}

test("self-heal: an owner with 7 listings and no summaries is healed by one trigger; a repeat writes nothing", async () => {
  await sevenListings("u7");
  const c = counter();
  const first = await ps.recomputePropertyAndTotal("u7", "q1", opts({ deps: c.deps }));
  assert.equal(first.healed, true);
  const written = c.writes.filter((w) => !w.startsWith("delete:")).sort();
  assert.deepEqual(written, [...[1, 2, 3, 4, 5, 6, 7].map((i) => `Users/u7/portfolio_summary/q${i}`), "Users/u7/portfolio_summary/_total"].sort());
  assert.ok(c.writes.every((w) => w.startsWith("Users/u7/portfolio_summary/")), "only portfolio_summary is written, no fan-out");
  const total = await summary("u7", "_total");
  assert.equal(total.properties_count, 7, "the total counts every listing, not only the ones that had a summary");
  assert.ok((await summary("u7", ps.HEAL_ID)).at, "the heal claim holds only a time");
  assert.deepEqual(Object.keys(await summary("u7", ps.HEAL_ID)), ["at"]);
  c.writes.length = 0;
  const again = await ps.recomputePropertyAndTotal("u7", "q1", opts({ deps: c.deps }));
  assert.equal(again.healed, false, "in step: no second heal");
  assert.deepEqual(c.writes, [], "idempotent: the repeat writes nothing, so there is no loop");
});

test("self-heal is rate-limited per owner and removes an orphan summary once the window has passed", async () => {
  await sevenListings("u7");
  await ps.recomputePropertyAndTotal("u7", "q1", opts());
  await db.doc("Users/u7/portfolio_summary/ghost").set({ property_id: "ghost", state: "ready", currency: "EGP", by_currency: {} });
  const c = counter();
  const within = await ps.recomputePropertyAndTotal("u7", "q1", opts({ deps: c.deps, nowMs: NOW + 60 * 1000 }));
  assert.equal(within.healed, false, "a second heal within the window is skipped");
  assert.ok(await summary("u7", "ghost"), "the orphan waits for the next window (or the daily job)");
  const later = await ps.recomputePropertyAndTotal("u7", "q1", opts({ deps: c.deps, nowMs: NOW + ps.HEAL_WINDOW_MS + 1000 }));
  assert.equal(later.healed, true);
  assert.equal(await summary("u7", "ghost"), undefined, "the orphan summary is deleted");
  assert.ok(c.writes.includes("delete:Users/u7/portfolio_summary/ghost"));
  assert.equal((await summary("u7", "_total")).properties_count, 7, "the count matches the listings again");
});

test("deleted and demo listings get no summary and are not counted; bookkeeping docs are never a listing", async () => {
  await sevenListings("u7");
  await db.doc("Users/u7/properties/q6").update({ isDeleted: true });
  await db.doc("Users/u7/properties/prop-eg-101").set({ titles: { en: "demo" }, countryCode: "EG" });
  await db.doc("Users/u7/portfolio_summary/q6").set({ property_id: "q6", state: "ready", currency: "EGP", by_currency: {} });
  await ps.recomputePropertyAndTotal("u7", "q1", opts());
  assert.equal(await summary("u7", "q6"), undefined, "a deleted listing's summary is removed");
  assert.equal(await summary("u7", "prop-eg-101"), undefined);
  const total = await summary("u7", "_total");
  assert.equal(total.properties_count, 6, "_total and _heal are not counted as listings");
  assert.equal(await ps.summariesOutOfStep(db, "u7"), false);
});

test("currency comes from the listing country, and _total keeps currencies separate", async () => {
  await db.doc("Users/u8/properties/eg").set({ countryCode: "EG", currencyCode: "AED", purchasePrice: 1000000 });
  await db.doc("Users/u8/properties/ae").set({ countryCode: "AE", currencyCode: "EGP", purchasePrice: 100000 });
  await db.doc("Leases/LE").set({ owner_id: "u8", property_id: "eg", status: "active", startDate: "2026-01-01", endDate: "2027-01-01" });
  await db.doc("Leases/LA").set({ owner_id: "u8", property_id: "ae", status: "active", startDate: "2026-01-01", endDate: "2027-01-01" });
  await db.doc("Transactions/te").set({ leaseId: "LE", owner_id: "u8", status: "paid", rentAmount: 5000, currencyCode: "EGP", period: "2026-10", paidAt: "2026-10-02T10:00:00Z" });
  await db.doc("Transactions/ta").set({ leaseId: "LA", owner_id: "u8", status: "paid", rentAmount: 3000, currencyCode: "AED", period: "2026-10", paidAt: "2026-10-02T10:00:00Z" });
  await ps.recomputeOwner("u8", opts());
  assert.equal((await summary("u8", "eg")).currency, "EGP", "a client currency field is ignored");
  assert.equal((await summary("u8", "ae")).currency, "AED");
  assert.equal((await summary("u8", "ae")).gross_yield_pct, 3);
  const total = await summary("u8", "_total");
  assert.deepEqual(total.by_currency.EGP, { rent_paid_12m: 5000, months_paid_12m: 1, properties: 1 });
  assert.deepEqual(total.by_currency.AED, { rent_paid_12m: 3000, months_paid_12m: 1, properties: 1 });
  assert.equal(ps.listingCurrency({ countryCode: "ae" }), "AED");
  assert.equal(ps.listingCurrency({}), "EGP");
});

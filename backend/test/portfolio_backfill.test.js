// TAQ-460 (Retest 23 O1): the portfolio backfill. Dry run writes nothing; the real run writes only
// portfolio_summary; a second run writes 0; production and unknown projects are refused.
const test = require("node:test");
const assert = require("node:assert/strict");
const { getFirestore } = require("firebase-admin/firestore");

if (!process.env.FIRESTORE_EMULATOR_HOST) throw new Error("Run through `npm test` so the emulators are attached.");

const ps = require("../portfolio_summary");
const { parseArgs, resolveTarget, snapshotCounts, backfill } = require("../scripts/backfill_portfolio");
const { readOnly } = require("../scripts/read_only");
const db = getFirestore();
const projectId = process.env.GCLOUD_PROJECT || "demo-tashil-test";

async function seed() {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${projectId}/databases/(default)/documents`, { method: "DELETE" });
  for (let i = 1; i <= 3; i++) await db.doc(`Users/b1/properties/l${i}`).set({ countryCode: "EG", titles: { en: `L${i}` } });
  await db.doc("Users/b1/portfolio_summary/l1").set({ property_id: "l1", state: "ready", currency: "EGP", by_currency: {} });
  await db.doc("Users/b1/portfolio_summary/_total").set({ state: "ready", properties_count: 1, by_currency: {}, occupancy_pct: 0 });
  await db.doc("Users/b2/properties/m1").set({ countryCode: "AE" });
  await db.doc("Users/b2/portfolio_summary/gone").set({ property_id: "gone", state: "ready" });
}
test.beforeEach(seed);

async function allDocPaths() {
  const out = [];
  for (const c of await db.listCollections()) {
    for (const d of (await c.get()).docs) {
      out.push(d.ref.path);
      for (const sub of await d.ref.listCollections()) for (const s of (await sub.get()).docs) out.push(s.ref.path);
    }
  }
  return out.sort();
}

test("dry run: counts, a plan, and no write at all (read-only wrapper)", async () => {
  const before = await snapshotCounts(db, ps);
  assert.deepEqual({ ...before, outOfStep: undefined }, { owners: 2, listings: 4, summaries: 2, totals: 1, ownersOutOfStep: 2, outOfStep: undefined });
  const docsBefore = await allDocPaths();
  const plan = await backfill(readOnly(db), ps, { write: false });
  assert.deepEqual([plan.create, plan.update, plan.delete], [3, 1, 1], "l2, l3, m1 created; l1 updated; the orphan deleted");
  assert.ok(plan.totals >= 1);
  assert.deepEqual(plan.failed, []);
  assert.deepEqual(await allDocPaths(), docsBefore, "the dry run wrote nothing");
});

test("real run writes only portfolio_summary, the owners end in step, and a second run writes 0", async () => {
  const docsBefore = (await allDocPaths()).filter((p) => !p.includes("/portfolio_summary/"));
  const plan = await backfill(db, ps, { write: true });
  assert.deepEqual([plan.create, plan.update, plan.delete], [3, 1, 1]);
  assert.ok(plan.paths.every((p) => p.split(":")[1].includes("/portfolio_summary/")), "only portfolio_summary paths");
  assert.deepEqual((await allDocPaths()).filter((p) => !p.includes("/portfolio_summary/")), docsBefore, "no other doc changed in number");
  const after = await snapshotCounts(db, ps);
  assert.equal(after.ownersOutOfStep, 0);
  assert.equal(after.summaries, 4);
  assert.equal((await db.doc("Users/b1/portfolio_summary/_total").get()).get("properties_count"), 3);
  assert.equal((await db.doc("Users/b2/portfolio_summary/gone").get()).exists, false);
  const again = await backfill(db, ps, { write: true });
  assert.deepEqual([again.create, again.update, again.delete, again.totals], [0, 0, 0, 0], "re-runnable: nothing left to write");
});

test("the target guard: dev and demo- run, any other project never, production only with --prod and the confirmation", () => {
  assert.equal(resolveTarget("tashil-aqar-dev", { prodProjects: ["p-prod"] }), "tashil-aqar-dev");
  assert.equal(resolveTarget("demo-x", { prodProjects: ["p-prod"] }), "demo-x");
  assert.throws(() => resolveTarget("other-product-dev", { prodProjects: ["p-prod"] }), /Refusing/);
  assert.throws(() => resolveTarget("other-product-dev", { prod: true, confirm: "other-product-dev", prodProjects: ["p-prod"] }), /Refusing/);
  assert.throws(() => resolveTarget("p-prod", { prodProjects: ["p-prod"] }), /production project/);
  assert.throws(() => resolveTarget("p-prod", { prod: true, prodProjects: ["p-prod"] }), /BACKFILL_PROD_OK/);
  assert.equal(resolveTarget("p-prod", { prod: true, confirm: "p-prod", prodProjects: ["p-prod"] }), "p-prod");
  assert.throws(() => resolveTarget("other", { prodProjects: ["p-prod"] }), /Refusing/);
  assert.throws(() => parseArgs([]), /--project is required/);
  assert.throws(() => parseArgs(["--project", "x", "--apply"]), /Unknown argument/);
  assert.deepEqual(parseArgs(["--project=tashil-aqar-dev", "--write"]), { project: "tashil-aqar-dev", write: true, prod: false });
});

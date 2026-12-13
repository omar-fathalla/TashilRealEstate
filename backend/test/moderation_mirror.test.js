// TAQ-482 (Retest 25 P9-F1): the owner's private doc mirrors the moderation hold as moderation_hidden.
// Set on hide, cleared only by lifting the hold, never cleared or republished by an owner publish,
// unpublish or edit, no sync loop, never copied to the public listing; plus the one-off mirror script.
const test = require("node:test");
const assert = require("node:assert/strict");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error("Run through `npm test` so the Firestore and Auth emulators are attached.");
}

const fns = require("../index");
const mirrorScript = require("../scripts/mirror_moderation_hidden");

const db = getFirestore();
const projectId = process.env.GCLOUD_PROJECT;

async function clearFirestore() {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${projectId}/databases/(default)/documents`, { method: "DELETE" });
}

function privateListing(extra = {}) {
  return { id: "x", isPublished: true, rentalStatus: "available", countryCode: "AE", titles: { ar: "شقة", en: "Apartment", hi: "अपार्टमेंट" }, pricePerMonth: 9000, ...extra };
}

const privRef = (id, owner = "ownerA") => db.doc(`Users/${owner}/properties/${id}`);
const priv = async (id, owner = "ownerA") => (await privRef(id, owner).get()).data();
const pub = async (id) => { const s = await db.doc(`Properties/${id}`).get(); return s.exists ? s.data() : null; };

/** An owner save as the app does it: a merge (or update), which keeps server-only fields. */
async function ownerSaves(id, data, { owner = "ownerA", merge = true } = {}) {
  const ref = privRef(id, owner);
  const before = await ref.get();
  await ref.set(data, merge ? { merge: true } : {});
  const after = await ref.get();
  await fns.syncOwnerPropertyToMarketplace.run({ params: { ownerId: owner, propertyId: id }, data: { before: before.exists ? before : null, after } });
}

async function reconcile(id, { wasHidden = false } = {}) {
  const after = await db.doc(`PropertyModeration/${id}`).get();
  await fns.reconcilePropertyModeration.run({
    params: { propertyId: id },
    data: { before: wasHidden ? { exists: true, get: (f) => (f === "hidden" ? true : undefined) } : null, after },
  });
}

async function hide(id, { preHidePublished = true } = {}) {
  await db.doc(`PropertyModeration/${id}`).set({ hidden: true, pre_hide_published: preHidePublished, updated_by: "admin1" });
  await reconcile(id);
}

async function lift(id, { preHidePublished = true } = {}) {
  await db.doc(`PropertyModeration/${id}`).set({ hidden: false, pre_hide_published: preHidePublished, updated_by: "admin1" });
  await reconcile(id, { wasHidden: true });
}

/** Records, per transaction, which documents it set or updated, while `fn` runs. */
async function recordTransactions(fn) {
  const original = db.runTransaction.bind(db);
  const log = [];
  db.runTransaction = (body, options) => original(async (tx) => {
    const writes = [];
    const spy = new Proxy(tx, {
      get(target, prop) {
        const value = target[prop];
        if (prop === "set" || prop === "update") return (ref, ...rest) => { writes.push(`${prop}:${ref.path}`); return value.call(target, ref, ...rest); };
        return typeof value === "function" ? value.bind(target) : value;
      },
    });
    const result = await body(spy);
    log.push(writes);
    return result;
  }, options);
  try { await fn(); } finally { db.runTransaction = original; }
  return log;
}

test.beforeEach(async () => {
  await clearFirestore();
  await db.doc("Users/ownerA").set({ role: "Owner" });
  await db.doc("Users/ownerB").set({ role: "Owner" });
});

test("TAQ-482: a moderation hide sets moderation_hidden on the owner's private doc", async () => {
  await ownerSaves("m1", privateListing({ id: "m1" }));
  assert.equal((await pub("m1")).is_published, true);
  assert.equal("moderation_hidden" in (await priv("m1")), false, "no mirror while not held");
  await hide("m1");
  assert.equal((await priv("m1")).moderation_hidden, true);
  const p = await pub("m1");
  assert.equal(p.is_published, false);
  assert.equal(p.moderation_hidden, true);
});

test("TAQ-482: lifting the hold clears the mirror (republished, and not-live-before cases)", async () => {
  await ownerSaves("m2", privateListing({ id: "m2" }));
  await hide("m2");
  await lift("m2", { preHidePublished: true });
  assert.equal("moderation_hidden" in (await priv("m2")), false);
  assert.equal((await pub("m2")).is_published, true);

  await ownerSaves("m3", privateListing({ id: "m3" }));
  await hide("m3", { preHidePublished: false });
  await lift("m3", { preHidePublished: false });
  assert.equal("moderation_hidden" in (await priv("m3")), false);
  assert.equal((await pub("m3")).is_published, false, "was not live before the hide: stays offline");
});

test("TAQ-482 no loop: a repeat hide writes nothing to the owner doc, and the mirror write alone does not sync", async () => {
  await ownerSaves("m4", privateListing({ id: "m4" }));
  await hide("m4");
  const repeat = await recordTransactions(() => reconcile("m4"));
  assert.equal(repeat.flat().some((w) => w.startsWith("update:Users/")), false, JSON.stringify(repeat));

  // The event our own mirror write causes: only moderation_hidden differs, so nothing runs.
  const withFlag = await privRef("m4").get();
  await privRef("m4").update({ moderation_hidden: FieldValue.delete() });
  const withoutFlag = await privRef("m4").get();
  await privRef("m4").update({ moderation_hidden: true });
  const mirrorOnly = await recordTransactions(() => fns.syncOwnerPropertyToMarketplace.run({
    params: { ownerId: "ownerA", propertyId: "m4" }, data: { before: withoutFlag, after: withFlag },
  }));
  assert.deepEqual(mirrorOnly, [], "no transaction at all for a mirror-only change");

  // An owner edit with the mirror already right: the sync writes the public doc, not the owner doc.
  const edit = await recordTransactions(() => ownerSaves("m4", { pricePerMonth: 9100 }));
  assert.equal(edit.flat().some((w) => w.startsWith("update:Users/")), false, JSON.stringify(edit));
  assert.equal((await priv("m4")).moderation_hidden, true);
});

test("TAQ-482: while held, an owner edit, unpublish or publish keeps the hold and never republishes", async () => {
  await ownerSaves("m5", privateListing({ id: "m5" }));
  await hide("m5");

  await ownerSaves("m5", { pricePerMonth: 9500, titles: { en: "Edited while held" } });
  assert.equal((await priv("m5")).moderation_hidden, true, "edit keeps the mirror");
  assert.equal((await pub("m5")).is_published, false);
  assert.equal((await pub("m5")).moderation_hidden, true);

  await ownerSaves("m5", { isPublished: false });
  assert.equal((await priv("m5")).moderation_hidden, true, "unpublish keeps the mirror");
  assert.equal((await pub("m5")).moderation_hidden, true);

  await ownerSaves("m5", { isPublished: true });
  assert.equal((await priv("m5")).moderation_hidden, true, "publish keeps the mirror");
  assert.equal((await pub("m5")).is_published, false, "publish while held does not republish");
  assert.equal((await pub("m5")).moderation_hidden, true);
  assert.equal((await db.doc("PropertyModeration/m5").get()).get("hidden"), true, "the hold itself is untouched");

  await lift("m5");
  assert.equal("moderation_hidden" in (await priv("m5")), false, "only the lift clears it");
  assert.equal((await pub("m5")).is_published, true);
  assert.equal((await pub("m5")).titles.en, "Edited while held");
});

test("TAQ-482: a sync re-asserts a mirror lost while held, and drops a stale one when not held", async () => {
  await ownerSaves("m6", privateListing({ id: "m6" }));
  await hide("m6");
  // Even a full overwrite without the field (Admin SDK) cannot clear the hold: the next sync restores it.
  await ownerSaves("m6", privateListing({ id: "m6", pricePerMonth: 9200 }), { merge: false });
  assert.equal((await priv("m6")).moderation_hidden, true);
  assert.equal((await pub("m6")).is_published, false);

  await ownerSaves("m7", privateListing({ id: "m7", moderation_hidden: true }), { merge: false });
  assert.equal("moderation_hidden" in (await priv("m7")), false, "no moderation doc: a stale mirror is removed");
  assert.equal((await pub("m7")).is_published, true);
});

test("TAQ-482: moderation_hidden on the private doc never reaches the public copy", async () => {
  const listing = fns.sanitizeForMarketplace(privateListing({ moderation_hidden: true, public_text_filtered: ["titles"] }), "ownerA", "m8");
  assert.equal(listing.moderation_hidden, false, "the public flag comes only from PropertyModeration");
  assert.equal(listing.is_published, true);
  assert.equal("public_text_filtered" in listing, false);
  const keys = Object.keys(fns.sanitizeForMarketplace(privateListing(), "ownerA", "m8")).sort();
  assert.deepEqual(Object.keys(listing).sort(), keys, "no extra public field from the private mirror");
});

test("TAQ-482 script: allowlist guard (prod needs --prod and MIRROR_PROD_OK; others refused)", async () => {
  const { resolveTarget, parseArgs } = mirrorScript;
  const prodProjects = ["qa-fake-prod-xyz"];
  assert.throws(() => resolveTarget("qa-fake-prod-xyz", { prodProjects }), /production project/);
  assert.throws(() => resolveTarget("qa-fake-prod-xyz", { prod: true, prodProjects }), /MIRROR_PROD_OK/);
  assert.equal(resolveTarget("qa-fake-prod-xyz", { prod: true, confirm: "qa-fake-prod-xyz", prodProjects }), "qa-fake-prod-xyz");
  assert.throws(() => resolveTarget("someone-else", { prodProjects }), /Refusing/);
  assert.throws(() => resolveTarget("tashil-aqar-dev", { prod: true, prodProjects }), /only for the production/);
  assert.equal(resolveTarget("tashil-aqar-dev", { prodProjects }), "tashil-aqar-dev");
  assert.equal(resolveTarget("demo-x", { prodProjects }), "demo-x");
  assert.throws(() => parseArgs(["--project", "demo-x", "--force"]), /Unknown argument/);
  const code = await mirrorScript.main(["--project", "qa-fake-prod-xyz", "--write"], {}, { prodProjects, db });
  assert.equal(code, 2);
});

test("TAQ-482 script: dry run writes nothing, --write mirrors, a re-run writes 0, --undo removes", async () => {
  // Held before the trigger existed: public doc offline, moderation doc hidden, owner doc without the mirror.
  await privRef("h1").set(privateListing({ id: "h1" }));
  await db.doc("Properties/h1").set({ id: "h1", owner_id: "ownerA", is_published: false, moderation_hidden: true });
  await db.doc("PropertyModeration/h1").set({ hidden: true, pre_hide_published: true });
  // Lifted, but with a stale mirror.
  await privRef("h2").set(privateListing({ id: "h2", moderation_hidden: true }));
  await db.doc("Properties/h2").set({ id: "h2", owner_id: "ownerA", is_published: true, moderation_hidden: false });
  await db.doc("PropertyModeration/h2").set({ hidden: false, pre_hide_published: true });
  // Held, owner only in the registry; and a held id with no private doc.
  await privRef("h3", "ownerB").set(privateListing({ id: "h3" }));
  await db.doc("PropertyOwners/h3").set({ owner_id: "ownerB" });
  await db.doc("PropertyModeration/h3").set({ hidden: true });
  await db.doc("PropertyModeration/h4").set({ hidden: true });
  const { readOnly } = require("../scripts/read_only");

  const dry = await mirrorScript.mirror(readOnly(db), {});
  assert.deepEqual({ ...dry, changes: undefined }, { moderation_docs: 4, held: 3, set: 2, clear: 1, unchanged: 0, skipped_no_owner: 1, skipped_no_private: 0, skipped_id_conflict: 0, failed: [], changes: undefined });
  assert.equal("moderation_hidden" in (await priv("h1")), false, "dry run wrote nothing");

  const real = await mirrorScript.mirror(db, { write: true });
  assert.equal(real.set, 2);
  assert.equal(real.clear, 1);
  assert.equal((await priv("h1")).moderation_hidden, true);
  assert.equal((await priv("h3", "ownerB")).moderation_hidden, true);
  assert.equal("moderation_hidden" in (await priv("h2")), false);
  assert.equal((await pub("h1")).is_published, false, "no public doc is touched");

  const again = await mirrorScript.mirror(readOnly(db), {});
  assert.equal(again.set + again.clear, 0, "re-runnable");

  const undo = await mirrorScript.mirror(db, { write: true, undo: true });
  assert.equal(undo.clear, 2);
  assert.equal("moderation_hidden" in (await priv("h1")), false);
  assert.equal("moderation_hidden" in (await priv("h3", "ownerB")), false);
  assert.equal((await db.doc("PropertyModeration/h1").get()).get("hidden"), true, "undo never touches the hold");
});

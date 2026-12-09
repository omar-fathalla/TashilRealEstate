// TAQ-110 N-1: rules for the property owner registry. An id registered to another owner cannot be
// created in a private tree, nobody writes or clears id_conflict, and PropertyOwners has no client
// access at all.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, getDoc, getDocs, collection, setDoc, updateDoc, deleteDoc, deleteField } = require("firebase/firestore");

const RULES = path.join(__dirname, "../../firestore.rules");
let env;
const ctx = {};

test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: process.env.GCLOUD_PROJECT || "demo-tashil-test",
    firestore: { rules: fs.readFileSync(RULES, "utf8") },
  });
});
test.after(async () => {
  if (env) await env.cleanup();
});

async function seed(entries) {
  await env.withSecurityRulesDisabled(async (c) => {
    for (const [p, data] of Object.entries(entries)) await setDoc(doc(c.firestore(), p), data);
  });
}

test.beforeEach(async () => {
  await env.clearFirestore();
  await seed({
    "Users/ownerA": { role: "Owner" },
    "Users/ownerB": { role: "Owner" },
    "Users/ownerA/properties/taken": { title: "A's flat" },
    "PropertyOwners/taken": { owner_id: "ownerA", property_id: "taken" },
    "PropertyOwners/gone": { owner_id: "ownerA", property_id: "gone" },
    "Users/ownerB/properties/flagged": { title: "B's copy", id_conflict: true },
    "Users/ownerA/properties/noticed": { title: "A's flat", public_text_filtered: ["titles"] },
  });
  const mk = (uid, claims) => env.authenticatedContext(uid, claims).firestore();
  ctx.ownerA = mk("ownerA", { role: "Owner" });
  ctx.ownerB = mk("ownerB", { role: "Owner" });
  ctx.sa = mk("sa", { role: "SuperAdmin" });
  ctx.admin = mk("admin1", { role: "Admin" });
  ctx.tenant = mk("tenantA", { role: "Tenant" });
  ctx.unauth = env.unauthenticatedContext().firestore();
});

const P = (db, uid, id) => doc(db, `Users/${uid}/properties/${id}`);

test("TAQ-110 N-1: an id registered to another owner cannot be created in a private tree, by anyone", async () => {
  await assertFails(setDoc(P(ctx.ownerB, "ownerB", "taken"), { title: "squat" }));
  await assertFails(setDoc(P(ctx.ownerB, "ownerB", "gone"), { title: "deleted ids stay taken" }));
  await assertFails(setDoc(P(ctx.sa, "ownerB", "taken"), { title: "break-glass cannot squat either" }));
  await assertSucceeds(setDoc(P(ctx.ownerA, "ownerA", "gone"), { title: "the owner re-creates their id" }));
  await assertSucceeds(setDoc(P(ctx.ownerB, "ownerB", "free-id"), { title: "unregistered ids are free" }));
  await assertSucceeds(setDoc(P(ctx.ownerA, "ownerA", "taken"), { title: "edit" }, { merge: true }));
});

test("TAQ-110 N-1: no client writes or clears id_conflict, SuperAdmin included", async () => {
  await assertFails(setDoc(P(ctx.ownerA, "ownerA", "new-1"), { title: "x", id_conflict: false }));
  await assertFails(setDoc(P(ctx.ownerA, "ownerA", "new-2"), { title: "x", id_conflict: true }));
  await assertFails(setDoc(P(ctx.sa, "ownerA", "new-3"), { title: "x", id_conflict: false }));
  await assertFails(updateDoc(P(ctx.ownerA, "ownerA", "taken"), { id_conflict: true }));
  await assertFails(updateDoc(P(ctx.ownerB, "ownerB", "flagged"), { id_conflict: false }));
  await assertFails(updateDoc(P(ctx.ownerB, "ownerB", "flagged"), { id_conflict: deleteField() }));
  await assertFails(updateDoc(P(ctx.sa, "ownerB", "flagged"), { id_conflict: false }));
  await assertFails(setDoc(P(ctx.ownerB, "ownerB", "flagged"), { title: "replace drops the flag" }));
  await assertFails(updateDoc(P(ctx.ownerB, "ownerB", "flagged"), { id_conflict_at: null }));
  await assertSucceeds(updateDoc(P(ctx.ownerB, "ownerB", "flagged"), { title: "other edits are fine" }));
  await assertSucceeds(deleteDoc(P(ctx.ownerB, "ownerB", "flagged")));
});

test("TAQ-110 N-1: PropertyOwners has no client access", async () => {
  for (const db of [ctx.ownerA, ctx.ownerB, ctx.sa, ctx.admin, ctx.tenant, ctx.unauth]) {
    await assertFails(getDoc(doc(db, "PropertyOwners/taken")));
    await assertFails(getDocs(collection(db, "PropertyOwners")));
    await assertFails(setDoc(doc(db, "PropertyOwners/free-id"), { owner_id: "ownerB" }));
    await assertFails(updateDoc(doc(db, "PropertyOwners/taken"), { owner_id: "ownerB" }));
    await assertFails(deleteDoc(doc(db, "PropertyOwners/taken")));
  }
});

// --- TAQ-137: an anonymous session cannot create a private holder doc ---

test("TAQ-137: an anonymous session cannot create a private property doc; signed-up providers can", async () => {
  const anon = env.authenticatedContext("anonX", { firebase: { sign_in_provider: "anonymous" } }).firestore();
  await assertFails(setDoc(doc(anon, "Users/anonX/properties/fresh-anon"), { title: "x" }));
  for (const [uid, provider] of [["mailX", "password"], ["phoneX", "phone"], ["googleX", "google.com"]]) {
    const db = env.authenticatedContext(uid, { firebase: { sign_in_provider: provider } }).firestore();
    await assertSucceeds(setDoc(doc(db, `Users/${uid}/properties/fresh-${uid}`), { title: "x" }));
  }
  // Tokens without the firebase claim (custom tokens in tests, the Admin SDK) are not anonymous.
  await assertSucceeds(setDoc(doc(env.authenticatedContext("plainX").firestore(), "Users/plainX/properties/fresh-plain"), { title: "x" }));
});

test("TAQ-137: an anonymous session keeps editing and deleting a doc it already has", async () => {
  await seed({ "Users/anonY/properties/old": { title: "kept" } });
  const anon = env.authenticatedContext("anonY", { firebase: { sign_in_provider: "anonymous" } }).firestore();
  await assertSucceeds(updateDoc(doc(anon, "Users/anonY/properties/old"), { title: "edited" }));
  await assertSucceeds(getDoc(doc(anon, "Users/anonY/properties/old")));
  await assertSucceeds(deleteDoc(doc(anon, "Users/anonY/properties/old")));
});

test("TAQ-440: public_text_filtered is server-only: no client creates, changes or clears it, SuperAdmin included", async () => {
  await assertFails(setDoc(P(ctx.ownerA, "ownerA", "new-n1"), { title: "x", public_text_filtered: ["titles"] }));
  await assertFails(setDoc(P(ctx.ownerA, "ownerA", "new-n2"), { title: "x", public_text_filtered: [] }));
  await assertFails(setDoc(P(ctx.sa, "ownerA", "new-n3"), { title: "x", public_text_filtered: ["titles"] }));
  await assertFails(updateDoc(P(ctx.ownerA, "ownerA", "taken"), { public_text_filtered: ["titles"] }));
  await assertFails(updateDoc(P(ctx.ownerA, "ownerA", "noticed"), { public_text_filtered: [] }));
  await assertFails(updateDoc(P(ctx.ownerA, "ownerA", "noticed"), { public_text_filtered: ["titles", "descriptions"] }));
  await assertFails(updateDoc(P(ctx.ownerA, "ownerA", "noticed"), { public_text_filtered: deleteField() }));
  await assertFails(updateDoc(P(ctx.sa, "ownerA", "noticed"), { public_text_filtered: deleteField() }));
  await assertFails(setDoc(P(ctx.ownerA, "ownerA", "noticed"), { title: "a full replace would drop the notice" }));
  await assertFails(setDoc(P(ctx.ownerA, "ownerA", "noticed"), { title: "x", public_text_filtered: ["descriptions"] }, { merge: true }));
});

test("TAQ-440: the owner still saves their listing, and can read the notice, around a server-written one", async () => {
  await assertSucceeds(setDoc(P(ctx.ownerA, "ownerA", "noticed"), { title: "owner edit" }, { merge: true }));
  await assertSucceeds(updateDoc(P(ctx.ownerA, "ownerA", "noticed"), { title: "owner edit 2", pricePerMonth: 9000 }));
  await assertSucceeds(setDoc(P(ctx.ownerA, "ownerA", "new-n4"), { title: "a normal new listing" }));
  const snap = await assertSucceeds(getDoc(P(ctx.ownerA, "ownerA", "noticed")));
  if (JSON.stringify(snap.get("public_text_filtered")) !== JSON.stringify(["titles"])) throw new Error("the notice was changed by an owner edit");
  await assertFails(getDoc(P(ctx.ownerB, "ownerA", "noticed")));
  await assertSucceeds(deleteDoc(P(ctx.ownerA, "ownerA", "noticed")));
});

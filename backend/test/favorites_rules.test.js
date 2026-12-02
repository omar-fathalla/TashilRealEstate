// TAQ-249: Users/{uid}/favorites/{propertyId}, the saved-listings bookmarks.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc, collection, serverTimestamp, Timestamp } = require("firebase/firestore");

let testEnv;

test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: process.env.GCLOUD_PROJECT || "demo-tashil-test",
    firestore: { rules: fs.readFileSync(path.join(__dirname, "../../firestore.rules"), "utf8") },
  });
});

test.after(async () => {
  if (testEnv) await testEnv.cleanup();
});

function as(uid, claims) {
  return testEnv.authenticatedContext(uid, claims || {}).firestore();
}

async function seed(docPath, data) {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), docPath), data);
  });
}

const investor = () => as("investor1", { role: "Investor" });
const fav = (id) => ({ property_id: id, created_at: serverTimestamp() });

test.beforeEach(async () => {
  await testEnv.clearFirestore();
  await seed("Users/investor1", { user_id: "investor1", role: "Investor" });
  await seed("Properties/live", { id: "live", countryCode: "AE", is_published: true });
  await seed("Properties/other", { id: "other", countryCode: "EG", is_published: true });
  await seed("Users/tenant1/favorites/other", { property_id: "other", created_at: Timestamp.now() });
});

test("TAQ-249: an Investor saves, lists and removes their own favorites", async () => {
  const db = investor();
  await assertSucceeds(setDoc(doc(db, "Users/investor1/favorites/live"), fav("live")));
  await assertSucceeds(getDoc(doc(db, "Users/investor1/favorites/live")));
  await assertSucceeds(getDocs(collection(db, "Users/investor1/favorites")));
  await assertSucceeds(deleteDoc(doc(db, "Users/investor1/favorites/live")));
});

test("TAQ-249: an Investor still cannot create a property", async () => {
  await assertFails(setDoc(doc(investor(), "Users/investor1/properties/p-new"), { owner_id: "investor1", title: "x" }));
});

test("TAQ-249: other signed-in roles save their own favorites too", async () => {
  for (const [uid, role] of [["owner1", "Owner"], ["tenant2", "Tenant"]]) {
    await assertSucceeds(setDoc(doc(as(uid, { role }), `Users/${uid}/favorites/live`), fav("live")));
  }
});

test("TAQ-249: nobody else reads, writes or deletes a user's favorites", async () => {
  const db = investor();
  await assertFails(getDoc(doc(db, "Users/tenant1/favorites/other")));
  await assertFails(getDocs(collection(db, "Users/tenant1/favorites")));
  await assertFails(setDoc(doc(db, "Users/tenant1/favorites/live"), fav("live")));
  await assertFails(deleteDoc(doc(db, "Users/tenant1/favorites/other")));
  const root = as("root", { role: "SuperAdmin" });
  await assertFails(getDoc(doc(root, "Users/tenant1/favorites/other")));
  await assertFails(setDoc(doc(root, "Users/tenant1/favorites/live"), fav("live")));
  const anon = testEnv.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(anon, "Users/tenant1/favorites/other")));
  await assertFails(setDoc(doc(anon, "Users/tenant1/favorites/live"), fav("live")));
});

test("TAQ-249: an anonymous session cannot save to the server", async () => {
  const db = as("anon1", { firebase: { sign_in_provider: "anonymous" } });
  await assertFails(setDoc(doc(db, "Users/anon1/favorites/live"), fav("live")));
});

test("TAQ-249: only property_id (= doc id) and server created_at, for a listing that exists", async () => {
  const db = investor();
  const ref = doc(db, "Users/investor1/favorites/live");
  await assertFails(setDoc(ref, { property_id: "live" }));
  await assertFails(setDoc(ref, { created_at: serverTimestamp() }));
  await assertFails(setDoc(ref, { property_id: "other", created_at: serverTimestamp() }));
  await assertFails(setDoc(ref, { property_id: "live", created_at: Timestamp.fromMillis(0) }));
  await assertFails(setDoc(ref, { ...fav("live"), note: "call me 0501234567" }));
  await assertFails(setDoc(ref, { ...fav("live"), title: "x" }));
  await assertFails(setDoc(doc(db, "Users/investor1/favorites/missing"), fav("missing")));
  const longId = "x".repeat(129);
  await seed(`Properties/${longId}`, { id: longId });
  await assertFails(setDoc(doc(db, `Users/investor1/favorites/${longId}`), fav(longId)));
  await assertSucceeds(setDoc(ref, fav("live")));
});

test("TAQ-249: a favorite is never edited", async () => {
  const db = investor();
  await assertSucceeds(setDoc(doc(db, "Users/investor1/favorites/live"), fav("live")));
  await assertFails(updateDoc(doc(db, "Users/investor1/favorites/live"), { created_at: serverTimestamp() }));
  await assertFails(setDoc(doc(db, "Users/investor1/favorites/live"), fav("live")));
});

test("TAQ-249: removing a favorite works after the listing is gone", async () => {
  const db = investor();
  await assertSucceeds(setDoc(doc(db, "Users/investor1/favorites/live"), fav("live")));
  await testEnv.withSecurityRulesDisabled(async (ctx) => deleteDoc(doc(ctx.firestore(), "Properties/live")));
  await assertSucceeds(deleteDoc(doc(db, "Users/investor1/favorites/live")));
});

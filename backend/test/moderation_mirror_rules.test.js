// TAQ-482: moderation_hidden on Users/{uid}/properties/{id} is server-only. No client (owner or
// SuperAdmin) creates it, sets it, drops it or changes it; an owner update or a full save must leave it
// exactly as it is, and a normal edit that keeps it is allowed.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, setDoc, updateDoc, deleteField } = require("firebase/firestore");

let env;
const ctx = {};
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: process.env.GCLOUD_PROJECT || "demo-tashil-test",
    firestore: { rules: fs.readFileSync(path.join(__dirname, "../../firestore.rules"), "utf8") },
  });
});
test.after(async () => {
  if (env) await env.cleanup();
});

const base = { id: "held", countryCode: "AE", isPublished: true, rentalStatus: "available", titles: { en: "Flat" }, imageUrls: [], image: "" };

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    await setDoc(doc(d, "Users/ownerA"), { role: "Owner" });
    await setDoc(doc(d, "Users/ownerA/properties/held"), { ...base, moderation_hidden: true });
    await setDoc(doc(d, "Users/ownerA/properties/free"), { ...base, id: "free" });
    await setDoc(doc(d, "PropertyModeration/held"), { hidden: true, pre_hide_published: true, updated_by: "admin1" });
    await setDoc(doc(d, "PropertyOwners/held"), { owner_id: "ownerA" });
    await setDoc(doc(d, "PropertyOwners/free"), { owner_id: "ownerA" });
  });
  ctx.ownerA = env.authenticatedContext("ownerA", { role: "Owner" }).firestore();
  ctx.sa = env.authenticatedContext("sa", { role: "SuperAdmin" }).firestore();
});

const P = (who, id) => doc(ctx[who], `Users/ownerA/properties/${id}`);

test("TAQ-482: no client creates a private doc with moderation_hidden (true or false)", async () => {
  for (const who of ["ownerA", "sa"]) {
    await assertFails(setDoc(P(who, "new-1"), { ...base, id: "new-1", moderation_hidden: true }));
    await assertFails(setDoc(P(who, "new-2"), { ...base, id: "new-2", moderation_hidden: false }));
  }
});

test("TAQ-482: an owner cannot SET the flag on a listing that is not held", async () => {
  for (const who of ["ownerA", "sa"]) {
    await assertFails(updateDoc(P(who, "free"), { moderation_hidden: true }));
    await assertFails(setDoc(P(who, "free"), { moderation_hidden: false }, { merge: true }));
  }
});

test("TAQ-482: an owner cannot DROP or CHANGE the flag on a held listing", async () => {
  for (const who of ["ownerA", "sa"]) {
    await assertFails(updateDoc(P(who, "held"), { moderation_hidden: deleteField() }));
    await assertFails(updateDoc(P(who, "held"), { moderation_hidden: false }));
    await assertFails(setDoc(P(who, "held"), { moderation_hidden: false, pricePerMonth: 1 }, { merge: true }));
  }
});

test("TAQ-482: a full save (no merge) that omits or changes the flag is refused; one that keeps it is allowed", async () => {
  await assertFails(setDoc(P("ownerA", "held"), { ...base, pricePerMonth: 9100 }));
  await assertFails(setDoc(P("ownerA", "held"), { ...base, pricePerMonth: 9100, moderation_hidden: false }));
  await assertSucceeds(setDoc(P("ownerA", "held"), { ...base, pricePerMonth: 9100, moderation_hidden: true }));
  // Not held (absent before): a full save that also leaves it absent is fine.
  await assertSucceeds(setDoc(P("ownerA", "free"), { ...base, id: "free", pricePerMonth: 9100 }));
});

test("TAQ-482: a normal owner edit, unpublish or publish that keeps the flag is allowed", async () => {
  await assertSucceeds(updateDoc(P("ownerA", "held"), { pricePerMonth: 9300, titles: { en: "Edited" } }));
  await assertSucceeds(setDoc(P("ownerA", "held"), { buildingName: "Tower" }, { merge: true }));
  await assertSucceeds(updateDoc(P("ownerA", "held"), { isPublished: false }));
  await assertSucceeds(updateDoc(P("ownerA", "held"), { isPublished: true }));
});

// TAQ-493: an owner cannot delete a listing while moderation holds it hidden (PropertyModeration
// decides). A listing that is not held is still deletable, and a SuperAdmin can delete a held one.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, setDoc, deleteDoc } = require("firebase/firestore");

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

const base = { countryCode: "AE", isPublished: true, rentalStatus: "available", titles: { en: "Flat" }, imageUrls: [], image: "" };

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    await setDoc(doc(d, "Users/ownerA"), { role: "Owner" });
    await setDoc(doc(d, "Users/ownerA/properties/held"), { ...base, id: "held", moderation_hidden: true });
    await setDoc(doc(d, "Users/ownerA/properties/lifted"), { ...base, id: "lifted" });
    await setDoc(doc(d, "Users/ownerA/properties/free"), { ...base, id: "free" });
    await setDoc(doc(d, "PropertyModeration/held"), { hidden: true, updated_by: "admin1" });
    await setDoc(doc(d, "PropertyModeration/lifted"), { hidden: false, updated_by: "admin1" });
  });
  ctx.ownerA = env.authenticatedContext("ownerA", { role: "Owner" }).firestore();
  ctx.ownerB = env.authenticatedContext("ownerB", { role: "Owner" }).firestore();
  ctx.sa = env.authenticatedContext("sa", { role: "SuperAdmin" }).firestore();
});

const P = (who, id) => doc(ctx[who], "Users/ownerA/properties/" + id);

test("TAQ-493: the owner cannot delete a listing held by moderation", async () => {
  await assertFails(deleteDoc(P("ownerA", "held")));
});

test("TAQ-493: the owner can delete a listing that is not held, or whose hold was lifted", async () => {
  await assertSucceeds(deleteDoc(P("ownerA", "free")));
  await assertSucceeds(deleteDoc(P("ownerA", "lifted")));
});

test("TAQ-493: a SuperAdmin can still delete a held listing; another owner never can", async () => {
  await assertFails(deleteDoc(P("ownerB", "free")));
  await assertSucceeds(deleteDoc(P("sa", "held")));
});

test("TAQ-493: a missing PropertyModeration doc never blocks a delete; hidden:false and hidden:'false' do not either", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    await setDoc(doc(d, "Users/ownerA/properties/nomod"), { ...base, id: "nomod" });
    await setDoc(doc(d, "Users/ownerA/properties/hf"), { ...base, id: "hf" });
    await setDoc(doc(d, "PropertyModeration/hf"), { hidden: false, updated_by: "admin1" });
    await setDoc(doc(d, "Users/ownerA/properties/hs"), { ...base, id: "hs" });
    await setDoc(doc(d, "PropertyModeration/hs"), { hidden: "false", updated_by: "admin1" });
  });
  await assertSucceeds(deleteDoc(P("ownerA", "nomod")));
  await assertSucceeds(deleteDoc(P("ownerA", "hf")));
  await assertSucceeds(deleteDoc(P("ownerA", "hs")));
});

test("TAQ-493: hidden as the string 'true' also blocks the owner; the stale owner-doc mirror alone does not", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    await setDoc(doc(d, "Users/ownerA/properties/hstr"), { ...base, id: "hstr" });
    await setDoc(doc(d, "PropertyModeration/hstr"), { hidden: "true", updated_by: "admin1" });
    await setDoc(doc(d, "Users/ownerA/properties/stale"), { ...base, id: "stale", moderation_hidden: true });
  });
  await assertFails(deleteDoc(P("ownerA", "hstr")));
  // The moderation doc decides: a leftover mirror with no hold behind it must not trap the owner.
  await assertSucceeds(deleteDoc(P("ownerA", "stale")));
});

// TAQ-452: only the owner and a SuperAdmin read Users/{uid}/portfolio_summary; no client writes it.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertFails, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs } = require("firebase/firestore");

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
test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    for (const [uid, role] of [["ownerA", "Owner"], ["ownerB", "Owner"], ["tenant", "Tenant"], ["agency", "Agency"], ["investor", "Investor"]]) {
      await setDoc(doc(d, `Users/${uid}`), { role });
    }
    await setDoc(doc(d, "Users/ownerA/portfolio_summary/p1"), { property_id: "p1", rent_paid_12m: 1, state: "ready" });
    await setDoc(doc(d, "Users/ownerA/portfolio_summary/_total"), { properties_count: 1, state: "ready" });
  });
  const mk = (uid, claims) => env.authenticatedContext(uid, claims).firestore();
  for (const uid of ["ownerA", "ownerB", "tenant", "agency", "investor"]) ctx[uid] = mk(uid);
  ctx.sa = mk("sa", { role: "SuperAdmin" });
  ctx.anon = env.unauthenticatedContext().firestore();
});

test("the owner and a SuperAdmin read the summary", async () => {
  for (const who of ["ownerA", "sa"]) {
    await assertSucceeds(getDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/p1")));
    await assertSucceeds(getDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/_total")));
    await assertSucceeds(getDocs(collection(ctx[who], "Users/ownerA/portfolio_summary")));
  }
});

test("another owner, a tenant, an agency, an investor and a guest are denied", async () => {
  for (const who of ["ownerB", "tenant", "agency", "investor", "anon"]) {
    await assertFails(getDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/p1")));
    await assertFails(getDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/_total")));
    await assertFails(getDocs(collection(ctx[who], "Users/ownerA/portfolio_summary")));
  }
});

test("no client writes a summary, the owner and a SuperAdmin included", async () => {
  for (const who of ["ownerA", "sa", "ownerB"]) {
    await assertFails(setDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/p2"), { rent_paid_12m: 9 }));
    await assertFails(updateDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/p1"), { rent_paid_12m: 9 }));
    await assertFails(deleteDoc(doc(ctx[who], "Users/ownerA/portfolio_summary/_total")));
  }
});
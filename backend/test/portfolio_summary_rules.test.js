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
// ---- TAQ-460 (Retest 23 F2): the purchase price is a price-only owner write ----------------------
const { deleteField, serverTimestamp } = require("firebase/firestore");

async function seedListing() {
  await env.withSecurityRulesDisabled(async (c) => {
    const d = c.firestore();
    await setDoc(doc(d, "Users/ownerA/properties/L1"), { id: "L1", countryCode: "EG", isPublished: true, rentalStatus: "available", titles: { ar: "شقة" }, imageUrls: [], image: "" });
    await setDoc(doc(d, "Users/ownerB/properties/LB"), { id: "LB", countryCode: "EG", isPublished: true, titles: { ar: "ب" } });
    await setDoc(doc(d, "Users/investor/properties/LI"), { id: "LI", countryCode: "EG" });
  });
}

test("TAQ-460: the owner sets, changes and clears the purchase price with a price-only write", async () => {
  await seedListing();
  const ref = doc(ctx.ownerA, "Users/ownerA/properties/L1");
  await assertSucceeds(updateDoc(ref, { purchasePrice: 1500000, updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { purchasePrice: 2750000.5 }));
  await assertSucceeds(updateDoc(ref, { purchasePrice: 100000000000, updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { purchasePrice: deleteField(), updatedAt: serverTimestamp() }));
});

test("TAQ-460: a bad price is denied: 0, negative, above the cap, a string, null, a map", async () => {
  await seedListing();
  const ref = doc(ctx.ownerA, "Users/ownerA/properties/L1");
  for (const bad of [0, -1, 100000000001, 1e15, "1500000", null, { v: 1 }, true]) {
    await assertFails(updateDoc(ref, { purchasePrice: bad, updatedAt: serverTimestamp() }));
  }
});

test("TAQ-460: a price change with any other field is denied (status, moderation, public text, title, currency)", async () => {
  await seedListing();
  const ref = doc(ctx.ownerA, "Users/ownerA/properties/L1");
  for (const extra of [{ isPublished: false }, { rentalStatus: "rented" }, { moderation_hidden: false }, { titles: { ar: "x" } }, { currencyCode: "AED" }, { pricePerMonth: 1 }]) {
    await assertFails(updateDoc(ref, { purchasePrice: 1500000, updatedAt: serverTimestamp(), ...extra }));
  }
  // An edit that leaves the price alone is not affected (the listing form never writes the price).
  await assertSucceeds(updateDoc(ref, { titles: { ar: "شقة ٢" } }));
});

test("TAQ-460: another owner's listing, an investor, a tenant and a guest cannot set a price", async () => {
  await seedListing();
  await assertFails(updateDoc(doc(ctx.ownerB, "Users/ownerA/properties/L1"), { purchasePrice: 1 }));
  await assertFails(updateDoc(doc(ctx.tenant, "Users/ownerA/properties/L1"), { purchasePrice: 1 }));
  await assertFails(updateDoc(doc(ctx.anon, "Users/ownerA/properties/L1"), { purchasePrice: 1 }));
  await assertFails(updateDoc(doc(ctx.investor, "Users/investor/properties/LI"), { purchasePrice: 1 }));
  await assertSucceeds(updateDoc(doc(ctx.ownerB, "Users/ownerB/properties/LB"), { purchasePrice: 1 }));
});

test("TAQ-460: a new listing may carry a valid price only", async () => {
  await assertFails(setDoc(doc(ctx.ownerA, "Users/ownerA/properties/N1"), { id: "N1", countryCode: "EG", purchasePrice: 0 }));
  await assertFails(setDoc(doc(ctx.ownerA, "Users/ownerA/properties/N2"), { id: "N2", countryCode: "EG", purchasePrice: "9" }));
  await assertSucceeds(setDoc(doc(ctx.ownerA, "Users/ownerA/properties/N3"), { id: "N3", countryCode: "EG", purchasePrice: 900000 }));
});
